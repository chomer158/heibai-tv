import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'announce_config.dart';
import 'app_update.dart';
import 'intro_popup.dart';

/// 更新通告：后台「更新通告」里配的内容。
/// 每次发新版本后，装了这一版的用户第一次打开 App 弹一次。
class UpdateNoticeConfig {
  const UpdateNoticeConfig({
    required this.enabled,
    required this.version,
    required this.title,
    required this.text,
    required this.image,
    required this.link,
    required this.jump,
    required this.countdown,
    required this.force,
  });

  final bool enabled;

  /// 目标 App 版本，比如 1.1.105（不带 +298）。
  final String version;
  final String title;
  final String text;
  final String image;
  final String link;
  final bool jump;
  final int countdown;
  final bool force;

  factory UpdateNoticeConfig.fromJson(Map<String, dynamic> json) =>
      UpdateNoticeConfig(
        enabled: json['unEnabled'] == true,
        version: (json['unVersion'] as String? ?? '').trim(),
        title: (json['unTitle'] as String? ?? '').trim(),
        text: (json['unText'] as String? ?? '').trim(),
        image: (json['unImage'] as String? ?? '').trim(),
        link: (json['unLink'] as String? ?? '').trim(),
        jump: json['unJump'] != false,
        countdown: _countdownOf(json['unCountdown']),
        force: json['unForce'] == true,
      );

  static int _countdownOf(dynamic raw) {
    final n = raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}') ?? 0;
    return n.clamp(0, 60).toInt();
  }

  bool get hasContent =>
      title.isNotEmpty || text.isNotEmpty || image.isNotEmpty;
}

class UpdateNotice {
  UpdateNotice._();

  static const _shownKey = 'update.notice.shown.version.v1';

  /// 启动时调一次；没开、没内容、不是这一版、这版已弹过都静默返回。
  static Future<void> maybeShow(BuildContext context) async {
    try {
      final data = await AnnounceConfig.fetch();
      if (data == null) return;
      final config = UpdateNoticeConfig.fromJson(data);
      if (!config.enabled || !config.hasContent) return;

      final target = _displayVersion(config.version);
      if (target.isEmpty) return;
      final current = _displayVersion(await currentAppVersion());
      // 只给装了「目标版本」的用户弹：老版本不打扰，更高版本不重复弹旧通告。
      if (current != target) return;

      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_shownKey) == target) return;
      // 先记「这版看过」再弹：没点确定就杀掉 App 也不会再弹。
      await prefs.setString(_shownKey, target);
      if (!context.mounted) return;

      await showDialog<void>(
        context: context,
        barrierDismissible: !config.force,
        barrierColor: Colors.black54,
        builder: (_) => IntroDialog(
          config: IntroPopupConfig(
            enabled: true,
            image: false,
            imageUrl: config.image,
            title: config.title,
            text: config.text,
            link: config.jump ? config.link : '',
            force: config.force,
            oncePerVersion: false,
            version: 0,
            countdown: config.countdown,
          ),
        ),
      );
    } catch (_) {}
  }

  /// "1.1.105+300" -> "1.1.105"；空就是空。
  static String _displayVersion(String raw) {
    return raw.split('+').first.trim();
  }
}
