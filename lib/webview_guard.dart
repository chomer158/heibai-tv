import 'package:webview_flutter/webview_flutter.dart';

/// WebView 主框架只允许 http/https，挡掉 file://、content://、javascript:、
/// intent:// 这类跳转；防止第三方页面把内置浏览器带到本地文件或拉起别的 App。
NavigationDecision guardNavigation(NavigationRequest request) {
  final uri = Uri.tryParse(request.url);
  if (uri == null) return NavigationDecision.prevent;
  if (uri.scheme == 'http' || uri.scheme == 'https') {
    return NavigationDecision.navigate;
  }
  if (request.url == 'about:blank') return NavigationDecision.navigate;
  return NavigationDecision.prevent;
}
