import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../diary_service.dart';
import '../../playback_session.dart';
import '../../webview_guard.dart';
import '../app_navigator.dart';

/// AGE 取址服务：可以在播放一开始就并行跑，不用等所有源都失败。
/// 结果按「番号 + 集数」缓存，同一集只解一次。
final Map<String, String> ageStreamCache = {};
final Map<String, Future<String?>> _inflight = {};
final Map<String, Completer<String?>> _completers = {};

String ageCacheKey(PlaybackSession session) {
  final episodes = session.lineEpisodes;
  final index = episodes.isEmpty
      ? 0
      : session.index.clamp(0, episodes.length - 1).toInt();
  final episode = episodes.isEmpty ? '0' : '${episodes[index].number}';
  return '${session.detail.drama.sourceId}/$episode';
}

bool isAgeStreamUrl(String url) {
  final text = url.trim();
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return false;
  if (uri.host.endsWith('wuzhoupai.com')) return false;
  return RegExp(r'\.m3u8(\?|$)').hasMatch(text);
}

const _hookJs = r'''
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

const _iframeProbeJs = r'''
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

const _urlProbeJs = r'''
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

/// 取一集的地址：命中缓存直接返回；正在跑就复用同一个 Future。
Future<String?> ageProbe(PlaybackSession session) {
  final key = ageCacheKey(session);
  final cached = ageStreamCache[key];
  if (cached != null) return Future<String?>.value(cached);
  final running = _inflight[key];
  if (running != null) return running;
  final future = _run(session, key);
  _inflight[key] = future;
  return future.whenComplete(() => _inflight.remove(key));
}

Future<String?> _run(PlaybackSession session, String key) async {
  final overlay = appNavigatorKey.currentState?.overlay;
  if (overlay == null) {
    DiaryService.add('[AGE] 取址跳过：还没有 Overlay');
    return null;
  }
  final drama = session.detail.drama;
  final episodes = session.lineEpisodes;
  if (episodes.isEmpty) return null;
  final index = session.index.clamp(0, episodes.length - 1).toInt();
  final url =
      'https://www.agedm.io/play/${drama.sourceId}/${episodes[index].number}/1';
  final done = Completer<String?>();
  var jumped = false;
  late final WebViewController ctl;
  OverlayEntry? entry;

  void finish(String? value) {
    if (done.isCompleted) return;
    if (value != null && value.isNotEmpty) {
      if (!isAgeStreamUrl(value)) return; // 不是真播放地址，继续等
      DiaryService.add('[AGE] 取到地址：${Uri.tryParse(value)?.host ?? '?'}');
    } else {
      DiaryService.add('[AGE] 没取到地址');
    }
    done.complete(value);
  }

  Future<void> jump(String src) async {
    if (jumped || done.isCompleted) return;
    final uri = Uri.tryParse(src.trim());
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty) return;
    if (uri.host.endsWith('agedm.io')) return;
    jumped = true;
    DiaryService.add('[AGE] 读到播放器 iframe：${uri.host}');
    await ctl.loadRequest(
      uri,
      headers: const {'Referer': 'https://www.agedm.io/'},
    );
    Timer(const Duration(seconds: 6), () async {
      if (done.isCompleted) return;
      final page = await _fetchPage(uri.toString());
      if (page == null || done.isCompleted) return;
      DiaryService.add('[AGE] 云解析页 ${page.html.length} 字节');
      if (!page.html.contains('khd_play')) return;
      await ctl.loadHtmlString(page.html, baseUrl: page.baseUrl);
    });
  }

  void inject() {
    ctl.runJavaScript(_hookJs).catchError((_) => '');
    ctl.runJavaScript(_iframeProbeJs).catchError((_) => '');
  }

  ctl = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setBackgroundColor(const Color(0x00000000))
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
        onPageStarted: (_) => inject(),
        onPageFinished: (_) => inject(),
      ),
    )
    ..loadRequest(Uri.parse(url));

  try {
    entry = OverlayEntry(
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
    overlay.insert(entry);
    DiaryService.add('[AGE] 探测网页已挂上');
  } catch (error) {
    DiaryService.add('[AGE] 探测网页挂不上 $error');
    return null;
  }

  final loop = Timer.periodic(const Duration(milliseconds: 700), (t) async {
    if (done.isCompleted) {
      t.cancel();
      return;
    }
    inject();
    try {
      final raw = await ctl.runJavaScriptReturningResult(_urlProbeJs);
      final text = raw.toString().replaceAll('"', '').trim();
      if (text.isNotEmpty) finish(text);
    } catch (_) {}
  });
  final budget = Timer(const Duration(seconds: 35), () => finish(null));

  _completers[key] = done;
  final value = await done.future;
  loop.cancel();
  budget.cancel();
  entry?.remove();
  if (value != null && value.isNotEmpty) ageStreamCache[key] = value;
  return value;
}

/// 试源已经成功，把还在跑的取址收掉。
void ageProbeAbort(PlaybackSession session) {
  final key = ageCacheKey(session);
  final done = _completers[key];
  if (done != null && !done.isCompleted) {
    DiaryService.add('[AGE] 用不上取址，收工');
    done.complete(null);
  }
}

Future<({String html, String baseUrl})?> _fetchPage(String url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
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
