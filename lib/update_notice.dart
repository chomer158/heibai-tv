import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'announce_config.dart';
import 'app_update.dart';
import 'intro_popup.dart';
import 'ui/app_scope.dart';

/// 更新通告：后台填标题/正文/读秒，App 自己核对「当前版本是不是最新版」。
/// 当前版本 = 最新版、而且这一版还没弹过 → 弹一次（读秒）。
class UpdateNotice {
  UpdateNotice._();

  static const _seenKey = 'update.notice.version.v1';

  static Future<void> maybeShow(BuildContext context) async {
    try {
      final data = await AnnounceConfig.fetch();
      if (data == null) return;
      if (data['unEnabled'] != true) return;
      final title = (data['unTitle'] as String? ?? '').trim();
      final text = (data['unText'] as String? ?? '').trim();
      if (title.isEmpty && text.isEmpty) return;

      // 自动核实最新版本：只有「已经更新到最新版」才弹。
      final current = await currentAppVersion();
      final repository = AppScope.of(context).repository;
      // checkUpdate 只在「有新版」时返回内容；用一个极低版本号去问，
      // 才能拿到清单里的最新版本，再和当前版本比对。
      final probe = await repository.checkUpdate('0.0.0+0');
      final latestVersion = (probe?.version ?? '').trim();
      if (latestVersion.isEmpty) return;
      if (latestVersion != current) return;

      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_seenKey) == current) return;
      // 先记再弹，没点确定就杀 App 也不会重复。
      await prefs.setString(_seenKey, current);

      final raw = data['unCountdown'];
      final countdown =
          ((raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}') ?? 0))
              .clamp(0, 60);
      final config = IntroPopupConfig(
        enabled: true,
        image: false,
        imageUrl: '',
        title: title,
        text: text,
        link: (data['unLink'] as String? ?? '').trim(),
        force: data['unForce'] == true,
        oncePerVersion: false,
        version: 0,
        countdown: countdown,
      );
      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (ctx) => IntroDialog(config: config),
      );
    } catch (_) {
      // 拉不到清单就不打扰。
    }
  }
}
