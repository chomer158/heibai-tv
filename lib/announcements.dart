import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'inter_ad.dart';
import 'intro_popup.dart';
import 'announce_config.dart';

/// 前台实时下发：App 运行中每 45 秒拉一次 /ds/config，
/// 公告版本或广告内容变了就立刻弹，不用等下次冷启动。
class AnnouncementSync {
  AnnouncementSync._();

  static const _interval = Duration(seconds: 45);
  static const _introLiveKey = 'intro.live.version.v1';
  static const _introShownKey = 'intro.shown.version.v1';
  static const _interFpKey = 'inter.shown.fingerprint.v1';

  static Timer? _timer;
  static bool _busy = false;

  static void start(BuildContext context) {
    if (_timer != null) return;
    _timer = Timer.periodic(_interval, (_) => _tick(context));
  }

  static void stop() {
    _timer?.cancel();
    _timer = null;
  }

  static Future<void> _tick(BuildContext context) async {
    if (_busy || !context.mounted) return;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _busy = true;
    try {
      final data = await AnnounceConfig.fetch();
      if (data == null || !context.mounted) return;
      final prefs = await SharedPreferences.getInstance();

      final intro = IntroPopupConfig.fromJson(data);
      final liveVersion = prefs.getInt(_introLiveKey) ?? 0;
      final shownVersion = prefs.getInt(_introShownKey) ?? 0;
      final hasIntroContent = intro.image
          ? intro.imageUrl.isNotEmpty
          : (intro.title.isNotEmpty ||
                intro.text.isNotEmpty ||
                intro.imageUrl.isNotEmpty);
      final alreadyShownOnce =
          intro.oncePerVersion && intro.version == shownVersion;
      if (intro.enabled &&
          hasIntroContent &&
          !alreadyShownOnce &&
          intro.version != liveVersion) {
        await IntroPopup.showConfig(context, intro);
      }

      final ad = InterAdConfig.fromJson(data);
      if (ad.enabled &&
          ad.imageUrl.isNotEmpty &&
          ad.fingerprint != (prefs.getString(_interFpKey) ?? '')) {
        await InterAd.showConfig(context, ad);
      }
    } catch (_) {
      // 轮询失败不打扰用户，下一轮再试
    } finally {
      _busy = false;
    }
  }
}
