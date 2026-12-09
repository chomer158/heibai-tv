import 'dart:convert';
import 'dart:io';

/// 拉取后台 /ds/config：启动弹窗、开屏广告、公告实时轮询共用。
class AnnounceConfig {
  AnnounceConfig._();

  static const host = 'https://f.huajijiang.app/ds/config';

  static Future<Map<String, dynamic>?> fetch() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(Uri.parse(host));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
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
      return Map<String, dynamic>.from(data);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
