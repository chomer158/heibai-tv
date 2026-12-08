import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_language.dart';

/// 开屏弹窗：后台「开屏弹窗」里配的文字 / 单图公告。
/// 启动时拉 /ds/config，启用就弹一次；同一个 introVersion 只弹一次。
class IntroPopupConfig {
  const IntroPopupConfig({
    required this.enabled,
    required this.image,
    required this.imageUrl,
    required this.title,
    required this.text,
    required this.link,
    required this.force,
    required this.oncePerVersion,
    required this.version,
    required this.countdown,
  });

  final bool enabled;

  /// 单图公告模式（整张图当弹窗）。
  final bool image;

  /// 配图地址；文字公告里显示在标题上方。
  final String imageUrl;
  final String title;
  final String text;
  final String link;
  final bool force;
  final bool oncePerVersion;
  final int version;

  /// 确定按钮读秒：N 秒内不能按。
  final int countdown;

  factory IntroPopupConfig.fromJson(Map<String, dynamic> json) =>
      IntroPopupConfig(
        enabled: json['introEnabled'] == true,
        image: json['introMode'] == 'image',
        imageUrl: (json['introImage'] as String? ?? '').trim(),
        title: (json['introTitle'] as String? ?? '').trim(),
        text: (json['introText'] as String? ?? '').trim(),
        link: (json['introLink'] as String? ?? '').trim(),
        force: json['introForce'] == true,
        oncePerVersion: json['introOncePerVersion'] != false,
        version: json['introVersion'] is num
            ? (json['introVersion'] as num).toInt()
            : 1,
        countdown: _countdownOf(json['introCountdown']),
      );

  static int _countdownOf(dynamic raw) {
    final n = raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}') ?? 0;
    return n.clamp(0, 60);
  }

  bool get hasContent =>
      title.isNotEmpty || text.isNotEmpty || link.isNotEmpty;
}

class IntroPopup {
  IntroPopup._();

  static const _host = 'https://f.huajijiang.app/ds/config';
  static const _prefsKey = 'intro.shown.version.v1';

  /// 启动时调一次；没有配置或已弹过就静默返回。
  static Future<void> maybeShow(BuildContext context) async {
    try {
      final config = await _fetch();
      if (config == null || !config.enabled) return;
      if (config.image && config.imageUrl.isEmpty) return;
      if (!config.image &&
          !config.hasContent &&
          config.title.isEmpty &&
          config.imageUrl.isEmpty) {
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      if (config.oncePerVersion &&
          prefs.getInt(_prefsKey) == config.version) {
        return;
      }
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: !config.force,
        barrierColor: Colors.black54,
        builder: (context) => _IntroDialog(config: config),
      );
      if (config.oncePerVersion) {
        await prefs.setInt(_prefsKey, config.version);
      }
    } catch (_) {}
  }

  static Future<IntroPopupConfig?> _fetch() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(Uri.parse(_host));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(
        const Duration(seconds: 8),
      );
      if (response.statusCode != 200) return null;
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 8));
      final data = jsonDecode(body);
      if (data is! Map) return null;
      return IntroPopupConfig.fromJson(Map<String, dynamic>.from(data));
    } finally {
      client.close(force: true);
    }
  }
}

class _IntroDialog extends StatefulWidget {
  const _IntroDialog({required this.config});

  final IntroPopupConfig config;

  @override
  State<_IntroDialog> createState() => _IntroDialogState();
}

class _IntroDialogState extends State<_IntroDialog> {
  Timer? _timer;
  late int _remaining = widget.config.countdown;

  @override
  void initState() {
    super.initState();
    if (_remaining > 0) {
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        setState(() => _remaining = _remaining > 0 ? _remaining - 1 : 0);
        if (_remaining <= 0) timer.cancel();
      });
    }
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

  String get _buttonLabel {
    if (_remaining > 0) return '$_remaining 秒';
    return widget.config.link.isEmpty ? tr('确定') : tr('去看看');
  }

  void _close() {
    if (_remaining > 0) return;
    Navigator.of(context).pop();
    if (widget.config.link.isNotEmpty) unawaited(_open());
  }

  Widget _image() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.network(
        widget.config.imageUrl,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => Container(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          padding: const EdgeInsets.all(20),
          child: Text(tr('图片加载失败')),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    final Widget dialog;
    if (config.image) {
      dialog = Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              onTap: config.link.isEmpty ? null : _open,
              child: _image(),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _remaining > 0 ? null : _close,
              child: Text(_buttonLabel),
            ),
          ],
        ),
      );
    } else {
      dialog = AlertDialog(
        title: config.title.isEmpty ? null : Text(config.title),
        content: (config.imageUrl.isEmpty && config.text.isEmpty)
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (config.imageUrl.isNotEmpty) ...[
                    _image(),
                    const SizedBox(height: 12),
                  ],
                  if (config.text.isNotEmpty)
                    Text(
                      config.text,
                      style: const TextStyle(fontSize: 14, height: 1.7),
                    ),
                ],
              ),
        actions: [
          FilledButton(
            onPressed: _remaining > 0 ? null : _close,
            child: Text(_buttonLabel),
          ),
        ],
      );
    }
    // 强制展示：返回键也不能关（点背景已经由 barrierDismissible 拦住）。
    return PopScope(canPop: !config.force, child: dialog);
  }
}
