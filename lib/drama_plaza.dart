import 'dart:convert';
import 'dart:io';

import 'api_host.dart';
import 'drama_social.dart';

/// 广场里的一条评论。
class PlazaComment {
  const PlazaComment({
    required this.id,
    required this.name,
    required this.text,
    required this.at,
    required this.mine,
    this.likes = 0,
    this.liked = false,
    this.avatar = '',
  });

  final String id;
  final String name;
  final String avatar;
  final String text;
  final int at;
  final bool mine;
  final int likes;
  final bool liked;

  factory PlazaComment.fromJson(Map<String, dynamic> json) => PlazaComment(
    id: (json['id'] ?? '').toString(),
    name: (json['name'] ?? '').toString(),
    text: (json['text'] ?? '').toString(),
    at: (json['at'] as num?)?.toInt() ?? 0,
    mine: json['mine'] == true,
    likes: (json['likes'] as num?)?.toInt() ?? 0,
    liked: json['liked'] == true,
    avatar: (json['avatar'] ?? '').toString(),
  );
}

/// 广场里的一条分享。
class PlazaPost {
  const PlazaPost({
    required this.id,
    required this.dramaId,
    required this.title,
    required this.cover,
    required this.source,
    required this.note,
    required this.name,
    required this.at,
    required this.likes,
    required this.liked,
    required this.mine,
    this.shares = 1,
    this.comments = 0,
    this.avatar = '',
  });

  final String id;
  final String dramaId;
  final String title;
  final String cover;
  final String source;
  final String note;
  final String name;
  final int at;
  final int likes;
  final bool liked;
  final bool mine;
  final int shares;
  final int comments;
  final String avatar;

  PlazaPost copyWith({
    int? likes,
    bool? liked,
    int? comments,
  }) => PlazaPost(
    id: id,
    dramaId: dramaId,
    title: title,
    cover: cover,
    source: source,
    note: note,
    name: name,
    at: at,
    likes: likes ?? this.likes,
    liked: liked ?? this.liked,
    mine: mine,
    shares: shares,
    comments: comments ?? this.comments,
    avatar: avatar,
  );

  factory PlazaPost.fromJson(Map<String, dynamic> json) => PlazaPost(
    id: (json['id'] ?? '').toString(),
    dramaId: (json['dramaId'] ?? '').toString(),
    title: (json['title'] ?? '').toString(),
    cover: (json['cover'] ?? '').toString(),
    source: (json['source'] ?? '').toString(),
    note: (json['note'] ?? '').toString(),
    name: (json['name'] ?? '').toString(),
    at: (json['at'] as num?)?.toInt() ?? 0,
    likes: (json['likes'] as num?)?.toInt() ?? 0,
    liked: json['liked'] == true,
    mine: json['mine'] == true,
    shares: (json['shares'] as num?)?.toInt() ?? 1,
    comments: (json['comments'] as num?)?.toInt() ?? 0,
    avatar: (json['avatar'] ?? '').toString(),
  );
}

/// 广场：大家互相分享短剧、动漫。
/// 服务端接口 /ds/feed（列表）、/ds/feed 发帖、/ds/feed/:id/like。
class DramaPlaza {
  const DramaPlaza._();

  static String get baseUrl => DramaSocial.baseUrl;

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
    final device = await DramaSocial.deviceId();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final request = await client.openUrl(method, Uri.parse('$host/ds$path'));
      request.headers.set('x-device-id', device);
      request.headers.set('accept', 'application/json');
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

  /// [source] 非空时只看这个站源的分享（健康模式传 hongguo）。
  /// null 表示没连上（页面显示重试），空列表表示还没人分享。
  static Future<List<PlazaPost>?> list({String? source}) async {
    final filter = (source ?? '').trim();
    final query = filter.isEmpty
        ? '/feed?limit=40'
        : '/feed?limit=40&source=${Uri.encodeQueryComponent(filter)}';
    final data = await _call(query);
    final items = data?['items'];
    if (items is! List) return null;
    return items
        .whereType<Map>()
        .map((e) => PlazaPost.fromJson(e.cast<String, dynamic>()))
        .toList(growable: false);
  }

  /// 返回 null 表示成功，否则是给人看的错误原因。
  static Future<String?> share({
    required String dramaId,
    required String title,
    required String cover,
    required String source,
    required String note,
    required String name,
  }) async {
    final data = await _call(
      '/feed',
      method: 'POST',
      body: <String, dynamic>{
        'dramaId': dramaId,
        'title': title,
        'cover': cover,
        'source': source,
        'note': note,
        'name': name,
      },
    );
    if (data == null) return '没连上服务器，过会儿再试';
    if (data['ok'] == true) return null;
    final error = data['error'];
    if (error is String && error.isNotEmpty) return error;
    return '没发出去，再试一次';
  }

