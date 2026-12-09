import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'announce_config.dart';

/// 开屏广告弹窗：后台「首页广告 → 开屏广告弹窗」里配的整屏广告。
/// 打开 App 后盖在首页上，右上角「跳过 Ns」倒计时，点广告图跳链接。
class InterAdConfig {
  const InterAdConfig({
    required this.enabled,
    required this.imageUrl,
    required this.link,
    required this.skipSeconds,
    required this.oncePerDay,
  });

  final bool enabled;
  final String imageUrl;
  final String link;
  final int skipSeconds;
  final bool oncePerDay;

  /// 广告内容的指纹：图/链接/跳过秒数/频率任一变了就算新广告。
  String get fingerprint =>
      '$imageUrl|$link|$skipSeconds|${oncePerDay ? 1 : 0}';

  factory InterAdConfig.fromJson(Map<String, dynamic> json) {
    final skip = json['interSkip'] is num
        ? (json['interSkip'] as num).toInt()
        : int.tryParse('${json['interSkip'] ?? ''}') ?? 5;
    return InterAdConfig(
      enabled: json['interEnabled'] == true,
      imageUrl: (json['interImage'] as String? ?? '').trim(),
      link: (json['interLink'] as String? ?? '').trim(),
      skipSeconds: skip.clamp(0, 15),
      oncePerDay: json['interPerDay'] != false,
    );
  }
}

class InterAd {
  InterAd._();

  static const _prefsKey = 'inter.shown.date.v1';
  static const _fpKey = 'inter.shown.fingerprint.v1';

  /// App 启动后调一次；没配置、图片空、今天已弹过就返回。
  static Future<void> maybeShow(BuildContext context) async {
    try {
      final config = await fetchConfig();
      if (config == null || !config.enabled || config.imageUrl.isEmpty) {
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      final today = _dayKey(DateTime.now());
      if (config.oncePerDay && prefs.getString(_prefsKey) == today) return;
      await showConfig(context, config);
    } catch (_) {}
  }

  /// 实时轮询用：只取配置，不弹。
  static Future<InterAdConfig?> fetchConfig() async {
    final data = await AnnounceConfig.fetch();
    if (data == null) return null;
    return InterAdConfig.fromJson(data);
  }

  /// 直接弹一份已经取到的广告（启动与实时轮询共用）。
  static Future<void> showConfig(
    BuildContext context,
    InterAdConfig config,
  ) async {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black,
      useSafeArea: false,
      builder: (context) => _InterAdDialog(config: config),
    );
    final prefs = await SharedPreferences.getInstance();
    if (config.oncePerDay) {
      await prefs.setString(_prefsKey, _dayKey(DateTime.now()));
    }
    await prefs.setString(_fpKey, config.fingerprint);
  }

  static String _dayKey(DateTime time) =>
      '${time.year}-${time.month.toString().padLeft(2, '0')}-'
      '${time.day.toString().padLeft(2, '0')}';
}

class _InterAdDialog extends StatefulWidget {
  const _InterAdDialog({required this.config});

  final InterAdConfig config;

  @override
  State<_InterAdDialog> createState() => _InterAdDialogState();
}

class _InterAdDialogState extends State<_InterAdDialog> {
  Timer? _timer;
  late int _remaining = widget.config.skipSeconds;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    if (_remaining <= 0) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _remaining = _remaining > 0 ? _remaining - 1 : 0);
      if (_remaining <= 0) timer.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _open() async {
    final link = widget.config.link;
    if (link.isEmpty) return;
    try {
      await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  void _skip() {
    if (_remaining > 0) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    return Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: config.link.isEmpty ? null : _open,
              child: InteractiveViewer(
                maxScale: 1,
                child: Image.network(
                  config.imageUrl,
                  fit: BoxFit.contain,
                  alignment: Alignment.center,
                  loadingBuilder: (context, child, progress) =>
                      progress == null ? child : const Center(
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  errorBuilder: (_, __, ___) => const Center(
                    child: Text(
                      '广告图加载失败',
                      style: TextStyle(color: Colors.white70),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + 12,
            right: 14,
            child: GestureDetector(
              onTap: _remaining > 0 ? null : _skip,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: Colors.white24),
                ),
                child: Text(
                  _remaining > 0 ? '跳过 $_remaining s' : '跳过',
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
            ),
          ),
          Positioned(
            left: 14,
            bottom: MediaQuery.of(context).padding.bottom + 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: Colors.white24),
              ),
              child: const Text(
                '广告',
                style: TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
