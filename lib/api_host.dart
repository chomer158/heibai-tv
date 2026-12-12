import 'dart:async';
import 'dart:io';

/// 后台接口的域名池。
///
/// 国内线路会按 SNI 关键词偶发拦掉某个域名（2026-12-11 拦过 av.，
/// 2026-12-12 拦过 f.），所以不能把域名写死在一个地方：
/// 启动时依次探活，选中第一个能连上的；运行中某个域名失效就顺延到下一个。
class ApiHost {
  ApiHost._();

  /// 顺序即优先级：api. 是 2026-12-12 新加的入口，f. 是旧入口，
  /// 最后一个是另一个注册域，防止 huajijiang.app 整个被按域名拦。
  static const List<String> candidates = <String>[
    'https://api.huajijiang.app',
    'https://f.huajijiang.app',
    'https://f.zhelishijibabangdeshequ.app',
  ];

  static const Duration _connectTimeout = Duration(seconds: 3);
  static const Duration _totalTimeout = Duration(seconds: 5);

  static String? _host;
  static Future<String>? _pending;

  /// 最近一次选中的域名；还没探完就先用第一个，让请求先发出去。
  static String get cached => _host ?? candidates.first;

  /// 拿到可用域名（同一次启动只探一轮）。
  static Future<String> resolve() => _pending ??= _probe();

  /// 当前域名失败时顺延到下一个，返回新的域名。
  static Future<String> next(String failed) async {
    final index = candidates.indexOf(failed);
    final picked = index < 0
        ? await resolve()
        : candidates[(index + 1) % candidates.length];
    _host = picked;
    _pending = Future<String>.value(picked);
    return picked;
  }

  static Future<String> _probe() async {
    for (final candidate in candidates) {
      final client = HttpClient()..connectionTimeout = _connectTimeout;
      try {
        final request = await client
            .getUrl(Uri.parse('$candidate/ds/config'))
            .timeout(_totalTimeout);
        request.headers.set(HttpHeaders.acceptHeader, 'application/json');
        request.headers.set(
          HttpHeaders.userAgentHeader,
          'DuanjuApp/1.0 (Android)',
        );
        final response = await request.close().timeout(_totalTimeout);
        await response.drain<void>().timeout(_totalTimeout);
        if (response.statusCode > 0) {
          _host = candidate;
          return candidate;
        }
      } catch (_) {
        // 这个域名不通，试下一个。
      } finally {
        client.close(force: true);
      }
    }
    _host = candidates.first;
    return candidates.first;
  }
}
