import 'dart:convert';
import 'dart:io';

import 'api_host.dart';
import 'core_bridge.dart';
import 'local_store.dart';
import 'source_modules.dart';

/// 后台（API 域名 /ds）维护的站源列表。
///
/// 后台每加一个站源，App 启动时会自动安装/更新；后台关掉的源，App 会停用。
/// 拿不到列表时静默跳过，不影响正常看剧。
class RemoteSourceEntry {
  const RemoteSourceEntry({
    required this.id,
    required this.name,
    required this.version,
    required this.url,
    required this.enabled,
    this.adult = false,
    this.category = '',
    this.listed = true,
  });

  factory RemoteSourceEntry.fromJson(Map<String, dynamic> json) =>
      RemoteSourceEntry(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        version: json['version'] as String? ?? '',
        url: json['url'] as String? ?? '',
        enabled: json['enabled'] != false,
        adult: json['adult'] == true,
        category: json['category'] as String? ?? '',
        listed: json['listed'] != false,
      );

  final String id;
  final String name;
  final String version;
  final String url;
  final bool enabled;
  final bool adult;
  final String category;

  /// 是否出现在站源切换面板里。后台没写就默认出现；
  /// 标 false 的源仍可被选源外的地方使用（例如回退），只是不在面板列出。
  final bool listed;
}

class RemoteSources {
  static const Duration _timeout = Duration(seconds: 8);

  static List<RemoteSourceEntry> _items = const [];

  static bool loaded = false;

  static List<RemoteSourceEntry> get items => _items;

  /// 后台给某个源标好的类型（短剧 / 动漫 / 影视）；没标就返回空串。
  static String categoryOf(String id) {
    for (final entry in _items) {
      if (entry.id == id) return entry.category.trim();
    }
    return '';
  }

  static Future<void> load() async {
    var host = await ApiHost.resolve();
    for (var attempt = 0; attempt < 2; attempt++) {
      if (await _loadOnce(host)) return;
      if (attempt == 0) host = await ApiHost.next(host);
    }
  }

  static Future<bool> _loadOnce(String host) async {
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = _timeout;
      final request = await client
          .getUrl(Uri.parse('$host/ds/sources'))
          .timeout(_timeout);
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      final response = await request.close().timeout(_timeout);
      if (response.statusCode != 200) return false;
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 10));
      final decoded = jsonDecode(body);
      if (decoded is! Map) return false;
      final rows = decoded['sources'];
      if (rows is! List) return false;
      _items = [
        for (final row in rows)
          if (row is Map) RemoteSourceEntry.fromJson(Map<String, dynamic>.from(row)),
      ];
      loaded = true;
      return true;
    } catch (_) {
      // 拿不到就保持原样
      return false;
    } finally {
      client?.close(force: true);
    }
  }
}

/// 后台给的模块地址可能还是旧域名（f.），下载时换成当前探活出来的域名，
/// 免得某个入口被掐就连模块都装不上。
String _onCurrentHost(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) return url;
  if (!uri.host.endsWith('huajijiang.app')) return url;
  final current = Uri.tryParse(ApiHost.cached);
  if (current == null || current.host.isEmpty) return url;
  return uri.replace(scheme: current.scheme, host: current.host).toString();
}

/// 按后台列表对齐本机站源：缺的装上、旧版本的更新、关掉的停用。
Future<void> syncRemoteSources(AppRepository repository, LocalStore store) async {
  if (store.locked || !store.profile.admin) return;
  await RemoteSources.load();
  final entries = RemoteSources.items;
  if (entries.isEmpty) return;

  final List<SourceModule> installed;
  try {
    installed = await repository.modules();
  } catch (_) {
    return;
  }
  final current = {for (final module in installed) module.id: module};

  for (final entry in entries) {
    if (entry.id.isEmpty) continue;
    if (!entry.enabled) {
      final module = current[entry.id];
      if (module != null && store.sourceEnabled(entry.id)) {
        try {
          await store.setSourceEnabled(entry.id, false);
        } catch (_) {}
      }
      continue;
    }
    if (entry.url.isEmpty) continue;
    final module = current[entry.id];
    if (module != null &&
        module.error.isEmpty &&
        !isNewerModuleVersion(entry.version, module.version)) {
      continue;
    }
    try {
      final prepared = await repository.prepareModule(
        url: _onCurrentHost(entry.url),
      );
      final id = await repository.installModule(prepared.token);
      if (!store.sourceEnabled(id)) {
        try {
          await store.setSourceEnabled(id, true);
        } catch (_) {}
      }
    } catch (_) {
      // 单个源失败不影响其它源
    }
  }
}
