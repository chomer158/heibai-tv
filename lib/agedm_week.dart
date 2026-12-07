import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// AGE 的「本周放送列表」：按周一到周日分组的更新时间表。
/// 数据来自 AGE 的 home-list 接口里的 `week_list`（0..6 对应周一到周日）。
class AgedmWeekEntry {
  const AgedmWeekEntry({
    required this.id,
    required this.name,
    required this.label,
  });

  final int id;
  final String name;

  /// 形如「01:30 第9集」或「完结」。
  final String label;

  bool get finished => label.contains('完');
}

class AgedmWeek {
  const AgedmWeek(this.days);

  /// 0..6 = 周一到周日。
  final List<List<AgedmWeekEntry>> days;

  bool get isEmpty => days.every((day) => day.isEmpty);
}

class AgedmWeekSource {
  AgedmWeekSource._();

  static const _host = 'https://api.agedm.io/v2/home-list';
  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/122.0 Safari/537.36';
  static AgedmWeek? _cache;
  static DateTime? _at;
  static const _ttl = Duration(minutes: 30);

  static Future<AgedmWeek?> load({bool force = false}) async {
    final cached = _cache;
    if (!force &&
        cached != null &&
        _at != null &&
        DateTime.now().difference(_at!) < _ttl) {
      return cached;
    }
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 10);
      try {
        final request = await client.getUrl(Uri.parse(_host));
        request.headers.set(HttpHeaders.userAgentHeader, _ua);
        request.headers.set(HttpHeaders.acceptHeader, 'application/json');
        request.headers.set(HttpHeaders.refererHeader, 'https://m.agedm.io/');
        final response = await request.close().timeout(
          const Duration(seconds: 12),
        );
        if (response.statusCode != 200) return cached;
        final body = await response
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 12));
        final data = jsonDecode(body);
        if (data is! Map) return cached;
        final raw = data['week_list'];
        if (raw is! Map) return cached;
        final days = List.generate(7, (_) => <AgedmWeekEntry>[]);
        for (var index = 0; index < 7; index++) {
          final list = raw['$index'];
          if (list is! List) continue;
          for (final item in list) {
            if (item is! Map) continue;
            final id = item['id'];
            final name = item['name'];
            if (id is! num || name is! String) continue;
            days[index].add(
              AgedmWeekEntry(
                id: id.toInt(),
                name: name,
                label: (item['namefornew'] as String? ?? '').trim(),
              ),
            );
          }
        }
        final week = AgedmWeek(days);
        if (week.isEmpty) return cached;
        _cache = week;
        _at = DateTime.now();
        return week;
      } finally {
        client.close(force: true);
      }
    } catch (_) {
      return cached;
    }
  }
}
