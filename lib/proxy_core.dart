import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_language.dart';
import 'proxy_subscription.dart';

/// 内置 Mihomo 内核：订阅配置直接跑在 App 里，只给本 App 用。
///
/// 2026-12-08：不再整段照抄订阅里的 rules / proxy-groups。
/// 订阅的规则里有 GEOIP / GEOSITE，需要 GeoIP.dat 之类的数据文件，
/// App 的数据目录是空的，内核会先去下载，网不通就一直卡着起不来。
/// 现在只保留 proxies，自己生成一个「自动选择」（url-test，内核自己测速）
/// 和一个 select 组，规则只有一条 MATCH，启动又快又稳。
class ProxyCore {
  ProxyCore._();
  static final ProxyCore instance = ProxyCore._();

  static const _portStart = 17890;
  static const _portCount = 50;
  static const _channel = MethodChannel('duanju/device');

  Process? _process;
  int _port = 0;
  String _log = '';
  Future<void>? _ready;
  bool get running => _process != null;
  int get port => _port;
  bool get supported => Platform.isAndroid;

  /// 启动时内核还在拉起来的这段，首页要等它一下再发请求，
  /// 不然头几次网络请求会直接撞在「代理还没监听」上。
  Future<void> get ready => _ready ?? Future<void>.value();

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

  /// [node] 为空 = 自动选择（url-test 自己挑最快的）；否则固定走这个名字的节点。
  Future<int> start(
    String subscriptionYaml, {
    int preferredPort = 0,
    String node = '',
  }) async {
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
      _buildConfig(subscriptionYaml, port, node),
      flush: true,
    );
    final process = await Process.start(
      binary,
      ['-d', dir.path, '-f', config.path],
      runInShell: false,
    );
    _process = process;
    _port = port;
    _log = '';
    process.stdout
        .transform(utf8.decoder)
        .listen((chunk) => _remember(chunk));
    process.stderr
        .transform(utf8.decoder)
        .listen((chunk) => _remember(chunk));
    unawaited(
      process.exitCode.then((_) {
        if (identical(_process, process)) _process = null;
      }),
    );
    final ready = await _waitForPort(port, const Duration(seconds: 20));
    if (!ready) {
      final reason = _tail();
      await stop();
      throw StateError(
        reason.isEmpty
            ? tr('代理内核没能启动，换个订阅或节点再试')
            : tr('代理内核没能启动：{0}', [reason]),
      );
    }
    return port;
  }

  void _remember(String chunk) {
    if (chunk.isEmpty) return;
    _log += chunk;
    if (_log.length > 4000) _log = _log.substring(_log.length - 4000);
  }

  String _tail() {
    final lines = _log
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (lines.isEmpty) return '';
    return lines.last.length > 160 ? lines.last.substring(0, 160) : lines.last;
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

  /// 订阅里能选的节点名（供设置页列出来）。
  List<String> nodesOf(String subscriptionYaml) {
    final source = subscriptionYaml.trim();
    if (source.isEmpty) return const [];
    return _proxyNames(_section(source, 'proxies'));
  }

  String _buildConfig(String raw, int port, String node) {
    final source = raw.trim();
    if (source.isEmpty) throw StateError(tr('订阅是空的'));
    final proxies = _section(source, 'proxies');
    final providers = _section(source, 'proxy-providers');
    if (proxies.isEmpty && providers.isEmpty) {
      throw StateError(tr('这个订阅不是 Clash / Mihomo 格式，暂时接不了'));
    }
    final names = _proxyNames(proxies);
    final picked = node.isNotEmpty && names.contains(node) ? node : '';
    final groups = <String>[];
    if (names.isNotEmpty) {
      groups.add(
        '  - name: ${_q('APP-AUTO')}\n'
        '    type: url-test\n'
        '    url: ${_q('http://www.gstatic.com/generate_204')}\n'
        '    interval: 300\n'
        '    tolerance: 50\n'
        '    proxies: [${names.map(_q).join(', ')}]',
      );
    } else if (providers.isNotEmpty) {
      // provider 型订阅：节点在远端，用 use 引用。
      final key = RegExp(
        r'^\s*([A-Za-z0-9_\-]+):\s*$',
        multiLine: true,
      ).firstMatch(providers.replaceFirst('proxy-providers:', ''))?.group(1);
      if (key != null) {
        groups.add(
          '  - name: ${_q('APP-AUTO')}\n'
          '    type: url-test\n'
          '    url: ${_q('http://www.gstatic.com/generate_204')}\n'
          '    interval: 300\n'
          '    use: [${_q(key)}]',
        );
      }
    }
    if (groups.isEmpty) {
      throw StateError(tr('这个订阅里没有可用的节点'));
    }
    final target = picked.isEmpty ? 'APP-AUTO' : 'APP-NODE';
    if (picked.isNotEmpty) {
      groups.add(
        '  - name: ${_q('APP-NODE')}\n'
        '    type: select\n'
        '    proxies: [${_q(picked)}]',
      );
    }
    return 'mixed-port: $port\n'
        'allow-lan: false\n'
        'mode: rule\n'
        'log-level: warning\n'
        'external-controller: 127.0.0.1:${port + 1}\n'
        '$proxies\n'
        '${providers.isEmpty ? '' : '$providers\n'}'
        'proxy-groups:\n'
        '${groups.join('\n')}\n'
        'rules:\n'
        '  - ${_q('MATCH,$target')}\n';
  }

  String _q(String value) {
    final escaped = value
        .replaceAll('\\', r'\\')
        .replaceAll('"', r'\"');
    return '"$escaped"';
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

  /// 订阅里的节点名。两种写法都认：
  /// `    - { name: XX, type: ... }` 和 `    - name: XX`。
  List<String> _proxyNames(String proxies) {
    final names = <String>[];
    final seen = <String>{};
    for (final line in proxies.split('\n')) {
      String? name;
      final flow = RegExp(r'-\s*\{\s*name:\s*(.+?)\s*,\s*type:').firstMatch(line);
      if (flow != null) {
        name = flow.group(1);
      } else {
        final block = RegExp(r'^\s*-\s*name:\s*(.+?)\s*$').firstMatch(line);
        if (block != null) name = block.group(1);
      }
      if (name == null) continue;
      var value = name.trim();
      if (value.length >= 2 &&
          ((value.startsWith("'") && value.endsWith("'")) ||
              (value.startsWith('"') && value.endsWith('"')))) {
        value = value.substring(1, value.length - 1);
      }
      if (value.isEmpty) continue;
      if (RegExp(r'^[\w\-]+$').hasMatch(value) &&
          (value == 'DIRECT' || value == 'REJECT')) {
        continue;
      }
      if (seen.add(value)) names.add(value);
    }
    return names;
  }
}

/// App 启动时如果订阅是开着的，把内核重新拉起来。
Future<void> ensureProxyCoreFromSubscription() {
  final future = _ensureProxyCore();
  ProxyCore.instance._ready = future;
  return future;
}

Future<void> _ensureProxyCore() async {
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
      node: subscription.node,
    );
  } catch (_) {}
}