  static Future<({int likes, bool liked})?> toggleLike(String id) async {
    final data = await _call(
      '/feed/${Uri.encodeComponent(id)}/like',
      method: 'POST',
      body: <String, dynamic>{},
    );
    if (data == null) return null;
    return (
      likes: (data['likes'] as num?)?.toInt() ?? 0,
      liked: data['liked'] == true,
    );
  }

  static Future<String?> remove(String id) async {
    final data = await _call(
      '/feed/${Uri.encodeComponent(id)}/delete',
      method: 'POST',
      body: <String, dynamic>{},
    );
    if (data == null) return '没连上服务器，过会儿再试';
    if (data['ok'] == true) return null;
    final error = data['error'];
    if (error is String && error.isNotEmpty) return error;
    return '没删掉，再试一次';
  }

  // ---------------- 评论 ----------------

  /// 列出某条剧的评论；null 表示没连上。
  static Future<List<PlazaComment>?> comments(String dramaId) async {
    final data = await _call(
      '/feed/comments?dramaId=${Uri.encodeQueryComponent(dramaId)}',
    );
    final items = data?['items'];
    if (items is! List) return null;
    return items
        .whereType<Map>()
        .map((e) => PlazaComment.fromJson(e.cast<String, dynamic>()))
        .toList(growable: false);
  }

  /// 发一条评论；返回 (错误原因, 新评论)，错误为空表示成功。
  static Future<({String? error, PlazaComment? comment})> postComment({
    required String dramaId,
    required String text,
    required String name,
  }) async {
    final data = await _call(
      '/feed/comments',
      method: 'POST',
      body: <String, dynamic>{
        'dramaId': dramaId,
        'text': text,
        'name': name,
      },
    );
    if (data == null) return (error: '没连上服务器，过会儿再试', comment: null);
    if (data['ok'] == true) {
      final item = data['item'];
      if (item is Map) {
        return (
          error: null,
          comment: PlazaComment.fromJson(item.cast<String, dynamic>()),
        );
      }
      return (error: null, comment: null);
    }
    final error = data['error'];
    return (
      error: error is String && error.isNotEmpty ? error : '没发出去，再试一次',
      comment: null,
    );
  }

  static Future<String?> deleteComment(String dramaId, String id) async {
    final data = await _call(
      '/feed/comment-delete',
      method: 'POST',
      body: <String, dynamic>{'dramaId': dramaId, 'id': id},
    );
    if (data == null) return '没连上服务器，过会儿再试';
    if (data['ok'] == true) return null;
    final error = data['error'];
    return error is String && error.isNotEmpty ? error : '没删掉';
  }

  /// 给评论点赞/取消；返回最新状态。
  static Future<({int likes, bool liked})?> toggleCommentLike(String id) async {
    final data = await _call(
      '/feed/comment-like',
      method: 'POST',
      body: <String, dynamic>{'id': id},
    );
    if (data == null) return null;
    return (
      likes: (data['likes'] as num?)?.toInt() ?? 0,
      liked: data['liked'] == true,
    );
  }

  // ---------------- 隐藏 / 不喜欢 / 举报 ----------------

  static Future<String?> setHidden(String dramaId, bool value) async {
    final data = await _call(
      '/feed/hide',
      method: 'POST',
      body: <String, dynamic>{'dramaId': dramaId, 'value': value},
    );
    if (data == null) return '没连上服务器，过会儿再试';
    if (data['ok'] == true) return null;
    return '没设置上，再试一次';
  }

  static Future<String?> setDisliked(String dramaId, bool value) async {
    final data = await _call(
      '/feed/dislike',
      method: 'POST',
      body: <String, dynamic>{'dramaId': dramaId, 'value': value},
    );
    if (data == null) return '没连上服务器，过会儿再试';
    if (data['ok'] == true) return null;
    return '没设置上，再试一次';
  }

  static Future<String?> report(String dramaId, String reason) async {
    final data = await _call(
      '/feed/report',
      method: 'POST',
      body: <String, dynamic>{'dramaId': dramaId, 'reason': reason},
    );
    if (data == null) return '没连上服务器，过会儿再试';
    if (data['ok'] == true) return null;
    final error = data['error'];
    return error is String && error.isNotEmpty ? error : '没举报上';
  }
}
