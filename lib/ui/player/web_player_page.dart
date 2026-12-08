import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../webview_guard.dart';

/// 用内置网页播放器打开 AGE 的播放页。
/// AGE 的播放地址是站点加密的，只能在网页播放器里解；这里用 WebView 跑它自己的播放器。
class WebPlayerPage extends StatefulWidget {
  const WebPlayerPage({super.key, required this.url, required this.title});

  final String url;
  final String title;

  @override
  State<WebPlayerPage> createState() => _WebPlayerPageState();
}

class _WebPlayerPageState extends State<WebPlayerPage> {
  late final WebViewController _controller;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setUserAgent(
        'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: guardNavigation,
          onPageFinished: (_) {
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
