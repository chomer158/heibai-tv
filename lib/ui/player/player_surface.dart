import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../app_language.dart';
import '../../diary_service.dart';
import '../../media_controls.dart';
import '../../playback_preferences.dart';
import '../../playback_session.dart';
import '../../source_account.dart';
import '../../webview_guard.dart';
import '../app_scope.dart';
import '../settings/source_account_view.dart';
import '../theme/motion.dart';
import '../widgets/contained_slider.dart';
import '../widgets/motion/motion_widgets.dart';
import 'cast_page.dart';
import 'danmaku_overlay.dart';
import 'fade_presence.dart';
import 'playback_handle.dart';
import 'playback_sheets.dart';
import 'age_probe.dart';
import 'player_lock.dart';
import 'player_status.dart';
import 'player_video.dart';
import 'swipe_controls.dart';
import 'web_player_page.dart';

/// 只认真正的播放地址：链接里 .m3u8 后面必须直接是 ? 或结尾，且不能是 AGE
/// 云解析页自己的域名（m3u8.wuzhoupai.com 之前被误当成播放地址）。
bool _isStreamUrl(String url) {
  final text = url.trim();
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return false;
  if (uri.host.endsWith('wuzhoupai.com')) return false;
  return RegExp(r'\.m3u8(\?|$)').hasMatch(text);
}

const _ageIframeProbeJs = r'''
(function(){
  try {
    var f = document.getElementById('iframeForVideo');
    if (!f) {
      var list = document.getElementsByTagName('iframe');
      for (var i = 0; i < list.length; i++) {
        var s = list[i].src || '';
        if (s.indexOf('url=') > 0 && s.indexOf('agedm.io') < 0) { f = list[i]; break; }
      }
    }
    if (f && f.src && window.AgeSrc && window.AgeSrc.postMessage) {
      window.AgeSrc.postMessage(f.src);
    }
  } catch (e) {}
})();
''';


const _ageUrlProbeJs = r'''
(function(){
  try {
    var u = '';
    try { u = (window.PlayConfig && window.PlayConfig.Url) || window.Vurl || ''; } catch (e) {}
    if (typeof u === 'string' && /\.m3u8(\?|$)/i.test(u)) return u;
    var v = document.querySelector('video');
    if (v && v.src && /\.m3u8(\?|$)/i.test(v.src)) return v.src;
  } catch (e) {}
  return '';
})();
''';


const _sharedAgeHookJs = r'''
(function(){
  try {
    if (!window.__ageReport) {
      window.__ageReport = function(u){
        try {
          if (!u || typeof u !== 'string') return;
          if (!/\.m3u8(\?|$)/i.test(u)) return;
          if (window.AgeMedia && window.AgeMedia.postMessage) window.AgeMedia.postMessage(u);
        } catch(e) {}
      };
    }
    var report = window.__ageReport;
    if (!window.__ageHooked) {
      window.__ageHooked = true;
      try {
        var of = window.fetch;
        if (of) window.fetch = function(input, init){
          try { report(typeof input === 'string' ? input : (input && input.url)); } catch(e) {}
          return of.apply(this, arguments);
        };
      } catch(e) {}
      try {
        var xo = XMLHttpRequest.prototype.open;
        XMLHttpRequest.prototype.open = function(m, u){
          try { report(u); } catch(e) {}
          return xo.apply(this, arguments);
        };
      } catch(e) {}
      try {
        var d = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'src');
        if (d && d.set) {
          Object.defineProperty(HTMLMediaElement.prototype, 'src', {
            configurable: true,
            get: d.get,
            set: function(v){ try { report(String(v)); } catch(e) {} return d.set.call(this, v); }
          });
        }
      } catch(e) {}
    }
    // hls.js 是后加载的：每次都补一次补丁，别只钩第一次。
    try {
      var LS = window.Hls;
      if (LS && LS.prototype && LS.prototype.loadSource && !LS.prototype.__agePatched) {
        var ol = LS.prototype.loadSource;
        LS.prototype.loadSource = function(u){ try { report(String(u)); } catch(e) {} return ol.apply(this, arguments); };
        LS.prototype.__agePatched = true;
      }
    } catch(e) {}
  } catch(e) {}
})();
''';


String formatClock(Duration value) {
  final seconds = value.inSeconds;
  String two(int number) => number.toString().padLeft(2, '0');
  final clock = '${two(seconds ~/ 60 % 60)}:${two(seconds % 60)}';
  return seconds >= 3600 ? '${seconds ~/ 3600}:$clock' : clock;
}

enum _Popup { quality, speed, fit, sleep, volume }

class PlayerSurface extends StatefulWidget {
  const PlayerSurface({
    super.key,
    required this.handle,
    required this.hint,
    this.touch = false,
    required this.fullscreen,
    required this.wide,
    required this.onFullscreen,
    required this.onWide,
    this.onWheel,
    this.onPointerDown,
    this.onMiniWindow,
    required this.onSurface,
    required this.onSay,
  });
  final PlaybackHandle handle;
  final ValueListenable<String> hint;
  final bool touch;
  final bool fullscreen;
  final bool wide;
  final VoidCallback onFullscreen;
  final VoidCallback onWide;
  final bool Function(PointerSignalEvent)? onWheel;
  final bool Function(PointerDownEvent)? onPointerDown;
  final VoidCallback? onMiniWindow;
  final VoidCallback onSurface;
  final ValueChanged<String> onSay;

  @override
  State<PlayerSurface> createState() => _PlayerSurfaceState();
}

class _PlayerSurfaceState extends State<PlayerSurface> {
  final _danmakuInput = TextEditingController();
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final _links = {for (final popup in _Popup.values) popup: LayerLink()};
  Timer? _hideTimer;
  Timer? _pointerTimer;
  Timer? _closeTimer;
  Timer? _tapTimer;
  Timer? _streakTimer;
  int? _primaryPointer;
  Offset? _primaryDown;
  int? _secondaryPointer;
  Offset? _secondaryDown;
  Offset? _lastDesktopTap;
  int _streak = 0;
  int _streakTaps = 0;
  bool _holding = false;
  bool _visible = true;
  bool _overBar = false;
  bool _pointer = false;
  _Popup? _popup;
  double? _seekValue;
  double? _seekTarget;
  Timer? _seekTimer;
  Player? _bound;

  PlaybackSession get _session => widget.handle.session;

  void _endSeek() {
    _seekTimer?.cancel();
    _seekTarget = null;
    _seekValue = null;
  }

  void _injectAgeHookAuto(WebViewController c) {
    c.runJavaScript(_sharedAgeHookJs).catchError((_) => '');
    c.runJavaScript(_ageIframeProbeJs).catchError((_) => '');
  }

  Completer<String?>? _autoWebDone;
  OverlayEntry? _autoWebEntry;
  WebViewController? _autoWebCtl;

  /// 播放失败时自动开一个看不见的网页，让 AGE 自己的播放页把地址解出来。
  Future<String?> _resolveFromWeb(PlaybackSession session) async {
    DiaryService.add(
      '[AGE] 取址入口 已有网页=${_autoWebCtl != null} mounted=$mounted',
    );
    try {
      final value = await _resolveFromWebNow(session);
      DiaryService.add('[AGE] 取址返回 ${value == null ? '空' : '拿到地址'}');
      return value;
    } catch (error) {
      DiaryService.add('[AGE] 取址异常 $error');
      return null;
    }
  }

