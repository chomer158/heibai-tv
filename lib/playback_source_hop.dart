import 'core_bridge.dart';
import 'models.dart';
import 'source_categories.dart';

/// 自动换源的结果：别的站源里找到的同一部剧，以及对应的集号。
class SourceHopMatch {
  const SourceHopMatch({
    required this.detail,
    required this.index,
    required this.sourceName,
  });

  final DramaDetail detail;
  final int index;
  final String sourceName;
}

/// 播放失败后，去别的站源里找同一部剧。
///
/// 只在「同名 + 集数够」时才算命中，避免搜错片；
/// 按当前剧的类型优先（动漫先试动漫源），一个个试，试过的记下来不回头。
class PlaybackSourceHop {
  PlaybackSourceHop(this.repository);

  final AppRepository repository;

  static final RegExp _noise = RegExp(
    r'[\s\u3000·・、。，,.!！?？:：;；"“”‘’()（）\[\]【】《》<>/\\|+＋\-—_~～]',
  );
  static final RegExp _season = RegExp(
    r'第\s*[\d一二三四五六七八九十]+\s*[季期部]',
    caseSensitive: false,
  );
  static final RegExp _seasonEn = RegExp(r'(season|s)\s*\d+', caseSensitive: false);

  /// 把剧名抹平成可比较的样子：去空格、标点、第几季/第几期。
  static String normalizeTitle(String raw) {
    var value = raw.toLowerCase();
    value = value.replaceAll(_season, '');
    value = value.replaceAll(_seasonEn, '');
    value = value.replaceAll(_noise, '');
    return value;
  }

  /// 两个剧名是不是同一部：抹平后完全一样，或短的是长的前缀/子串且只差几个字。
  static bool sameTitle(String left, String right) {
    final a = normalizeTitle(left);
    final b = normalizeTitle(right);
    if (a.isEmpty || b.isEmpty) return false;
    if (a == b) return true;
    final short = a.length <= b.length ? a : b;
    final long = short == a ? b : a;
    return short.length >= 3 &&
        long.contains(short) &&
        long.length - short.length <= 4;
  }

  /// 找同一部剧的另一个源；找不到返回 null。
  Future<SourceHopMatch?> find({
    required Drama current,
    required int episodeNumber,
    required List<SourceSite> sites,
    required Set<String> tried,
    int limit = 3,
  }) async {
    if (current.local || current.title.trim().isEmpty) return null;
    final category = sourceCategoryOf(current.source);
    final ordered = [
      for (final site in sites)
        if (site.id != current.source && !tried.contains(site.id)) site,
    ]..sort((left, right) {
        final leftSame = sourceCategoryOf(left.id) == category ? 0 : 1;
        final rightSame = sourceCategoryOf(right.id) == category ? 0 : 1;
        return leftSame.compareTo(rightSame);
      });

    for (final site in ordered.take(limit)) {
      tried.add(site.id);
      List<Drama>? items;
      try {
        final page = await repository
            .catalog(site.id, query: current.title)
            .timeout(const Duration(seconds: 6));
        items = page.items;
      } catch (_) {
        continue;
      }
      final rows = items;
      if (rows == null) continue;
      for (final item in rows) {
        if (!sameTitle(item.title, current.title)) continue;
        if (item.episodes > 0 && item.episodes < episodeNumber) continue;
        try {
          final detail = await repository
              .detail(item)
              .timeout(const Duration(seconds: 8));
          final index = _episodeIndex(detail, episodeNumber);
          if (index < 0) continue;
          return SourceHopMatch(
            detail: detail,
            index: index,
            sourceName: site.name,
          );
        } catch (_) {
          continue;
        }
      }
    }
    return null;
  }

  int _episodeIndex(DramaDetail detail, int episodeNumber) {
    for (var i = 0; i < detail.episodes.length; i++) {
      if (detail.episodes[i].number == episodeNumber) return i;
    }
    final fallback = episodeNumber - 1;
    if (fallback >= 0 && fallback < detail.episodes.length) return fallback;
    return -1;
  }
}
