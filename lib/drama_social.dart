import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_host.dart';

/// 短剧点赞 / 评论区（服务端在 35.74.25.186 的 8794，公网经 API 域名 /ds 反代）。
/// 身份用本机随机生成的设备号，换机不共享；登录体系接上以后改成账号。
class DramaSocial {
  const DramaSocial._();

  /// 当前可用的接口根地址（带 /ds），域名由 [ApiHost] 探活挑选。
  static String get baseUrl => '${ApiHost.cached}/ds';
  static const String _deviceKey = 'drama_social_device';
  // 写接口签名密钥：构建时用 --dart-define=SOCIAL_SIGN_SECRET=... 注入。
  // 为空就不带签名头，服务端 requireSign 关着时行为不变。
  static const String _signSecret = String.fromEnvironment('SOCIAL_SIGN_SECRET');
  static String? _cachedDevice;

  static Future<String> deviceId() async {
    if (_cachedDevice != null) return _cachedDevice!;
    final prefs = await SharedPreferences.getInstance();
    var value = prefs.getString(_deviceKey);
    if (value == null || value.isEmpty) {
      final rand = Random.secure();
      final bytes = List<int>.generate(12, (_) => rand.nextInt(256));
      value = base64Url.encode(bytes).replaceAll('=', '');
      await prefs.setString(_deviceKey, value);
    }
    _cachedDevice = value;
    return value;
  }

  static Future<Map<String, dynamic>?> _call(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    var host = await ApiHost.resolve();
    for (var attempt = 0; attempt < 2; attempt++) {
      final result = await _callOnce(host, path, method: method, body: body);
      if (result != null) return result;
      if (attempt == 0) host = await ApiHost.next(host);
    }
    return null;
  }

