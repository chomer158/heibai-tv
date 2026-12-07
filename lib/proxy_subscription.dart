import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_language.dart';

class ProxySubscription {
  const ProxySubscription({
    this.url = '',
    this.enabled = false,
    this.port = 7890,
    this.name = '',
    this.upload = 0,
    this.download = 0,
    this.total = 0,
    this.expire = 0,
    this.nodes = 0,
    this.updatedAt = 0,
    this.error = '',
    this.config = '',
    this.node = '',
  });

  final String url;
  final bool enabled;
  final int port;
  final String name;
  final int upload;
  final int download;
  final int total;
  final int expire;
  final int nodes;
  final int updatedAt;
  final String error;
  final String config;

  /// 选中的节点名；空 = 自动（内核自己测速挑最快）。
  final String node;

  int get used => upload + download;
  int get remaining => total <= 0 ? 0 : (total - used).clamp(0, total);
  double get progress => total <= 0 ? 0 : (used / total).clamp(0.0, 1.0);
  bool get hasTraffic => total > 0;
  DateTime? get expireAt =>
      expire > 0 ? DateTime.fromMillisecondsSinceEpoch(expire * 1000) : null;

  ProxySubscription copyWith({
    String? url,
    bool? enabled,
    int? port,
    String? name,
    int? upload,
    int? download,
    int? total,
    int? expire,
    int? nodes,
    int? updatedAt,
    String? error,
    String? config,
    String? node,
  }) => ProxySubscription(
    url: url ?? this.url,
    enabled: enabled ?? this.enabled,
    port: port ?? this.port,
    name: name ?? this.name,
    upload: upload ?? this.upload,
    download: download ?? this.download,
    total: total ?? this.total,
    expire: expire ?? this.expire,
    nodes: nodes ?? this.nodes,
    updatedAt: updatedAt ?? this.updatedAt,
    error: error ?? this.error,
    config: config ?? this.config,
    node: node ?? this.node,
  );

  Map<String, dynamic> toJson() => {
    'url': url,
    'enabled': enabled,
    'port': port,
    'name': name,
    'upload': upload,
    'download': download,
    'total': total,
    'expire': expire,
    'nodes': nodes,
    'updatedAt': updatedAt,
    'error': error,
    'config': config,
    'node': node,
  };

  factory ProxySubscription.fromJson(Map<String, dynamic> json) =>
      ProxySubscription(
        url: json['url'] as String? ?? '',
        enabled: json['enabled'] == true,
        port: json['port'] is int ? json['port'] as int : 7890,
        name: json['name'] as String? ?? '',
        upload: json['upload'] is int ? json['upload'] as int : 0,
        download: json['download'] is int ? json['download'] as int : 0,
        total: json['total'] is int ? json['total'] as int : 0,
        expire: json['expire'] is int ? json['expire'] as int : 0,
        nodes: json['nodes'] is int ? json['nodes'] as int : 0,
        updatedAt: json['updatedAt'] is int ? json['updatedAt'] as int : 0,
        error: json['error'] as String? ?? '',
        config: json['config'] as String? ?? '',
        node: json['node'] as String? ?? '',
      );
}

class ProxySubscriptionStore extends ChangeNotifier {
  static const _key = 'proxy.subscription.v1';
  static const _maxAge = Duration(hours: 6);

  ProxySubscription _value = const ProxySubscription();
  bool _loaded = false;
  bool _refreshing = false;
  bool _disposed = false;

