import 'dart:convert';
import 'dart:io';

/// 远端配置：App 每次启动拉一次小 JSON，改它不用重新发版。
///
/// 拉不到就用内置默认，任何异常都静默吞掉，不影响正常看剧。
/// 目前支持的字段：
///   defaultSource  没选过源时默认进哪个源（例如 "hongguo"）
///   hiddenSources  要隐藏的源 id 列表
///   notice         开屏提示文本（留空就不提示）
class RemoteConfig {
  static const String endpoint =
      'https://sites.zhelishijibabangdeshequ.app/v1/app-config';
  static const Duration _timeout = Duration(seconds: 5);

  static Map<String, dynamic> _values = const <String, dynamic>{};

  /// 有没有成功拿到过配置（调试用）
  static bool loaded = false;

  static String? get defaultSource {
    final value = _values['defaultSource'];
    return value is String && value.isNotEmpty ? value : null;
  }

  static Set<String> get hiddenSources {
    final value = _values['hiddenSources'];
    if (value is! List) return const <String>{};
    return {
      for (final item in value)
        if (item is String && item.isNotEmpty) item,
    };
  }

  static String? get notice {
    final value = _values['notice'];
    return value is String && value.trim().isNotEmpty ? value.trim() : null;
  }

  /// 拉一次配置。失败时保持原样。
  static Future<void> load() async {
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = _timeout;
      final request = await client.getUrl(Uri.parse(endpoint)).timeout(_timeout);
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      final response = await request.close().timeout(_timeout);
      if (response.statusCode != 200) return;
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 8));
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        _values = decoded;
        loaded = true;
      }
    } catch (_) {
      // 拿不到就用内置默认
    } finally {
      client?.close(force: true);
    }
  }
}