  static Future<Map<String, dynamic>?> _callOnce(
    String host,
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) async {
    final device = await deviceId();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final request = await client.openUrl(method, Uri.parse('$host/ds$path'));
      request.headers.set('x-device-id', device);
      request.headers.set('accept', 'application/json');
      if (_signSecret.isNotEmpty) {
        final stamp = DateTime.now().millisecondsSinceEpoch.toString();
        final signature = Hmac(sha256, utf8.encode(_signSecret))
            .convert(utf8.encode('$method\n$path\n$stamp\n$device'))
            .toString();
        request.headers.set('x-sign-ts', stamp);
        request.headers.set('x-sign', signature);
      }
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(jsonEncode(body)));
      }
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      if (text.isEmpty) return null;
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return decoded.cast<String, dynamic>();
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<Map<String, dynamic>?> config() => _call('/config');

  /// 把本地头像同步到服务器（广场里别人也能看到）。失败不抛，别影响本地设置。
  static Future<bool> uploadAvatar(List<int> bytes, {String ext = 'png'}) async {
    if (bytes.isEmpty) return false;
    final e = ext.toLowerCase();
    final type = e == 'webp' ? 'webp' : (e == 'jpg' || e == 'jpeg') ? 'jpeg' : 'png';
    final data = 'data:image/$type;base64,${base64Encode(bytes)}';
    try {
      final result = await _call('/avatar', method: 'POST', body: {'image': data});
      return result != null && result['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  /// 社区弹幕：按 剧+集 拉一个时间窗（start ~ start+duration）。
  static Future<Map<String, dynamic>?> danmakuPage({
    required String dramaId,
    required String episode,
    required int startMs,
    required int durationMs,
  }) => _call(
    '/feed/danmaku?dramaId=${Uri.encodeQueryComponent(dramaId)}'
    '&episode=${Uri.encodeQueryComponent(episode)}'
    '&start=$startMs&duration=$durationMs',
  );

  /// 发一条社区弹幕。
  static Future<Map<String, dynamic>?> postDanmaku({
    required String dramaId,
    required String episode,
    required String text,
    required int timeMs,
  }) => _call(
    '/feed/danmaku',
    method: 'POST',
    body: {'dramaId': dramaId, 'episode': episode, 'text': text, 'timeMs': timeMs},
  );

  static Future<({int count, bool liked})?> likeState(String dramaId) async {
    final data = await _call('/${Uri.encodeComponent(dramaId)}/like');
    if (data == null) return null;
    final count = (data['count'] as num?)?.toInt() ?? 0;
    return (count: count, liked: data['liked'] == true);
  }

  static Future<({int count, bool liked})?> toggleLike(String dramaId) async {
    final data = await _call(
      '/${Uri.encodeComponent(dramaId)}/like',
      method: 'POST',
      body: <String, dynamic>{},
    );
    if (data == null) return null;
    final count = (data['count'] as num?)?.toInt() ?? 0;
    return (count: count, liked: data['liked'] == true);
  }

  /// 评分：读平均分、人数、我给的星（2026-12-13 起服务端统计）。
  static Future<({double avg, int count, int mine})?> ratingState(
    String source,
    String id,
  ) async {
    final data = await _call(
      '/rating?source=${Uri.encodeComponent(source)}&id=${Uri.encodeComponent(id)}',
    );
    if (data == null) return null;
    return (
      avg: (data['avg'] as num?)?.toDouble() ?? 0,
      count: (data['count'] as num?)?.toInt() ?? 0,
      mine: (data['mine'] as num?)?.toInt() ?? 0,
    );
  }

  /// 提交评分；score 传 0 表示取消。
  static Future<({double avg, int count, int mine})?> rate(
    String source,
    String id,
    int score,
  ) async {
    final data = await _call(
      '/rating',
      method: 'POST',
      body: <String, dynamic>{'source': source, 'id': id, 'score': score},
    );
    if (data == null) return null;
    return (
      avg: (data['avg'] as num?)?.toDouble() ?? 0,
      count: (data['count'] as num?)?.toInt() ?? 0,
      mine: (data['mine'] as num?)?.toInt() ?? 0,
    );
  }

  static Future<List<Map<String, dynamic>>> comments(String dramaId) async {
    final data = await _call('/${Uri.encodeComponent(dramaId)}/comments');
    final items = data?['items'];
    if (items is List) {
      return items
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList(growable: false);
    }
    return const [];
  }

  /// 返回 null 表示成功，否则是给人看的错误原因。
  static Future<String?> post(
    String dramaId, {
    required String name,
    required String title,
    required String text,
  }) async {
    final data = await _call(
      '/${Uri.encodeComponent(dramaId)}/comments',
      method: 'POST',
      body: {'name': name, 'title': title, 'text': text},
    );
    if (data == null) return '没连上服务器，过会儿再试';
    if (data['ok'] == true) return null;
    final error = data['error'];
    if (error is String && error.isNotEmpty) return error;
    return '没发出去，再试一次';
  }

  /// 启动/行为上报，后台的「启动、设备、版本」统计靠它。
  /// 只在用户开着「匿名使用统计」时调用。
  static Future<void> reportLaunch({
    String? version,
    String kind = 'launch',
  }) async {
    await _call(
      '/event',
      method: 'POST',
      body: <String, dynamic>{
        if (version != null && version.isNotEmpty) 'version': version,
        'kind': kind,
      },
    );
  }

  /// 意见反馈：自己的对话（一台设备一条）。
  static Future<({List<Map<String, dynamic>> items, int unread})?>
  feedbackMine() async {
    final data = await _call('/feedback/mine');
    if (data == null) return null;
    final items = data['items'];
    return (
      items: items is List
          ? items
                .whereType<Map>()
                .map((e) => e.cast<String, dynamic>())
                .toList(growable: false)
          : <Map<String, dynamic>>[],
      unread: (data['unread'] as num?)?.toInt() ?? 0,
    );
  }

  static Future<String?> feedbackSend({
    required String text,
    String image = '',
  }) async {
    final data = await _call(
      '/feedback',
      method: 'POST',
      body: <String, dynamic>{
        'text': text,
        if (image.isNotEmpty) 'image': image,
      },
    );
    if (data == null) return '没连上服务器，过会儿再试';
    if (data['ok'] == true) return null;
    final error = data['error'];
    if (error is String && error.isNotEmpty) return error;
    return '没发出去，再试一次';
  }

  static Future<({String? url, String? error})> feedbackUploadImage(
    List<int> bytes,
    String ext,
  ) async {
    final data = await _call(
      '/feedback/image',
      method: 'POST',
      body: <String, dynamic>{
        'data': 'data:image/$ext;base64,${base64Encode(bytes)}',
      },
    );
    if (data == null) return (url: null, error: '没连上服务器，过会儿再试');
    final error = data['error'];
    if (error is String && error.isNotEmpty) return (url: null, error: error);
    final url = data['url'];
    if (url is String && url.isNotEmpty) return (url: url, error: null);
    return (url: null, error: '图片没传上去，再试一次');
  }
}