  Future<String?> _resolveFromWebNow(PlaybackSession session) {
    if (_autoWebCtl != null || !mounted) {
      DiaryService.add('[AGE] 跳过：上一个取址网页还没收掉');
      return Future<String?>.value(null);
    }
    final done = Completer<String?>();
    _autoWebDone = done;
    final drama = session.detail.drama;
    final episodes = session.lineEpisodes;
    if (episodes.isEmpty) {
      DiaryService.add('[AGE] 跳过：这一线路没有剧集');
      done.complete(null);
      return done.future;
    }
    final index = session.index.clamp(0, episodes.length - 1).toInt();
    final url =
        'https://www.agedm.io/play/${drama.sourceId}/${episodes[index].number}/1';
    late final WebViewController ctl;
    // AGE 的播放页把播放器塞在 yyds.wuzhoupai.com 的跨域 iframe 里，顶层 hook
    // 看不到里面的 m3u8。所以先读出 iframe 地址，再带着 agedm 的 Referer 单独
    // 打开它——那一步它自己是顶层页面，hook 才抓得到。
    var jumped = false;
    Timer? escalate;
    Future<void> openPlayerFrame(String src) async {
      if (jumped || done.isCompleted) return;
      final uri = Uri.tryParse(src.trim());
      if (uri == null || !uri.hasAuthority || uri.host.isEmpty) return;
      if (uri.host.endsWith('agedm.io')) return;
      jumped = true;
      DiaryService.add('[AGE] 读到播放器 iframe：${uri.host}');
      // 云解析页只认 agedm 的 Referer。先照最接近浏览器的路子直接开（会跟着 302
      // 走到真正的播放器域名上）。
      await ctl.loadRequest(uri, headers: const {'Referer': 'https://www.agedm.io/'});
      // 万一 WebView 把这个头吞了、落成一张空白页：再用 Dart 把页面取回来，
      // 整页塞进去，base URL 用重定向后的真实域名。
      escalate = Timer(const Duration(seconds: 6), () async {
        if (done.isCompleted) return;
        final page = await _fetchAgePlayerPage(uri.toString());
        if (page == null || done.isCompleted) return;
        DiaryService.add(
          '[AGE] 云解析页 ${page.html.length} 字节 base=${page.baseUrl}',
        );
        if (!page.html.contains('khd_play')) return;
        await ctl.loadHtmlString(page.html, baseUrl: page.baseUrl);
      });
    }

    ctl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..setUserAgent(
        'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
      )
      ..addJavaScriptChannel(
        'AgeMedia',
        onMessageReceived: (msg) {
          final u = msg.message.trim();
          if (u.isEmpty) return;
          if (!done.isCompleted) done.complete(u);
        },
      )
      ..addJavaScriptChannel(
        'AgeSrc',
        onMessageReceived: (msg) => openPlayerFrame(msg.message),
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: guardNavigation,
          onPageStarted: (_) => _injectAgeHookAuto(ctl),
          onPageFinished: (_) => _injectAgeHookAuto(ctl),
        ),
      )
      ..loadRequest(Uri.parse(url));
    _autoWebCtl = ctl;
    try {
      final overlay = Overlay.of(context, rootOverlay: true);
      final entry = OverlayEntry(
        builder: (_) => Positioned(
          left: 0,
          top: 0,
          child: IgnorePointer(
            child: Opacity(
              opacity: .01,
              child: SizedBox(
                width: 3,
                height: 3,
                child: WebViewWidget(controller: ctl),
              ),
            ),
          ),
        ),
      );
      _autoWebEntry = entry;
      overlay.insert(entry);
      DiaryService.add('[AGE] 隐藏网页已挂上');
    } catch (error) {
      // 挂不上就把标记清掉，否则以后每次取址都会被这一条卡住。
      DiaryService.add('[AGE] 隐藏网页挂不上 $error');
      _autoWebCtl = null;
      _autoWebDone = null;
      if (!done.isCompleted) done.complete(null);
      return done.future;
    }
    final loop = Timer.periodic(const Duration(milliseconds: 700), (t) async {
      if (done.isCompleted) {
        t.cancel();
        return;
      }
      _injectAgeHookAuto(ctl);
      // 不靠网络钩子也行：云解析页会把解密后的地址写回 Vurl / PlayConfig。
      final direct = await _readAgeUrl(ctl);
      if (direct != null && !done.isCompleted) {
        DiaryService.add('[AGE] 页面变量里读到地址');
        done.complete(direct);
      }
    });
    Future<void>.delayed(const Duration(seconds: 45), () {
      if (!done.isCompleted) {
        DiaryService.add('[AGE] 取址超时');
        done.complete(null);
      }
    });
    return done.future.whenComplete(() {
      loop.cancel();
      escalate?.cancel();
      _autoWebEntry?.remove();
      _autoWebEntry = null;
      _autoWebCtl = null;
      _autoWebDone = null;
    });
  }

  /// 直接问页面要地址：云解析页解密完会把 m3u8 写回 Vurl / PlayConfig.Url。
  Future<String?> _readAgeUrl(WebViewController c) async {
    try {
      final raw = await c.runJavaScriptReturningResult(_ageUrlProbeJs);
      final text = raw.toString().replaceAll('"', '').trim();
      if (text.startsWith('http') && _isStreamUrl(text)) return text;
    } catch (_) {}
    return null;
  }

  /// 取 AGE 云解析页的 HTML（带回重定向之后的真实域名）。这个页面只认
  /// agedm 的 Referer，WebView 直接开会被弹去 about:blank。
  Future<({String html, String baseUrl})?> _fetchAgePlayerPage(String url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final request = await client.getUrl(Uri.parse(url));
      request.headers.set(HttpHeaders.refererHeader, 'https://www.agedm.io/');
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
      );
      final response = await request.close();
      if (response.statusCode != 200) return null;
      final html = await response.transform(utf8.decoder).join();
      var base = Uri.parse(url);
      for (final redirect in response.redirects) {
        base = base.resolveUri(redirect.location);
      }
      return (html: html, baseUrl: '${base.origin}/');
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  @override
  void initState() {
    super.initState();
    _session.setWebResolver(_resolveFromWeb);
    globalWebResolver = _resolveFromWeb;
    DiaryService.add('[AGE] 播放页挂上，已注册取址');
    _session.addListener(_bind);
    _bind();
  }

  void _bind() {
    final player = _session.player;
    if (identical(player, _bound)) return;
    _bound = player;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    final stream = player.stream;
    _subscriptions.add(
      stream.position.listen((position) {
        final target = _seekTarget;
        if (target != null && (position.inMilliseconds - target).abs() < 1000) {
          _endSeek();
        }
        if (_controlsVisible) _refresh();
      }),
    );
    _subscriptions.add(
      stream.buffer.listen((_) {
        if (_controlsVisible) _refresh();
      }),
    );
    for (final changes in [stream.duration, stream.buffering, stream.volume]) {
      _subscriptions.add(changes.listen((_) => _refresh()));
    }
    _subscriptions.add(
      stream.playing.listen((playing) {
        if (playing) _scheduleHide();
        _refresh();
      }),
    );
  }

  @override
  void dispose() {
    _danmakuInput.dispose();
    _session.setWebResolver(null);
    if (globalWebResolver == _resolveFromWeb) globalWebResolver = null;
    _autoWebEntry?.remove();
    _autoWebEntry = null;
    _session.removeListener(_bind);
    _hideTimer?.cancel();
    _pointerTimer?.cancel();
    _closeTimer?.cancel();
    _seekTimer?.cancel();
    _tapTimer?.cancel();
    _streakTimer?.cancel();
    if (_holding) _session.endBoost();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  bool get _controlsVisible =>
      !_session.locked &&
      (_visible || _session.paused || _session.stalled || !_session.ready);

  bool get _lockable => widget.touch && widget.fullscreen && !desktopPlatform;

  void _lock() {
    _pressEnd();
    _tapTimer?.cancel();
    _hideTimer?.cancel();
    if (_streak != 0) setState(_commitStreak);
    _close();
    unawaited(HapticFeedback.selectionClick());
    _session.setLocked(true);
    widget.onSay(tr('已锁定，点屏幕显示锁图标'));
  }

  void _unlock() {
    unawaited(HapticFeedback.selectionClick());
    _session.setLocked(false);
    _show();
    widget.onSay(tr('已解锁'));
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(Duration(milliseconds: widget.touch ? 3000 : 500), () {
      final state = _session.player.state;
      if (!mounted ||
          _overBar ||
          _popup != null ||
          _seekValue != null ||
          !state.playing ||
          state.buffering ||
          _session.boosting) {
        return;
      }
      setState(() => _visible = false);
    });
  }

  void _movePointer() {
    if (!_pointer) setState(() => _pointer = true);
    _pointerTimer?.cancel();
    _pointerTimer = Timer(const Duration(seconds: 1), () {
      if (mounted) setState(() => _pointer = false);
    });
  }

  void _show() {
    if (!mounted) return;
    if (!_visible) setState(() => _visible = true);
    _scheduleHide();
  }

  void _open(_Popup popup) {
    _closeTimer?.cancel();
    if (_popup != popup) setState(() => _popup = popup);
    _show();
  }

  void _closeLater() {
    _closeTimer?.cancel();
    _closeTimer = Timer(const Duration(milliseconds: 200), _close);
  }

  void _close() {
    _closeTimer?.cancel();
    if (!mounted || _popup == null) return;
    setState(() => _popup = null);
    _scheduleHide();
  }

  void _toggleControls() {
    if (_visible && !_session.paused && _session.ready && !_session.stalled) {
      _hideTimer?.cancel();
      setState(() => _visible = false);
    } else {
      _show();
    }
  }

  void _tapUp(TapUpDetails details, double width) {
    widget.onSurface();
    final x = details.localPosition.dx;
    final side = !_session.store.playbackPreferences.doubleTapSeek
        ? 0
        : x < width / 4
        ? -1
        : x > width * 3 / 4
        ? 1
        : 0;
    if (_streak != 0) {
      if (side == _streak.sign) return _streakTap(side);
      setState(_commitStreak);
    }
    if (_tapTimer?.isActive ?? false) {
      _tapTimer!.cancel();
      if (side == 0) {
        _session.togglePlayback();
      } else {
        _startStreak(side);
      }
      return;
    }
    _tapTimer = Timer(const Duration(milliseconds: 300), _toggleControls);
  }

  void _wheel(PointerSignalEvent event) {
    if (_overBar || _popup != null) return;
    widget.onWheel?.call(event);
  }

  void _pointerDown(PointerDownEvent event) {
    if (_overBar || _popup != null) return;
    widget.onPointerDown?.call(event);
  }

  void _desktopPointerDown(PointerDownEvent event) {
    _pointerDown(event);
    if (event.buttons == kPrimaryMouseButton) {
      _primaryPointer = event.pointer;
      _primaryDown = event.position;
    } else if (event.buttons == kSecondaryMouseButton) {
      _secondaryPointer = event.pointer;
      _secondaryDown = event.position;
    }
  }

  void _desktopPointerMove(PointerMoveEvent event) {
    if (event.pointer == _primaryPointer &&
        _primaryDown != null &&
        (event.position - _primaryDown!).distance > kTouchSlop) {
      _primaryPointer = null;
      _primaryDown = null;
    }
    if (event.pointer == _secondaryPointer &&
        _secondaryDown != null &&
        (event.position - _secondaryDown!).distance > kTouchSlop) {
      _secondaryPointer = null;
      _secondaryDown = null;
    }
  }

  void _desktopPointerUp(PointerUpEvent event) {
    if (event.pointer == _primaryPointer) {
      final down = _primaryDown;
      _primaryPointer = null;
      _primaryDown = null;
      if (down == null || (event.position - down).distance > kTouchSlop) {
        return;
      }
      if ((_tapTimer?.isActive ?? false) &&
          _lastDesktopTap != null &&
          (event.position - _lastDesktopTap!).distance <= kDoubleTapSlop) {
        _tapTimer!.cancel();
        _lastDesktopTap = null;
        widget.onFullscreen();
        return;
      }
      _lastDesktopTap = event.position;
      _tapTimer?.cancel();
      _tapTimer = Timer(kDoubleTapTimeout, () {
        _lastDesktopTap = null;
        if (!mounted) return;
        widget.onSurface();
        _session.togglePlayback();
      });
      return;
    }
    if (event.pointer == _secondaryPointer) {
      final down = _secondaryDown;
      _secondaryPointer = null;
      _secondaryDown = null;
      if (down == null ||
          widget.fullscreen ||
          (event.position - down).distance > kTouchSlop) {
        return;
      }
      widget.onWide();
    }
  }

  void _desktopPointerCancel(PointerCancelEvent event) {
    if (event.pointer == _primaryPointer) {
      _primaryPointer = null;
      _primaryDown = null;
    }
    if (event.pointer == _secondaryPointer) {
      _secondaryPointer = null;
      _secondaryDown = null;
    }
  }

  void _startStreak(int side) {
    final duration = _session.player.state.duration;
    if (!_session.ready || duration <= Duration.zero) return;
    _streak = side;
    _streakTaps = 0;
    unawaited(HapticFeedback.selectionClick());
    _armStreak();
  }

  void _streakTap(int side) {
    _streakTaps++;
    if (_streakTaps.isEven) {
      _streak += side;
      unawaited(HapticFeedback.selectionClick());
    }
    _armStreak();
  }

  void _armStreak() {
    _streakTimer?.cancel();
    _streakTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(_commitStreak);
    });
    setState(() {});
  }

  void _commitStreak() {
    _streakTimer?.cancel();
    final steps = _streak;
    _streak = 0;
    final state = _session.player.state;
    if (steps == 0 || !_session.ready || state.duration <= Duration.zero) {
      return;
    }
    final target = (state.position.inMilliseconds + steps * 10000).clamp(
      0,
      state.duration.inMilliseconds,
    );
    unawaited(_session.seekTo(Duration(milliseconds: target)));
  }

  void _pressStart() {
    if (!_session.ready) return;
    _session.holdBoost();
    unawaited(HapticFeedback.selectionClick());
    _holding = true;
  }

  void _pressEnd() {
    if (!_holding) return;
    _holding = false;
    _session.endBoost();
  }

  Future<void> _change(Future<void> Function() change) async {
    _close();
    widget.onSurface();
    try {
      await change();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(tr('播放偏好未能保存，请重试'))));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _session,
    builder: (context, _) {
      final state = _session.player.state;
      final locked = _session.locked;
      final visible = _controlsVisible;
      final popup = visible ? _popup : null;
      return MouseRegion(
        onHover: (_) => _movePointer(),
        cursor: visible || _pointer
            ? MouseCursor.defer
            : SystemMouseCursors.none,
        child: Stack(
          fit: StackFit.expand,
          children: [
            PlayerVideo(
              key: ValueKey(_session.player),
              handle: widget.handle,
              player: _session.player,
              fit: _session.videoFit,
            ),
            DanmakuOverlay(
              controller: _session.danmaku,
              video: _session.videoSize,
              fit: _session.videoFit,
              style: _session.danmakuStyle,
            ),
            if (widget.touch)
              Listener(
                behavior: HitTestBehavior.translucent,
                onPointerSignal: _wheel,
                onPointerDown: _pointerDown,
                child: SwipeControls(
                  session: _session,
                  enabled: widget.fullscreen && !locked,
                  levels: _session.store.playbackPreferences.swipeLevels,
                  episodes: _session.store.playbackPreferences.swipeEpisodes,
                  child: LayoutBuilder(
                    builder: (context, constraints) => GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: locked
                          ? null
                          : (details) => _tapUp(details, constraints.maxWidth),
                      onLongPressStart: locked ? null : (_) => _pressStart(),
                      onLongPressEnd: locked ? null : (_) => _pressEnd(),
                      onLongPressCancel: locked ? null : _pressEnd,
                    ),
                  ),
                ),
              )
            else
              Listener(
                behavior: HitTestBehavior.opaque,
                onPointerSignal: _wheel,
                onPointerDown: _desktopPointerDown,
                onPointerMove: _desktopPointerMove,
                onPointerUp: _desktopPointerUp,
                onPointerCancel: _desktopPointerCancel,
              ),
            FadePresence(
              duration: Motion.medium,
              child: _session.ready && _session.stalled
                  ? const IgnorePointer(
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : null,
            ),
            FadePresence(
              duration: Motion.medium,
              child: _session.loading
                  ? PlaybackLoading(session: _session)
                  : null,
            ),
            FadePresence(
              duration: Motion.medium,
              child: switch (_session.error) {
                final error? => PlaybackFailure(
                  session: _session,
                  error: error,
                ),
                null => null,
              },
            ),
            _pausedMark(_session.ready && _session.paused),
            FadePresence(
              scaleFrom: .9,
              child: _streak != 0 ? _streakBadge() : null,
            ),
            IgnorePointer(
              ignoring: !visible,
              child: ExcludeFocus(
                excluding: !visible,
                child: AnimatedOpacity(
                  opacity: visible ? 1 : 0,
                  duration: state.playing
                      ? const Duration(milliseconds: 180)
                      : Duration.zero,
                  child: Listener(
                    onPointerDown: widget.touch ? (_) => _scheduleHide() : null,
                    child: _controls(context),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 80,
              child: MouseRegion(
                hitTestBehavior: HitTestBehavior.translucent,
                onEnter: (_) => _overBar = true,
                onHover: (_) => _show(),
                onExit: (_) {
                  _overBar = false;
                  _scheduleHide();
                },
              ),
            ),
            if (popup != null && widget.touch)
              GestureDetector(behavior: HitTestBehavior.opaque, onTap: _close),
            if (popup != null)
              Positioned(
                left: 0,
                top: 0,
                child: CompositedTransformFollower(
                  link: _links[popup]!,
                  showWhenUnlinked: false,
                  targetAnchor: Alignment.topCenter,
                  followerAnchor: Alignment.bottomCenter,
                  offset: const Offset(0, -6),
                  child: MouseRegion(
                    onEnter: (_) => _closeTimer?.cancel(),
                    onExit: (_) => _closeLater(),
                    child: _PopupEnter(
                      key: ValueKey(popup),
                      child: _popupBody(context, popup),
                    ),
                  ),
                ),
              ),
            _hint(),
            if (_session.saveWarning case final warning?) _saveWarning(warning),
            PlayerLockOverlay(
              locked: locked,
              alignments: [Alignment.centerLeft, Alignment.centerRight],
              padding: const EdgeInsets.only(left: 20, right: 20),
              onUnlock: _unlock,
              onBlocked: () => widget.onSay(tr('已锁定，点击锁图标解锁')),
            ),
          ],
        ),
      );
    },
  );

  Widget _pausedMark(bool shown) => Positioned(
    right: 20,
    bottom: 92,
    child: IgnorePointer(
      child: AnimatedOpacity(
        opacity: shown ? 1 : 0,
        duration: Motion.of(context, Motion.short),
        curve: shown ? Motion.enter : Motion.exit,
        child: AnimatedScale(
          scale: shown ? 1 : .8,
          duration: Motion.of(context, Motion.short),
          curve: shown ? Motion.enter : Motion.exit,
          child: Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: .4),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.play_arrow_rounded,
              size: 42,
              color: Colors.white.withValues(alpha: .9),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _streakBadge() {
    final forward = _streak > 0;
    return IgnorePointer(
      child: Align(
        alignment: Alignment(forward ? .75 : -.75, 0),
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: .5),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              Icon(
                forward
                    ? Icons.fast_forward_rounded
                    : Icons.fast_rewind_rounded,
                size: 20,
                color: Colors.white,
              ),
              Text(
                tr('{0} {1} 秒', [
                  forward ? tr('快进') : tr('快退'),
                  _streak.abs() * 10,
                ]),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _danmakuBar(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return TextField(
      controller: _danmakuInput,
      style: const TextStyle(fontSize: 13, color: Colors.white),
      textInputAction: TextInputAction.send,
      onSubmitted: (value) {
        final text = value.trim();
        if (text.isEmpty) return;
        _danmakuInput.clear();
        unawaited(_sendDanmaku(text));
      },
      decoration: InputDecoration(
        isDense: true,
        hintText: tr('说个弹幕…'),
        hintStyle: TextStyle(
          fontSize: 13,
          color: Colors.white.withValues(alpha: .6),
        ),
        prefixIcon: Icon(
          Icons.subtitles_rounded,
          size: 18,
          color: colors.primaryFixedDim,
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 34),
        filled: true,
        fillColor: Colors.white.withValues(alpha: .14),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 8,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(17),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  Future<void> _sendDanmaku(String text) async {
    final error = await _session.sendDanmaku(text);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error ?? tr('弹幕发出去了'))),
    );
  }

  Widget _controls(BuildContext context) {
    final state = _session.player.state;
    final duration = state.duration;
    final max = duration.inMilliseconds > 0
        ? duration.inMilliseconds.toDouble()
        : 1.0;
    final position = (_seekValue ?? state.position.inMilliseconds.toDouble())
        .clamp(0.0, max);
    final colors = Theme.of(context).colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: [
        const IgnorePointer(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: double.infinity,
              height: 200,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0xC7000000)],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_lockable)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 20),
              child: PlayerLockButton(locked: false, onPressed: _lock),
            ),
          ),
        if (_session.danmakuSupported && !_session.audio)
          Positioned(
            left: 24,
            right: 24,
            bottom: 84,
            height: 34,
            child: _danmakuBar(context),
          ),
        Positioned(
          left: 6,
          right: 6,
          bottom: 52,
          height: 28,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              activeTrackColor: colors.primary,
              thumbColor: colors.primary,
              inactiveTrackColor: Colors.white.withValues(alpha: .25),
              secondaryActiveTrackColor: Colors.white.withValues(alpha: .4),
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            ),
            child: ContainedSlider(
              slider: Slider(
                value: position,
                max: max,
                secondaryTrackValue: state.buffer.inMilliseconds
                    .toDouble()
                    .clamp(0.0, max),
                semanticFormatterCallback: (value) =>
                    formatClock(Duration(milliseconds: value.round())),
                onChangeStart: _session.ready && duration > Duration.zero
                    ? (_) {
                        _hideTimer?.cancel();
                        _seekTimer?.cancel();
                        _seekTarget = null;
                      }
                    : null,
                onChanged: _session.ready && duration > Duration.zero
                    ? (value) => setState(() => _seekValue = value)
                    : null,
                onChangeEnd: (value) {
                  if (_session.ready && duration > Duration.zero) {
                    _seekTarget = value;
                    _seekTimer?.cancel();
                    _seekTimer = Timer(const Duration(seconds: 2), () {
                      if (mounted) setState(_endSeek);
                    });
                    unawaited(
                      _session.seekTo(Duration(milliseconds: value.round())),
                    );
                  } else {
                    setState(_endSeek);
                  }
                  widget.onSurface();
                  _scheduleHide();
                },
              ),
            ),
          ),
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 10,
          height: 48,
          child: LayoutBuilder(
            builder: (context, constraints) =>
                _toolbar(context, position, constraints.maxWidth),
          ),
        ),
        if (widget.fullscreen &&
            (_session.preferences.showClock ||
                _session.preferences.showNetworkSpeed))
          Positioned(
            top: 12,
            right: 20,
            child: IgnorePointer(
              child: Row(
                spacing: 12,
                children: [
                  if (_session.preferences.showNetworkSpeed)
                    NetworkSpeedText(session: _session, style: _statusStyle),
                  if (_session.preferences.showClock)
                    const ClockText(style: _statusStyle),
                ],
              ),
            ),
          ),
      ],
    );
  }

  static const _statusStyle = TextStyle(
    color: Colors.white,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
    shadows: [Shadow(color: Color(0x99000000), blurRadius: 3)],
  );

  static const _iconSlot = 48.0;

  static TextStyle _textButtonStyle(bool bold) => TextStyle(
    fontSize: 14,
    fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
  );

  double _textWidth(String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width.ceilToDouble();
  }

  double _textSlot(String text, {bool bold = false}) {
    final width = _textWidth(text, _textButtonStyle(bold)) + 28;
    return width < 64 ? 64 : width;
  }

  Widget _toolbar(BuildContext context, double position, double width) {
    final colors = Theme.of(context).colorScheme;
    final state = _session.player.state;
    final playing = state.playing;
    final ready = _session.ready;
    final sleeping = _session.sleepAt != null || _session.sleepAtEpisodeEnd;
    final clock =
        '${formatClock(Duration(milliseconds: position.round()))} / ${formatClock(state.duration)}';
    final clockStyle = TextStyle(
      fontSize: 13,
      color: Colors.white.withValues(alpha: .86),
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final speed = '${_session.speed}x';
    var room = width - _iconSlot * 4 - 8 - _textWidth(clock, clockStyle);
    bool fits(double slot) {
      if (room < slot) {
        room = 0;
        return false;
      }
      room -= slot;
      return true;
    }

    final showSpeed = fits(_textSlot(speed, bold: true));
    final showQuality = fits(_textSlot(_session.qualityLabel));
    final showWide = !widget.touch && !widget.fullscreen && fits(_iconSlot);
    final showDanmaku = _session.danmakuSupported && fits(_iconSlot + 4);
    final showVolume = !widget.touch && fits(_iconSlot);
    final showFit = !_session.audio && fits(_iconSlot);
    final showMiniWindow = widget.onMiniWindow != null && fits(_iconSlot);
    final showSleep = fits(_iconSlot);
    final showBackground = MediaControls.supported && fits(_iconSlot);
    final showCast = castSupported && fits(_iconSlot);
    return Row(
      children: [
        _icon(
          Icons.skip_previous_rounded,
          tr('上一集'),
          _session.hasPrevious ? () => unawaited(_session.previous()) : null,
        ),
        _icon(
          playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
          playing ? tr('暂停') : tr('播放'),
          ready ? _session.togglePlayback : null,
          size: 48,
          iconSize: 30,
        ),
        _icon(
          Icons.skip_next_rounded,
          tr('下一集'),
          _session.hasNext ? () => unawaited(_session.next()) : null,
        ),
        const SizedBox(width: 8),
        Text(clock, maxLines: 1, style: clockStyle),
        if (showDanmaku) ...[
          const SizedBox(width: 4),
          _icon(
            _session.danmakuEnabled
                ? Icons.subtitles_rounded
                : Icons.subtitles_off_rounded,
            _session.danmakuEnabled ? tr('关闭弹幕') : tr('打开弹幕'),
            () => _change(_session.toggleDanmaku),
            color: _session.danmakuEnabled ? colors.primary : null,
          ),
        ],
        const Spacer(),
        if (showQuality)
          _popupTarget(
            _Popup.quality,
            _text(
              _session.qualityLabel,
              tr('清晰度'),
              ready && !_session.local ? () => _open(_Popup.quality) : null,
            ),
          ),
        if (showSpeed)
          _popupTarget(
            _Popup.speed,
            _text(
              speed,
              tr('倍速'),
              ready ? () => _open(_Popup.speed) : null,
              bold: true,
            ),
          ),
        if (showFit)
          _popupTarget(
            _Popup.fit,
            _icon(
              Icons.aspect_ratio_rounded,
              tr('画面比例 · {0}', [_session.videoFit.label]),
              () => _open(_Popup.fit),
              color: _session.videoFit == VideoFit.auto ? null : colors.primary,
            ),
          ),
        if (showSleep)
          _popupTarget(
            _Popup.sleep,
            _icon(
              sleeping ? Icons.bedtime_rounded : Icons.bedtime_outlined,
              sleepTimerLabel(_session),
              () => _open(_Popup.sleep),
              color: sleeping ? colors.primary : null,
            ),
          ),
        if (showBackground)
          _icon(
            _session.backgroundPlayback
                ? Icons.headphones_rounded
                : Icons.headphones_outlined,
            _session.backgroundPlayback ? tr('关闭后台播放') : tr('开启后台播放'),
            () => unawaited(
              _change(() async {
                final next = !_session.backgroundPlayback;
                await _session.setBackgroundPlayback(next);
                widget.onSay(next ? tr('已开启后台播放') : tr('已关闭后台播放'));
              }),
            ),
            color: _session.backgroundPlayback ? colors.primary : null,
          ),
        if (showVolume)
          _popupTarget(
            _Popup.volume,
            _icon(
              state.volume == 0
                  ? Icons.volume_off_rounded
                  : Icons.volume_up_rounded,
              state.volume == 0 ? tr('取消静音') : tr('静音'),
              () => _session.toggleMute(),
            ),
          ),
        if (showMiniWindow)
          _icon(
            Icons.picture_in_picture_alt_rounded,
            tr('画中画'),
            widget.onMiniWindow,
          ),
        if (showCast)
          _icon(Icons.cast_rounded, tr('投屏'), () {
            _close();
            unawaited(startCast(context, _session));
          }),
        if (showWide)
          _icon(
            Icons.width_wide_rounded,
            widget.wide ? tr('退出宽屏') : tr('宽屏'),
            widget.onWide,
            color: widget.wide ? colors.primary : null,
          ),
        _icon(
          widget.fullscreen
              ? Icons.fullscreen_exit_rounded
              : Icons.fullscreen_rounded,
          widget.fullscreen ? tr('退出全屏') : tr('全屏'),
          widget.onFullscreen,
        ),
      ],
    );
  }

  Widget _popupTarget(_Popup popup, Widget child) {
    final enabled = popup != _Popup.quality || !_session.local;
    return CompositedTransformTarget(
      link: _links[popup]!,
      child: MouseRegion(
        onEnter: enabled && _session.ready ? (_) => _open(popup) : null,
        onExit: (_) => _closeLater(),
        child: child,
      ),
    );
  }

  Widget _icon(
    IconData icon,
    String label,
    VoidCallback? onPressed, {
    double size = 44,
    double iconSize = 24,
    Color? color,
  }) => Semantics(
    label: label,
    button: true,
    excludeSemantics: true,
    child: _HoverScale(
      enabled: onPressed != null,
      child: IconButton(
        onPressed: onPressed,
        icon: ToggleIconSwitcher(child: Icon(icon, key: ValueKey(icon))),
        iconSize: iconSize,
        color: color ?? Colors.white,
        disabledColor: Colors.white.withValues(alpha: .36),
        style: IconButton.styleFrom(
          fixedSize: Size.square(size),
          overlayColor: Colors.transparent,
        ),
      ),
    ),
  );

  Widget _text(
    String text,
    String label,
    VoidCallback? onPressed, {
    bool bold = false,
  }) => Semantics(
    label: label,
    button: true,
    child: _HoverScale(
      enabled: onPressed != null,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          fixedSize: const Size.fromHeight(40),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          foregroundColor: Colors.white,
          disabledForegroundColor: Colors.white.withValues(alpha: .6),
          overlayColor: Colors.transparent,
          textStyle: _textButtonStyle(bold),
        ),
        child: Text(text),
      ),
    ),
  );

  Widget _popupBody(BuildContext context, _Popup popup) {
    final body = switch (popup) {
      _Popup.volume => _volume(context),
      _Popup.speed => _options<double>(
        values: playbackSpeeds.reversed.toList(),
        selected: _session.speed,
        label: (value) => '${value}x',
        onSelected: (value) => _change(() => _session.setSpeed(value)),
      ),
      _Popup.quality => _options<int>(
        values: [..._session.qualities, 0],
        selected: _session.quality,
        label: (value) => value == 0 ? tr('自动') : '${value}P',
        onSelected: (value) => _change(() => _session.setQuality(value)),
      ),
      _Popup.fit => _options<VideoFit>(
        values: VideoFit.values,
        selected: _session.videoFit,
        label: (value) => value.label,
        onSelected: (value) => _change(() => _session.setVideoFit(value)),
      ),
      _Popup.sleep => _options<SleepChoice>(
        values: sleepChoices,
        selected: sleepChoices.firstWhere(
          (choice) => choice.selected(_session),
        ),
        label: (value) => value.label,
        onSelected: (value) => _change(() async => value.apply(_session)),
      ),
    };
    return Material(
      color: const Color(0xE0141414),
      borderRadius: BorderRadius.circular(12),
      child: Padding(padding: const EdgeInsets.all(6), child: body),
    );
  }

  Widget _options<T>({
    required List<T> values,
    required T selected,
    required String Function(T) label,
    required void Function(T) onSelected,
  }) {
    final colors = Theme.of(context).colorScheme;
    return IntrinsicWidth(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final value in values)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              hoverColor: Colors.white.withValues(alpha: .14),
              onTap: () => onSelected(value),
              child: Container(
                height: 36,
                constraints: const BoxConstraints(minWidth: 72),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                child: Text(
                  label(value),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: value == selected
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: value == selected ? colors.primary : Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _volume(BuildContext context) {
    final volume = _session.player.state.volume.clamp(0.0, 100.0);
    return SizedBox(
      width: 44,
      height: 156,
      child: Column(
        children: [
          Text(
            '${volume.round()}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          Expanded(
            child: RotatedBox(
              quarterTurns: -1,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 4,
                  activeTrackColor: Colors.white,
                  thumbColor: Colors.white,
                  inactiveTrackColor: Colors.white.withValues(alpha: .25),
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 7,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 12,
                  ),
                ),
                child: ContainedSlider(
                  slider: Slider(
                    value: volume,
                    max: 100,
                    semanticFormatterCallback: (value) =>
                        tr('音量 {0}%', [value.round()]),
                    onChanged: _session.setVolume,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _hint() => ValueListenableBuilder(
    valueListenable: widget.hint,
    builder: (context, hint, _) {
      final boosting = _session.boosting;
      final text = boosting ? tr('倍速播放中') : hint;
      return FadePresence(
        child: text.isEmpty
            ? null
            : IgnorePointer(
                child: Align(
                  alignment: const Alignment(0, -.5),
                  child: AnimatedContainer(
                    duration: Motion.of(context, Motion.medium),
                    curve: Motion.standard,
                    padding: boosting
                        ? const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          )
                        : const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(
                        alpha: boosting ? .6 : .72,
                      ),
                      borderRadius: BorderRadius.circular(boosting ? 10 : 12),
                    ),
                    child: Text(
                      text,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: boosting ? 13 : 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
      );
    },
  );

  Widget _saveWarning(String warning) => Positioned(
    top: 12,
    left: 12,
    right: 12,
    child: Align(
      alignment: Alignment.topCenter,
      child: Material(
        color: const Color(0xE6322424),
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  warning,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
              TextButton(
                onPressed: _session.saveProgress,
                child: Text(tr('重试保存')),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class PlaybackProgressBuilder extends StatefulWidget {
  const PlaybackProgressBuilder({
    super.key,
    required this.player,
    required this.builder,
    this.active = true,
  });
  final Player player;
  final WidgetBuilder builder;
  final bool active;

  @override
  State<PlaybackProgressBuilder> createState() =>
      _PlaybackProgressBuilderState();
}

class _PlaybackProgressBuilderState extends State<PlaybackProgressBuilder> {
  final List<StreamSubscription<Duration>> _subscriptions = [];

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(PlaybackProgressBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.player, widget.player) ||
        oldWidget.active != widget.active) {
      _listen();
    }
  }

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }

  void _listen() {
    _cancel();
    if (!widget.active) return;
    final stream = widget.player.stream;
    for (final changes in [stream.position, stream.buffer]) {
      _subscriptions.add(
        changes.listen((_) {
          if (mounted) setState(() {});
        }),
      );
    }
  }

  void _cancel() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

class PlaybackLoading extends StatelessWidget {
  const PlaybackLoading({super.key, required this.session});
  final PlaybackSession session;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black.withValues(alpha: .78),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(
            session.loadingMessage,
            style: const TextStyle(color: Colors.white, fontSize: 14),
          ),
        ],
      ),
    ),
  );
}

bool _isAgeDrama(String source) => source == 'agedm' || source == 'agedm2';

class PlaybackFailure extends StatefulWidget {
  const PlaybackFailure({
    super.key,
    required this.session,
    required this.error,
    this.retryFocus,
  });
  final PlaybackSession session;
  final String error;
  final FocusNode? retryFocus;

  @override
  State<PlaybackFailure> createState() => _PlaybackFailureState();
}

class _PlaybackFailureState extends State<PlaybackFailure> {
  WebViewController? _web;

  /// 把 AGE 的播放页直接嵌在播放器区域里，不跳新页面。
  /// 这个脚本把播放页里除了 <iframe> 播放器以外的东西全藏掉，只留全屏视频。
  static const _ageCleanJs = r'''
(function(){
  try {
    var f = document.getElementById('iframeForVideo');
    if (!f) {
      var list = document.getElementsByTagName('iframe');
      for (var i = 0; i < list.length; i++) {
        var s = list[i].src || '';
        if (s.indexOf('url=') > 0) { f = list[i]; break; }
      }
    }
    if (!f) return;
    if (!f.__ageFull) {
      f.__ageFull = true;
      f.style.position = 'fixed';
      f.style.left = '0';
      f.style.top = '0';
      f.style.width = '100vw';
      f.style.height = '100vh';
      f.style.zIndex = '2147483647';
      f.style.border = '0';
      f.style.background = '#000';
      if (document.documentElement) document.documentElement.style.background = '#000';
      if (document.body) document.body.style.overflow = 'hidden';
    }
    var body = document.body;
    if (!body) return;
    for (var j = 0; j < body.children.length; j++) {
      var el = body.children[j];
      if (el === f) continue;
      try { if (el.contains && el.contains(f)) continue; } catch (e) {}
      if (el.style.display !== 'none') el.style.display = 'none';
    }
  } catch (e) {}
})();
''';
  static const _ageHookJs = r'''
(function(){
  if (window.__ageHooked) return;
  window.__ageHooked = true;
  function report(u){
    try {
      if (!u || typeof u !== 'string') return;
      if (!/\.m3u8(\?|$)/i.test(u)) return;
      if (window.AgeMedia && window.AgeMedia.postMessage) window.AgeMedia.postMessage(u);
    } catch(e) {}
  }
  try {
    var of = window.fetch;
    if (of) window.fetch = function(input, init){
      try { report(typeof input === 'string' ? input : (input && input.url)); } catch(e) {}
      return of.apply(this, arguments);
    };
  } catch(e) {}
  try {
    var xo = XMLHttpRequest.prototype.open;
    XMLHttpRequest.prototype.open = function(m, u){
      try { report(u); } catch(e) {}
      return xo.apply(this, arguments);
    };
  } catch(e) {}
  try {
    var d = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'src');
    if (d && d.set) {
      Object.defineProperty(HTMLMediaElement.prototype, 'src', {
        configurable: true,
        get: d.get,
        set: function(v){ try { report(String(v)); } catch(e) {} return d.set.call(this, v); }
      });
    }
  } catch(e) {}
  try {
    var LS = window.Hls;
    if (LS && LS.prototype && LS.prototype.loadSource) {
      var ol = LS.prototype.loadSource;
      LS.prototype.loadSource = function(u){ try { report(String(u)); } catch(e) {} return ol.apply(this, arguments); };
    }
  } catch(e) {}
})();
''';

  void _injectAgeHook(WebViewController c) {
    c.runJavaScript(_ageHookJs).catchError((_) => '');
  }

  /// 开 AGE 的播放页，hook 它取地址的动作；抓到 m3u8 就用它直接播。
  void _openAgeInlineHook() {
    final drama = widget.session.detail.drama;
    final episodes = widget.session.lineEpisodes;
    if (episodes.isEmpty) return;
    final index = widget.session.index.clamp(0, episodes.length - 1).toInt();
    final url =
        'https://www.agedm.io/play/${drama.sourceId}/${episodes[index].number}/1';
    var hit = false;
    Timer? timer;
    late final WebViewController controller;
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setUserAgent(
        'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
      )
      ..addJavaScriptChannel(
        'AgeMedia',
        onMessageReceived: (msg) {
          final u = msg.message.trim();
          if (u.isEmpty || hit) return;
          hit = true;
          timer?.cancel();
          widget.session.playFromWeb(u);
          if (mounted) setState(() => _web = null);
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: guardNavigation,
          onPageStarted: (_) => _injectAgeHook(controller),
          onPageFinished: (_) => _injectAgeHook(controller),
        ),
      )
      ..loadRequest(Uri.parse(url));
    setState(() => _web = controller);
    timer = Timer.periodic(const Duration(milliseconds: 800), (t) {
      if (!mounted || hit) {
        t.cancel();
        return;
      }
      _injectAgeHook(controller);
    });
  }

  /// AGE 的地址是网页里现解的。手机播放入口不走 PlayerSurface，所以取址
  /// 就放在这个失败页里做：先悄悄起一个网页试着取地址，取到就用原生播放，
  /// 取不到才把网页播放器铺开。一个会话只自动试一次。
  @override
  void initState() {
    super.initState();
    if (!(Platform.isAndroid || Platform.isIOS)) return;
    final session = widget.session;
    if (!_isAgeDrama(session.detail.drama.source)) return;
    if (session.ageWebAutoOpened) return;
    session.ageWebAutoOpened = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _web != null) return;
      final url = await ageProbe(session);
      if (!mounted) return;
      if (url != null && url.isNotEmpty) {
        DiaryService.add('[AGE] 取到地址，改用原生播放');
        session.playFromWeb(url);
      } else {
        DiaryService.add('[AGE] 没取到地址，开网页播放器');
        _openAgeInline();
      }
    });
  }

  /// 取到的地址按「番号 + 第几集」缓存，同一集重播、切回来都不用再解。
  static final Map<String, String> _ageStreamCache = {};

  static String _ageCacheKey(PlaybackSession session) {
    final episodes = session.lineEpisodes;
    final index = episodes.isEmpty
        ? 0
        : session.index.clamp(0, episodes.length - 1).toInt();
    final episode = episodes.isEmpty ? '0' : '${episodes[index].number}';
    return '${session.detail.drama.sourceId}/$episode';
  }

  WebViewController? _probeCtl;
  OverlayEntry? _probeEntry;
  Timer? _probeLoop;
  Timer? _probeBudget;
  bool _probeFinished = false;

  void _injectProbeHook(WebViewController c) {
    c.runJavaScript(_sharedAgeHookJs).catchError((_) => '');
    c.runJavaScript(_ageIframeProbeJs).catchError((_) => '');
  }

  void _stopProbe() {
    _probeLoop?.cancel();
    _probeLoop = null;
    _probeBudget?.cancel();
    _probeBudget = null;
    _probeEntry?.remove();
    _probeEntry = null;
    _probeCtl = null;
  }

  void _startAgeProbe() {
    final drama = widget.session.detail.drama;
    final episodes = widget.session.lineEpisodes;
    if (episodes.isEmpty) {
      _openAgeInline();
      return;
    }
    final index = widget.session.index.clamp(0, episodes.length - 1).toInt();
    final url =
        'https://www.agedm.io/play/${drama.sourceId}/${episodes[index].number}/1';
    var jumped = false;
    late final WebViewController ctl;
    void finish(String? value) {
      if (_probeFinished) return;
      _probeFinished = true;
      _stopProbe();
      if (!mounted) return;
      if (value != null && value.isNotEmpty) {
        DiaryService.add('[AGE] 取到地址，改用原生播放');
        final cache = _ageStreamCache;
        if (cache.length > 40) cache.remove(cache.keys.first);
        cache[_ageCacheKey(widget.session)] = value;
        widget.session.playFromWeb(value);
      } else {
        DiaryService.add('[AGE] 没取到地址，开网页播放器');
        _openAgeInline();
      }
    }

    Future<void> jump(String src) async {
      if (jumped || _probeFinished) return;
      final uri = Uri.tryParse(src.trim());
      if (uri == null || !uri.hasAuthority || uri.host.isEmpty) return;
      if (uri.host.endsWith('agedm.io')) return;
      jumped = true;
      DiaryService.add('[AGE] 读到播放器 iframe：${uri.host}');
      await ctl.loadRequest(
        uri,
        headers: const {'Referer': 'https://www.agedm.io/'},
      );
      // 云解析页只认 agedm 的 Referer；WebView 若把 Referer 吞了，它会直接
      // 关掉自己。6 秒还没动静就把页面取回来，整页塞进去跑。
      Timer(const Duration(seconds: 6), () async {
        if (_probeFinished) return;
        final page = await _fetchAgePage(uri.toString());
        if (page == null || _probeFinished || !mounted) return;
        DiaryService.add('[AGE] 云解析页 ${page.html.length} 字节');
        if (!page.html.contains('khd_play')) {
          DiaryService.add('[AGE] 页面里没有播放器脚本');
          return;
        }
        await ctl.loadHtmlString(page.html, baseUrl: page.baseUrl);
      });
    }

    ctl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..setUserAgent(
        'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
      )
      ..addJavaScriptChannel(
        'AgeMedia',
        onMessageReceived: (msg) => finish(msg.message.trim()),
      )
      ..addJavaScriptChannel(
        'AgeSrc',
        onMessageReceived: (msg) => jump(msg.message),
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: guardNavigation,
          onPageStarted: (_) => _injectProbeHook(ctl),
          onPageFinished: (_) => _injectProbeHook(ctl),
        ),
      )
      ..loadRequest(Uri.parse(url));
    _probeCtl = ctl;
    try {
      final overlay = Overlay.of(context, rootOverlay: true);
      final entry = OverlayEntry(
        builder: (_) => Positioned(
          left: 0,
          top: 0,
          child: IgnorePointer(
            child: Opacity(
              opacity: .01,
              child: SizedBox(
                width: 3,
                height: 3,
                child: WebViewWidget(controller: ctl),
              ),
            ),
          ),
        ),
      );
      _probeEntry = entry;
      overlay.insert(entry);
      DiaryService.add('[AGE] 探测网页已挂上');
    } catch (error) {
      DiaryService.add('[AGE] 探测网页挂不上 $error');
      _stopProbe();
      _openAgeInline();
      return;
    }
    _probeLoop = Timer.periodic(const Duration(milliseconds: 700), (t) async {
      if (_probeFinished) {
        t.cancel();
        return;
      }
      _injectProbeHook(ctl);
      try {
        final raw = await ctl.runJavaScriptReturningResult(_ageUrlProbeJs);
        final text = raw.toString().replaceAll('"', '').trim();
        if (text.startsWith('http') && _isStreamUrl(text)) finish(text);
      } catch (_) {}
    });
    _probeBudget = Timer(const Duration(seconds: 35), () => finish(null));
  }

  /// 取云解析页 HTML（带回重定向后的真实域名），Referer 用 agedm。
  Future<({String html, String baseUrl})?> _fetchAgePage(String url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final request = await client.getUrl(Uri.parse(url));
      request.headers.set(HttpHeaders.refererHeader, 'https://www.agedm.io/');
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
      );
      final response = await request.close();
      if (response.statusCode != 200) return null;
      final html = await response.transform(utf8.decoder).join();
      var base = Uri.parse(url);
      for (final redirect in response.redirects) {
        base = base.resolveUri(redirect.location);
      }
      return (html: html, baseUrl: '${base.origin}/');
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  @override
  void dispose() {
    _stopProbe();
    super.dispose();
  }

  void _openAgeInline() {
    final drama = widget.session.detail.drama;
    final episodes = widget.session.lineEpisodes;
    if (episodes.isEmpty) return;
    final index = widget.session.index.clamp(0, episodes.length - 1).toInt();
    final url =
        'https://www.agedm.io/play/${drama.sourceId}/${episodes[index].number}/1';
    late final WebViewController controller;
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setUserAgent(
        'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: guardNavigation,
          onPageStarted: (_) => _injectAgeClean(controller),
          onPageFinished: (_) => _injectAgeClean(controller),
        ),
      )
      ..loadRequest(Uri.parse(url));
    setState(() => _web = controller);
    // 站点自己的元素是陆续渲染出来的，多刷几遍，直到只留播放器。
    Timer.periodic(const Duration(milliseconds: 900), (t) {
      if (!mounted || !identical(_web, controller)) {
        t.cancel();
        return;
      }
      _injectAgeClean(controller);
    });
  }

  void _injectAgeClean(WebViewController c) {
    c.runJavaScript(_ageCleanJs).catchError((_) => '');
  }

  @override
  Widget build(BuildContext context) {
    final web = _web;
    if (web != null) {
      return Stack(
        children: [
          WebViewWidget(controller: web),
          Positioned(
            top: 8,
            left: 8,
            child: Material(
              color: Colors.black54,
              shape: const CircleBorder(),
              child: IconButton(
                tooltip: tr('关闭网页播放'),
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => setState(() => _web = null),
              ),
            ),
          ),
        ],
      );
    }
    final session = widget.session;
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: Colors.black.withValues(alpha: .9),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.play_disabled_rounded,
                size: 48,
                color: colors.primary,
              ),
              const SizedBox(height: 16),
              Text(
                tr('暂时无法播放'),
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Text(
                  widget.error,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: .78),
                    fontSize: 14,
                    height: 1.5,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  if (session.verifyRequired)
                    FilledButton(
                      focusNode: widget.retryFocus,
                      onPressed: () async {
                        if (await showSourceAccountLogin(
                              context,
                              source: session.detail.drama.source,
                            ) !=
                            null) {
                          await session.retry();
                        }
                      },
                      child: Text(tr('去验证')),
                    )
                  else if (session.loginRequired &&
                      sourceAccountAvailable(session.detail.drama.source))
                    FilledButton(
                      focusNode: widget.retryFocus,
                      onPressed: () async {
                        if (await showSourceAccountLogin(
                              context,
                              source: session.detail.drama.source,
                            ) !=
                            null) {
                          await session.retry();
                        }
                      },
                      child: Text(tr('去登录')),
                    )
                  else
                    FilledButton(
                      focusNode: widget.retryFocus,
                      onPressed: session.retry,
                      child: Text(
                        session.localFailure ? tr('重试本地播放') : tr('重试'),
                      ),
                    ),
                  if (!session.loginRequired && session.currentPosition > 0)
                    TextButton(
                      onPressed: session.retryFromStart,
                      child: Text(tr('从头播放')),
                    ),
                  if (session.localFailure)
                    TextButton(
                      onPressed: session.switchOnline,
                      child: Text(tr('改为在线播放')),
                    ),
                  if (session.canSwitchRoute)
                    TextButton(
                      onPressed: session.switchRoute,
                      child: Text(tr('换线路')),
                    ),
                  if (_isAgeDrama(session.detail.drama.source))
                    TextButton(
                      onPressed: () async {
                        if (Platform.isAndroid || Platform.isIOS) {
                          _openAgeInline();
                          return;
                        }
                        final drama = session.detail.drama;
                        final episodes = session.lineEpisodes;
                        if (episodes.isEmpty) return;
                        final index = session.index
                            .clamp(0, episodes.length - 1)
                            .toInt();
                        final url =
                            'https://www.agedm.io/play/${drama.sourceId}/${episodes[index].number}/1';
                        await launchUrl(
                          Uri.parse(url),
                          mode: LaunchMode.externalApplication,
                        );
                      },
                      child: Text(
                        Platform.isAndroid || Platform.isIOS
                            ? tr('在 App 里看')
                            : tr('在浏览器里看'),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Text(
                  session.autoHopTries > 1
                      ? tr('自动换过 {0} 个来源都没接上。过一会儿再试，或者换一集。', [
                          session.autoHopTries,
                        ])
                      : _isAgeDrama(session.detail.drama.source)
                      ? tr(
                          Platform.isAndroid || Platform.isIOS
                              ? 'AGE 的播放地址是加密的；点上面的「在 App 里看」，用内置网页播放器打开。'
                              : 'AGE 的播放地址是加密的，App 里解不了；点上面的「在浏览器里看」。',
                        )
                      : tr('这条线路和自己的备用都试过了。过一会儿再试，或者换一集。'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: .6),
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HoverScale extends StatefulWidget {
  const _HoverScale({required this.enabled, required this.child});
  final bool enabled;
  final Widget child;

  @override
  State<_HoverScale> createState() => _HoverScaleState();
}

class _HoverScaleState extends State<_HoverScale> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _hovered = true),
    onExit: (_) => setState(() => _hovered = false),
    child: AnimatedScale(
      scale: _hovered && widget.enabled ? 1.15 : 1,
      duration: const Duration(milliseconds: 120),
      child: widget.child,
    ),
  );
}

class _PopupEnter extends StatelessWidget {
  const _PopupEnter({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = Motion.of(context, Motion.short);
    if (duration == Duration.zero) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: duration,
      curve: Motion.enter,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.scale(
          scale: .9 + .1 * t,
          alignment: Alignment.bottomCenter,
          child: child,
        ),
      ),
      child: child,
    );
  }
}
