import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_language.dart';
import 'proxy_subscription.dart';

/// 内置 Mihomo 内核：订阅配置直接跑在 App 里，只给本 App 用。
class ProxyCore {
  ProxyCore._();
  static final ProxyCore instance = ProxyCore._();

  static const _portStart = 17890;
  static const _portCount = 50;
  static const _channel = MethodChannel('duanju/device');

  Process? _process;
  int _port = 0;
  bool get running => _process != null;
  int get port => _port;
  bool get supported => Platform.isAndroid;

  Future<String> _binaryPath() async {
    if (!Platform.isAndroid) {
      throw StateError(tr('这个平台暂不支持内置代理内核'));
    }
    final dir = await _channel.invokeMethod<String>('nativeLibraryDir');
    if (dir == null || dir.isEmpty) {
      throw StateError(tr('找不到内置代理内核'));
    }
    final file = File('$dir/libmihomo.so');
    if (!await file.exists()) {
      throw StateError(tr('这个安装包没有内置代理内核，请安装 arm64 版本'));
    }
    return file.path;
  }

  Future<Directory> _dataDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/mihomo');
    await dir.create(recursive: true);
    return dir;
  }

  Future<int> start(String subscriptionYaml, {int preferredPort = 0}) async {
    if (!supported) throw StateError(tr('这个平台暂不支持内置代理内核'));
    var port = preferredPort;
    if (port <= 0) port = await _pickPort();
    if (await _portOpen(port)) {
      _port = port;
      return port;
    }
    await stop();
    final binary = await _binaryPath();
    final dir = await _dataDir();
    final config = File('${dir.path}/config.yaml');
    await config.writeAsString(
      _buildConfig(subscriptionYaml, port),
      flush: true,
    );
    final process = await Process.start(
      binary,
      ['-d', dir.path, '-f', config.path],
      runInShell: false,
    );
    _process = process;
    _port = port;
    process.stdout.drain<void>();
    process.stderr.drain<void>();
    unawaited(
      process.exitCode.then((_) {
        if (identical(_process, process)) _process = null;
      }),
    );
    final ready = await _waitForPort(port, const Duration(seconds: 15));
    if (!ready) {
      await stop();
      throw StateError(tr('代理内核没能启动，换个订阅或节点再试'));
    }
    return port;
  }

  Future<void> stop() async {
    final process = _process;
    _process = null;
    if (process == null) return;
    try {
      process.kill(ProcessSignal.sigterm);
    } catch (_) {
      try {
        process.kill();
      } catch (_) {}
    }
    await process.exitCode.timeout(
      const Duration(seconds: 3),
      onTimeout: () {
        try {
          process.kill(ProcessSignal.sigkill);
        } catch (_) {}
        return -1;
      },
    );
  }

  Future<int> _pickPort() async {
    for (var port = _portStart; port < _portStart + _portCount; port++) {
      if (!await _portOpen(port)) return port;
    }
    throw StateError(tr('没有空闲端口可用了'));
  }

  Future<bool> _portOpen(int port) async {
    try {
      final socket = await Socket.connect(
        '127.0.0.1',
        port,
        timeout: const Duration(milliseconds: 500),
      );
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _waitForPort(int port, Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (await _portOpen(port)) return true;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    return false;
  }

  String _buildConfig(String raw, int port) {
    final source = raw.trim();
    if (source.isEmpty) throw StateError(tr('订阅是空的'));
    final proxies = _section(source, 'proxies');
    if (proxies.isEmpty) {
      throw StateError(tr('这个订阅不是 Clash / Mihomo 格式，暂时接不了'));
    }
    final groups = _section(source, 'proxy-groups');
    var rules = _section(source, 'rules');
    if (rules.isEmpty) {
      final group = _firstGroupName(groups);
      rules = group.isEmpty
          ? 'rules:\n  - MATCH,DIRECT'
          : 'rules:\n  - MATCH,$group';
    }
    return 'mixed-port: $port\n'
        'allow-lan: false\n'
        'mode: rule\n'
        'log-level: warning\n'
        'external-controller: 127.0.0.1:${port + 1}\n'
        '$proxies\n'
        '$groups\n'
        '$rules\n';
  }

  String _section(String text, String key) {
    final lines = text.split('\n');
    final buffer = <String>[];
    var capturing = false;
    for (final line in lines) {
      final trimmed = line.trimRight();
      if (!capturing) {
        if (trimmed == '$key:') {
          capturing = true;
          buffer.add(trimmed);
        }
        continue;
      }
      if (trimmed.trim().isEmpty) {
        buffer.add('');
        continue;
      }
      final top = !trimmed.startsWith(' ') &&
          !trimmed.startsWith('-') &&
          !trimmed.startsWith('#');
      if (top) break;
      buffer.add(line);
    }
    return buffer.join('\n').trim();
  }

  String _firstGroupName(String groups) {
    final match = RegExp(
      r'''^\s*-\s+name:\s*['"]?([^'"]+)['"]?\s*$''',
      multiLine: true,
    ).firstMatch(groups);
    return match?.group(1)?.trim() ?? '';
  }
}

/// App 启动时如果订阅是开着的，把内核重新拉起来。
Future<void> ensureProxyCoreFromSubscription() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('proxy.subscription.v1');
    if (raw == null || raw.isEmpty) return;
    final subscription = ProxySubscription.fromJson(
      Map<String, dynamic>.from(jsonDecode(raw) as Map),
    );
    if (!subscription.enabled || subscription.config.isEmpty) return;
    final preferred = subscription.port >= 17890 &&
            subscription.port < 17890 + 50
        ? subscription.port
        : 0;
    await ProxyCore.instance.start(
      subscription.config,
      preferredPort: preferred,
    );
  } catch (_) {}
}
