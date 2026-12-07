import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_language.dart';

/// 开屏弹窗：后台「软件配置 → 开屏弹窗」里配的文字/图片弹窗。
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
  });

  final bool enabled;
  final bool image;
  final String imageUrl;
  final String title;
  final String text;
  final String link;
  final bool force;
  final bool oncePerVersion;
  final int version;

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
      );

  bool get hasContent => title.isNotEmpty || text.isNotEmpty || link.isNotEmpty;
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
      if (!config.image && !config.hasContent && config.title.isEmpty) return;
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

class _IntroDialog extends StatelessWidget {
  const _IntroDialog({required this.config});

  final IntroPopupConfig config;

  Future<void> _open() async {
    final link = config.link;
    if (link.isEmpty) return;
    try {
      await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (config.image) {
      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              onTap: config.link.isEmpty ? null : _open,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.network(
                  config.imageUrl,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => Container(
                    color: colors.surfaceContainerHigh,
                    padding: const EdgeInsets.all(20),
                    child: Text(tr('图片加载失败')),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () {
                Navigator.of(context).pop();
                if (config.link.isNotEmpty) unawaited(_open());
              },
              child: Text(config.link.isEmpty ? tr('确定') : tr('去看看')),
            ),
          ],
        ),
      );
    }
    return AlertDialog(
      title: config.title.isEmpty ? null : Text(config.title),
      content: config.text.isEmpty
          ? null
          : Text(
              config.text,
              style: const TextStyle(fontSize: 14, height: 1.7),
            ),
      actions: [
        FilledButton(
          onPressed: () {
            Navigator.of(context).pop();
            if (config.link.isNotEmpty) unawaited(_open());
          },
          child: Text(config.link.isEmpty ? tr('确定') : tr('去看看')),
        ),
      ],
    );
  }
}
