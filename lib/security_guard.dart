import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_language.dart';
import 'diary_service.dart';

/// 打包时写入的发布证书 SHA-256（小写、无冒号）。空 = 本地构建，不做签名校验。
const String _expectedSignature = String.fromEnvironment('SIGNING_CERT_SHA256');

/// 严格模式：检出注入/调试环境时直接退出。默认关闭，避免误伤电视盒子等特殊设备。
const bool _strictMode = bool.fromEnvironment('SECURITY_STRICT');

/// 注入框架在 /proc/self/maps 里留下的特征。
const List<String> _hookMarks = <String>[
  'frida',
  'gum-js-loop',
  'gadget',
  'linjector',
  'xposed',
  'substrate',
];

/// 常见的 root / 越狱痕迹。只记录不拦截：电视盒子和部分国产系统自带 su 很常见。
const List<String> _rootMarks = <String>[
  '/system/app/Superuser.apk',
  '/system/xbin/su',
  '/system/bin/su',
  '/sbin/su',
  '/data/local/su',
  '/data/local/xbin/su',
  '/data/adb/magisk',
];

/// 原生核心判定安装包不可信时抛出，界面会切到「安装包校验未通过」页。
class PackageIntegrityException implements Exception {
  PackageIntegrityException(this.message);

  final String message;

  @override
  String toString() => message;
}

class SecurityReport {  const SecurityReport({
    this.blocked = false,
    this.reason = '',
    this.signals = const <String>[],
  });

  final bool blocked;
  final String reason;
  final List<String> signals;
}

/// 运行环境自检。只做判断，不改任何用户数据。
class SecurityGuard {
  static const MethodChannel _channel = MethodChannel('duanju/device');
  static Timer? _watch;
  static bool _logged = false;

  /// 启动时调用一次。异常一律吞掉，宁可放过也不误伤。
  static Future<SecurityReport> inspect() async {
    if (!Platform.isAndroid) return const SecurityReport();
    final signals = <String>[];
    var blocked = false;
    var reason = '';

    final info = await _nativeInfo();
    final actual = _normalize(info?['signature'] as String?);
    final expected = _normalize(_expectedSignature);

    if (kReleaseMode && expected.isNotEmpty) {
      if (actual.isNotEmpty && actual != expected) {
        blocked = true;
        reason = 'signature';
        signals.add('签名不符');
      } else if (actual.isEmpty) {
        signals.add('签名读取失败');
      }
    }
    if (kReleaseMode && info?['debuggable'] == true) {
      blocked = true;
      reason = reason.isEmpty ? 'debuggable' : reason;
      signals.add('调试构建');
    }

    final tracer = await _tracerPid();
    if (tracer > 0) signals.add('调试附加(pid $tracer)');
    signals.addAll(await _hookingArtifacts());
    signals.addAll(await _rootArtifacts());

    if (_strictMode && signals.isNotEmpty && !blocked) {
      blocked = true;
      reason = 'strict';
    }

    _log(signals);
    return SecurityReport(
      blocked: blocked,
      reason: reason,
      signals: List<String>.unmodifiable(signals),
    );
  }

  /// 运行中定时复查：Frida 可以在启动后才挂上来。
  static void startWatch() {
    if (!Platform.isAndroid) return;
    _watch?.cancel();
    _watch = Timer.periodic(const Duration(seconds: 15), (_) async {
      final tracer = await _tracerPid();
      final hooks = await _hookingArtifacts();
      if (tracer <= 0 && hooks.isEmpty) return;
      final signals = <String>[
        if (tracer > 0) '调试附加',
        ...hooks,
      ];
      _log(signals);
      if (_strictMode) exit(0);
    });
  }

  static void _log(List<String> signals) {
    if (signals.isEmpty || _logged) return;
    _logged = true;
    DiaryService.add('[Security] ${signals.join('、')}');
  }

  static Future<Map<String, dynamic>?> _nativeInfo() async {
    try {
      return await _channel
          .invokeMapMethod<String, dynamic>('securityInfo')
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      return null;
    }
  }

  static String _normalize(String? value) =>
      (value ?? '').replaceAll(':', '').replaceAll(' ', '').toLowerCase();

  static Future<int> _tracerPid() async {
    try {
      final status = await File('/proc/self/status').readAsString();
      final match =
          RegExp('^TracerPid:\\s*(\\d+)', multiLine: true).firstMatch(status);
      return int.tryParse(match?.group(1) ?? '') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<List<String>> _hookingArtifacts() async {
    final found = <String>[];
    try {
      final maps = (await File('/proc/self/maps').readAsString()).toLowerCase();
      for (final mark in _hookMarks) {
        if (maps.contains(mark)) found.add('注入痕迹($mark)');
      }
    } catch (_) {
      // 读不到就不当作证据。
    }
    return found;
  }

  static Future<List<String>> _rootArtifacts() async {
    final found = <String>[];
    for (final path in _rootMarks) {
      try {
        if (File(path).existsSync() || Directory(path).existsSync()) {
          found.add('root($path)');
        }
      } catch (_) {
        // 权限不足属于正常情况。
      }
    }
    return found;
  }
}

/// 安装包校验不通过时的兜底界面。
class SecurityBlockedApp extends StatelessWidget {
  const SecurityBlockedApp({super.key, required this.report});

  final SecurityReport report;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF101014),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.gpp_maybe_outlined,
                  size: 64,
                  color: Color(0xFFFF7A59),
                ),
                const SizedBox(height: 20),
                Text(
                  tr('安装包校验未通过'),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  tr('请从官方渠道重新下载安装，被改动过的安装包无法继续使用。'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 14,
                    height: 1.6,
                    color: Color(0xFFB8B8C4),
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => exit(0),
                  child: Text(tr('退出')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
