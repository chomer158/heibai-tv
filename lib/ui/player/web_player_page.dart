import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../webview_guard.dart';

/// 用内置网页播放器打开 AGE 的播放页，并把网页里解出来的 m3u8 抓回来。
///
/// AGE 的播放地址是站点加密的，只能在网页播放器里解；这里用 WebView 跑它自己的
/// 播放器，同时 hook 页面里的 fetch / XHR / media.src / hls.js，抓到的第一个
/// m3u8 通过 [onFound] 交回去。抓到就自动关页，交给 App 自己的播放器播。
class WebPlayerPage extends StatefulWidget {
  const WebPlayerPage({
    super.key,
    required this.url,
    required this.title,
    this.onFound,
  });

  final String url;
  final String title;

  /// 抓到 m3u8 时回调；为空则只当网页播放器用。
  final ValueChanged<String>? onFound;

  @override
  State<WebPlayerPage> createState() => _WebPlayerPageState();
}

class _WebPlayerPageState extends State<WebPlayerPage> {
  late final WebViewController _controller;
  bool _loading = true;
  bool _failed = false;
  bool _found = false;
  Timer? _injectTimer;
  int _injectLeft = 12;

  static const _hookJs = r'''
(function(){
  if (window.__ageHooked) return;
  window.__ageHooked = true;
  function report(u){
    try {
      if (!u || typeof u !== 'string') return;
      if (u.indexOf('.m3u8') < 0) return;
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

  void _inject() {
    _controller.runJavaScript(_hookJs).catchError((_) => '');
  }

  void _startInjectLoop() {
    _injectTimer?.cancel();
    _injectLeft = 12;
    _inject();
    _injectTimer = Timer.periodic(const Duration(milliseconds: 700), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      _inject();
      _injectLeft--;
      if (_injectLeft <= 0) t.cancel();
    });
  }

  @override
  void initState() {
    super.initState();
    final controller = WebViewController()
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
          if (u.isEmpty || _found) return;
          _found = true;
          widget.onFound?.call(u);
          if (mounted) Navigator.of(context).maybePop();
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: guardNavigation,
          onPageStarted: (_) => _startInjectLoop(),
          onPageFinished: (_) {
            _startInjectLoop();
            if (mounted) {
              setState(() {
                _loading = false;
                _failed = false;
              });
            }
          },
          onWebResourceError: (error) {
            // 子资源（图片、播放器脚本）加载失败不算整页失败，别误报。
            if (mounted && error.isForMainFrame == true) {
              setState(() => _failed = true);
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
    _controller = controller;
  }

  @override
  void dispose() {
    _injectTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: () => _controller.reload(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_loading)
            const Center(
              child: CircularProgressIndicator(color: Colors.white),
            ),
          if (_failed)
            const Positioned(
              left: 24,
              right: 24,
              bottom: 32,
              child: Text(
                '网页加载失败，点右上角刷新，或者返回用浏览器打开。',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ),
        ],
      ),
    );
  }
}
