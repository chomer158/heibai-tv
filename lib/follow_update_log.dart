/// 追剧更新流水：只记「我追的剧从第几集更新到第几集」，
/// 给追剧日历按天汇总用。数据留在本地，跟着用户走。
class FollowUpdateEvent {
  const FollowUpdateEvent({
    required this.dramaId,
    required this.title,
    required this.source,
    required this.fromEpisode,
    required this.toEpisode,
    required this.at,
  });

  final String dramaId;
  final String title;
  final String source;
  final int fromEpisode;
  final int toEpisode;
  final DateTime at;

  DateTime get day => DateTime(at.year, at.month, at.day);

  String get dayKey =>
      '${at.year.toString().padLeft(4, '0')}-'
      '${at.month.toString().padLeft(2, '0')}-'
      '${at.day.toString().padLeft(2, '0')}';

  Map<String, Object?> toJson() => {
    'id': dramaId,
    'title': title,
    'source': source,
    'from': fromEpisode,
    'to': toEpisode,
    'at': at.toIso8601String(),
  };

  static FollowUpdateEvent? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    final at = DateTime.tryParse(raw['at']?.toString() ?? '');
    if (id.isEmpty || at == null) return null;
    final from = raw['from'] is int
        ? raw['from'] as int
        : int.tryParse(raw['from']?.toString() ?? '') ?? 0;
    final to = raw['to'] is int
        ? raw['to'] as int
        : int.tryParse(raw['to']?.toString() ?? '') ?? 0;
    return FollowUpdateEvent(
      dramaId: id,
      title: raw['title']?.toString() ?? '',
      source: raw['source']?.toString() ?? '',
      fromEpisode: from,
      toEpisode: to > from ? to : from,
      at: at,
    );
  }
}

/// 流水裁剪：最多留 [maxEntries] 条、只留最近 [keepDays] 天。
/// 追剧日历不需要无限历史，留太多反而占本地存储。
List<FollowUpdateEvent> trimFollowUpdates(
  Iterable<FollowUpdateEvent> events, {
  DateTime? now,
  int maxEntries = 400,
  int keepDays = 120,
}) {
  final clock = now ?? DateTime.now();
  final cutoff = DateTime(
    clock.year,
    clock.month,
    clock.day,
  ).subtract(Duration(days: keepDays));
  final kept = [
    for (final event in events)
      if (!event.at.isBefore(cutoff)) event,
  ]..sort((a, b) => b.at.compareTo(a.at));
  if (kept.length > maxEntries) return kept.sublist(0, maxEntries);
  return kept;
}

/// 把流水按天分组（key 是零点），组内按时间倒序。
Map<DateTime, List<FollowUpdateEvent>> groupFollowUpdatesByDay(
  Iterable<FollowUpdateEvent> events,
) {
  final grouped = <DateTime, List<FollowUpdateEvent>>{};
  for (final event in events) {
    (grouped[event.day] ??= <FollowUpdateEvent>[]).add(event);
  }
  for (final list in grouped.values) {
    list.sort((a, b) => b.at.compareTo(a.at));
  }
  return grouped;
}
