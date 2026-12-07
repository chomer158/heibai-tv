import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// 萌娘百科资料补充：按条目名查到首段简介和分类。
///
/// 2026-12-08 实测的接口：`list=search` 被官方禁掉（action-notallowed），
/// 只能用 `opensearch` 先拿正名，再用 `prop=extracts` 取首段；
/// 分类走 `prop=categories`，这些都能用。
class MoegirlInfo {
  const MoegirlInfo({
    required this.title,
    required this.summary,
    required this.url,
    required this.categories,
  });

  final String title;
  final String summary;
  final String url;
  final List<String> categories;

  Map<String, dynamic> toJson() => {
    'title': title,
    'summary': summary,
    'url': url,
    'categories': categories,
  };

  factory MoegirlInfo.fromJson(Map<String, dynamic> json) => MoegirlInfo(
    title: json['title'] as String? ?? '',
    summary: json['summary'] as String? ?? '',
    url: json['url'] as String? ?? '',
    categories: [
      for (final item in (json['categories'] as List? ?? const []))
        if (item is String) item,
    ],
  );
}

class MoegirlLookup {
  MoegirlLookup._();

  static const _cacheKey = 'moegirl.cache.v1';
  static const _host = 'https://zh.moegirl.org.cn';
  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/122.0 Safari/537.36';
  static const _maxAge = Duration(days: 7);
  static final _memory = <String, MoegirlInfo>{};

  /// 查不到就返回 null（调用方直接不显示这张卡）。
  static Future<MoegirlInfo?> find(String query, {bool force = false}) async {
    final key = query.trim().toLowerCase();
    if (key.isEmpty) return null;
    if (!force) {
      final hit = _memory[key];
      if (hit != null) return hit;
      final cached = await _readCache(key);
      if (cached != null) {
        _memory[key] = cached;
        return cached;
      }
    }
    final info = await _fetch(query.trim());
    if (info != null) {
      _memory[key] = info;
      await _writeCache(key, info);
    }
    return info;
  }

  static Future<MoegirlInfo?> _fetch(String query) async {
    try {
      final titles = await _opensearch(query);
      for (final title in titles) {
        final info = await _extract(title);
        if (info != null) return info;
      }
    } catch (_) {}
    return null;
  }

  static Future<List<String>> _opensearch(String query) async {
    final uri = Uri.parse(
      '$_host/api.php?action=opensearch&format=json&limit=5&namespace=0'
      '&search=${Uri.encodeQueryComponent(query)}',
    );
    final data = await _getJson(uri);
    if (data is List && data.length >= 2 && data[1] is List) {
      return [for (final item in data[1]) if (item is String) item];
    }
    return const [];
  }

  static Future<MoegirlInfo?> _extract(String title) async {
    final uri = Uri.parse(
      '$_host/api.php?action=query&format=json&prop=extracts&exintro=1'
      '&explaintext=1&redirects=1&titles=${Uri.encodeQueryComponent(title)}',
    );
    final data = await _getJson(uri);
    final page = _firstPage(data);
    if (page == null) return null;
    final summary = _clean(page['extract'] as String? ?? '');
    if (summary.isEmpty) return null;
    final categories = await _categories(title);
    return MoegirlInfo(
      title: page['title'] as String? ?? title,
      summary: summary,
      url: '$_host/${Uri.encodeComponent(page['title'] as String? ?? title)}',
      categories: categories,
    );
  }

  static Future<List<String>> _categories(String title) async {
    try {
      final uri = Uri.parse(
        '$_host/api.php?action=query&format=json&prop=categories&cllimit=40'
        '&redirects=1&titles=${Uri.encodeQueryComponent(title)}',
      );
      final data = await _getJson(uri);
      final page = _firstPage(data);
      final raw = page?['categories'];
      if (raw is! List) return const [];
      final picked = <String>[];
      for (final item in raw) {
        if (item is! Map) continue;
        var name = (item['title'] as String? ?? '').trim();
        if (name.startsWith('Category:')) {
          name = name.substring('Category:'.length);
        }
        if (name.isEmpty) continue;
        if (_noise.hasMatch(name)) continue;
        if (!_interesting.hasMatch(name)) continue;
        name = _simplify(name);
        if (!picked.contains(name)) picked.add(name);
        if (picked.length >= 8) break;
      }
      return picked;
    } catch (_) {
      return const [];
    }
  }

  static final _noise = RegExp(
    r'CS1|页面|含有|使用|模板|文件|维基|维护|需要|缺少',
  );
  static final _interesting = RegExp(
    r'動畫|动画|漫畫|漫画|遊戲|游戏|作品|角色|聲優|声优|題材|题材|'
    r'小說|小说|系列|製作|制作|公司|出版社|雜誌|杂志|劇場|剧场|'
    r'電視|电视|電影|电影|輕小說|轻小说',
  );

  static String _clean(String text) {
    var value = text.replaceAll(RegExp(r'\[\d+\]'), '');
    value = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    return value;
  }

  /// 萌娘的分类常是繁体，换几个常见的，看着别太突兀。
  static String _simplify(String text) {
    const map = {
      '動畫': '动画',
      '漫畫': '漫画',
      '遊戲': '游戏',
      '題材': '题材',
      '輕小說': '轻小说',
      '聲優': '声优',
      '劇場': '剧场',
      '電視': '电视',
      '電影': '电影',
      '製作': '制作',
      '雜誌': '杂志',
      '週刊': '周刊',
      '連載': '连载',
      '小說': '小说',
    };
    var value = text;
    for (final entry in map.entries) {
      value = value.replaceAll(entry.key, entry.value);
    }
    return value;
  }

  static Map<String, dynamic>? _firstPage(dynamic data) {
    if (data is! Map) return null;
    final query = data['query'];
    if (query is! Map) return null;
    final pages = query['pages'];
    if (pages is! Map) return null;
    for (final value in pages.values) {
      if (value is Map) return Map<String, dynamic>.from(value);
    }
    return null;
  }

  static Future<dynamic> _getJson(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.userAgentHeader, _ua);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 10));
      return jsonDecode(body);
    } finally {
      client.close(force: true);
    }
  }

  static Future<MoegirlInfo?> _readCache(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null || raw.isEmpty) return null;
      final map = jsonDecode(raw);
      if (map is! Map) return null;
      final entry = map[key];
      if (entry is! Map) return null;
      final at = entry['at'];
      if (at is! int) return null;
      final age = DateTime.now().millisecondsSinceEpoch - at;
      if (age > _maxAge.inMilliseconds) return null;
      return MoegirlInfo.fromJson(Map<String, dynamic>.from(entry));
    } catch (_) {
      return null;
    }
  }

  static Future<void> _writeCache(String key, MoegirlInfo info) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      Map<String, dynamic> map = {};
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) map = Map<String, dynamic>.from(decoded);
      }
      map[key] = {
        ...info.toJson(),
        'at': DateTime.now().millisecondsSinceEpoch,
      };
      if (map.length > 200) {
        final keys = map.keys.toList();
        for (final old in keys.take(keys.length - 200)) {
          map.remove(old);
        }
      }
      await prefs.setString(_cacheKey, jsonEncode(map));
    } catch (_) {}
  }
}