  ProxySubscription get value => _value;
  bool get loaded => _loaded;
  bool get refreshing => _refreshing;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw != null && raw.isNotEmpty) {
        _value = ProxySubscription.fromJson(
          Map<String, dynamic>.from(jsonDecode(raw) as Map),
        );
      }
    } catch (_) {
      _value = const ProxySubscription();
    }
    _loaded = true;
    if (!_disposed) notifyListeners();
    if (_value.url.isNotEmpty &&
        DateTime.now().millisecondsSinceEpoch - _value.updatedAt >
            _maxAge.inMilliseconds &&
        !_refreshing) {
      unawaited(refresh());
    }
  }

  Future<void> save(ProxySubscription value) async {
    _value = value;
    if (!_disposed) notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(value.toJson()));
    } catch (_) {}
  }

  Future<void> refresh() async {
    if (_refreshing || _value.url.isEmpty) return;
    _refreshing = true;
    if (!_disposed) notifyListeners();
    try {
      final info = await fetchProxySubscription(_value.url);
      final next = _value.copyWith(
        name: info.name,
        upload: info.upload,
        download: info.download,
        total: info.total,
        expire: info.expire,
        nodes: info.nodes,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
        error: '',
        config: info.config,
      );
      await save(next);
    } catch (failure) {
      final message = failure is StateError ? failure.message : '$failure';
      await save(
        _value.copyWith(
          error: message,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    } finally {
      _refreshing = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

Future<ProxySubscription> fetchProxySubscription(String rawUrl) async {
  final uri = Uri.tryParse(rawUrl.trim());
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    throw StateError(tr('订阅链接需要以 http:// 或 https:// 开头'));
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final request = await client.getUrl(uri);
    request.headers.set(HttpHeaders.userAgentHeader, 'Clash.Meta/v1.18.10');
    request.headers.set(HttpHeaders.acceptHeader, '*/*');
    final response = await request.close();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(tr('订阅返回 HTTP {0}', [response.statusCode]));
    }
    final body = await response.transform(utf8.decoder).join();
    final info = response.headers.value('subscription-userinfo');
    final title = response.headers.value('profile-title');
    final parsed = _parseUserInfo(info);
    return ProxySubscription(
      name: _decodeTitle(title),
      upload: parsed.$1,
      download: parsed.$2,
      total: parsed.$3,
      expire: parsed.$4,
      nodes: _countNodes(body),
      config: body,
    );
  } on SocketException catch (error) {
    throw StateError(tr('连不上订阅地址：{0}', [error.message]));
  } on HttpException catch (error) {
    throw StateError(tr('订阅请求失败：{0}', [error.message]));
  } finally {
    client.close(force: true);
  }
}

(int, int, int, int) _parseUserInfo(String? raw) {
  if (raw == null || raw.isEmpty) return (0, 0, 0, 0);
  int value(String key) {
    final match = RegExp('$key=(\\d+)').firstMatch(raw);
    return match == null ? 0 : int.tryParse(match.group(1) ?? '') ?? 0;
  }

  return (value('upload'), value('download'), value('total'), value('expire'));
}

String _decodeTitle(String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty) return '';
  if (value.startsWith('base64:')) {
    try {
      return utf8.decode(base64.decode(value.substring(7)));
    } catch (_) {
      return '';
    }
  }
  return value;
}

int _countNodes(String body) {
  final text = body.trim();
  if (text.isEmpty) return 0;
  if (text.contains('proxies:')) {
    var inProxies = false;
    var count = 0;
    for (final line in text.split('\n')) {
      if (line.startsWith('proxies:')) {
        inProxies = true;
        continue;
      }
      if (!inProxies) continue;
      if (line.trim().isEmpty) continue;
      if (!line.startsWith(' ') && !line.startsWith('-')) break;
      if (line.trimLeft().startsWith('- ')) count++;
    }
    return count;
  }
  var decoded = text;
  try {
    decoded = utf8.decode(
      base64.decode(text.replaceAll(RegExp(r'\s'), '')),
    );
  } catch (_) {}
  return RegExp(
    r'(^|\n)\s*(vmess|vless|ss|ssr|trojan|hysteria2?|tuic)://',
    caseSensitive: false,
  ).allMatches(decoded).length;
}

String formatTraffic(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = value >= 100 || unit == 0 ? 0 : value >= 10 ? 1 : 2;
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}

String formatExpire(int unixSeconds) {
  if (unixSeconds <= 0) return '';
  final date = DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000);
  return '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}
