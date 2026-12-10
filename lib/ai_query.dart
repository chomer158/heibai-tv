/// 把「一句话搜剧」拆成能拿去查站源的条件。
///
/// 这层是纯本地规则，不连大模型：先认人话里的题材、状态、年份、排序词，
/// 再把剩下的话当关键词。拆不干净也没关系，原文还会兜底搜一次。
class AiQuery {
  const AiQuery({
    required this.raw,
    this.genres = const [],
    this.keywords = const [],
    this.likeTitles = const [],
    this.status = '',
    this.year = 0,
    this.sort = '',
  });

  final String raw;
  final List<String> genres;
  final List<String> keywords;

  /// 「类似《X》」「像 X」里的 X：用来判断「差不多的」，不直接拿去搜。
  final List<String> likeTitles;
  final String status;
  final int year;
  final String sort;

  bool get isEmpty =>
      genres.isEmpty &&
      keywords.isEmpty &&
      likeTitles.isEmpty &&
      status.isEmpty &&
      year == 0 &&
      sort.isEmpty;

  /// 按优先级排好的检索词：书名号/「类似 xx」这类最准，其次题材，最后原文。
  List<String> get searchTerms {
    final terms = <String>[];
    void add(String value) {
      final term = value.trim();
      if (term.isEmpty || terms.contains(term)) return;
      terms.add(term);
    }

    for (final keyword in keywords) {
      add(keyword);
    }
    for (final genre in genres) {
      add(genre);
    }
    if (terms.isEmpty) add(raw);
    return terms.take(4).toList();
  }

  /// 结果卡片上的小字，解释「我按什么在找」。
  List<String> get chips => [
    ...genres.take(3),
    ...keywords.take(3),
    for (final title in likeTitles.take(1)) '类似 $title',
    if (status.isNotEmpty) status,
    if (year > 0) '$year',
    if (sort.isNotEmpty) sort,
  ].take(8).toList();
}

const _genreWords = <String>[
  // 长词放前面，避免被短词先吃掉。
  '先婚后爱',
  '破镜重圆',
  '带球跑',
  '双男主',
  '大女主',
  '女强',
  '甜宠',
  '虐恋',
  '重生',
  '穿越',
  '复仇',
  '战神',
  '赘婿',
  '系统',
  '逆袭',
  '总裁',
  '豪门',
  '豪门恩怨',
  '都市',
  '古装',
  '宫斗',
  '宅斗',
  '萌宝',
  '悬疑',
  '玄幻',
  '仙侠',
  '校园',
  '青春',
  '恋爱',
  '年代',
  '家庭',
  '婆媳',
  '神医',
  '神豪',
  '龙王',
  '鉴宝',
  '盗墓',
  '民国',
  '谍战',
  '军旅',
  '乡村',
  '美食',
  '职场',
  '赘婿逆袭',
  '玄幻仙侠',
  '古装权谋',
];

final List<String> _genresByLength = [..._genreWords]
  ..sort((a, b) => b.length.compareTo(a.length));

const _stopWords = <String>[
  '我想看',
  '想看',
  '我要看',
  '帮我找',
  '帮我搜',
  '给我找',
  '给我推荐',
  '推荐一下',
  '推荐',
  '有没有',
  '有什么',
  '什么',
  '那种',
  '这部',
  '一些',
  '一点',
  '来点',
  '看看',
  '找找',
  '搜索',
  '搜一下',
  '类似',
  '像',
  '跟',
  '和',
  '的',
  '剧',
  '短剧',
  '电视剧',
  '动漫',
  '电影',
  '综艺',
  '一部',
  '全集',
  '在线',
  '免费',
  '好看',
  '比较好',
  '最近',
  '最新',
  '新出',
  '刚出',
  '现在',
  '热播',
  '火',
  '热门',
  '高分',
  '口碑',
  '评分',
  '完结',
  '已完结',
  '更新中',
  '在更',
  '连载',
  '没更完',
];

AiQuery parseAiQuery(String input) {
  final raw = input.trim();
  if (raw.isEmpty) return const AiQuery(raw: '');
  var text = raw;
  final genres = <String>[];
  final keywords = <String>[];
  final likeTitles = <String>[];

  // 「类似《X》」先摘出来：X 是参照物，不拿去搜。
  final quotedLike = RegExp(r'(?:类似|像|跟)\s*《([^》]{1,30})》');
  for (final match in quotedLike.allMatches(text)) {
    final title = match.group(1)?.trim() ?? '';
    if (title.isNotEmpty) likeTitles.add(title);
  }
  text = text.replaceAll(quotedLike, ' ');

  // 剩下的《书名号》就是剧名，最优先。
  for (final match in RegExp(r'《([^》]{1,30})》').allMatches(text)) {
    final title = match.group(1)?.trim() ?? '';
    if (title.isNotEmpty) keywords.add(title);
  }
  text = text.replaceAll(RegExp(r'《[^》]*》'), ' ');

  // 「类似 xxx」「像 xxx」（不带书名号的）。
  final likes = RegExp(r'(?:类似|像|跟)([\u4e00-\u9fa5A-Za-z0-9]{2,20})');
  for (final match in likes.allMatches(text)) {
    final title = match.group(1)?.trim() ?? '';
    if (title.isEmpty || title.startsWith('的') || _stopWords.contains(title)) {
      continue;
    }
    likeTitles.add(title);
    text = text.replaceFirst(title, ' ');
  }

  var status = '';
  if (RegExp(r'完结|已完结|全剧终|更完了').hasMatch(text)) {
    status = '完结';
  } else if (RegExp(r'更新中|在更|连载|没更完|追更').hasMatch(text)) {
    status = '更新中';
  }

  var sort = '';
  if (RegExp(r'高分|口碑|评分高|好评').hasMatch(text)) {
    sort = '口碑';
  } else if (RegExp(r'热门|最火|爆款|热播').hasMatch(text)) {
    sort = '热门';
  } else if (RegExp(r'最新|刚出|新出').hasMatch(text)) {
    sort = '最新';
  }

  var year = 0;
  final yearMatch = RegExp(r'(20\d{2})').firstMatch(text);
  if (yearMatch != null) year = int.tryParse(yearMatch.group(1)!) ?? 0;

  // 题材词：先识别长的（「豪门恩怨」优先于「豪门」），再从文本里抠掉，
  // 避免又当关键词搜一遍。
  for (final genre in _genresByLength) {
    if (text.contains(genre) && !genres.contains(genre)) {
      genres.add(genre);
      text = text.replaceAll(genre, ' ');
    }
  }

  // 剩下的中文/字母片段当关键词，去掉停用词和单字。
  final leftover = <String>[];
  for (final match in RegExp(
    r'[\u4e00-\u9fa5A-Za-z0-9]{2,12}',
  ).allMatches(text)) {
    var piece = match.group(0) ?? '';
    for (final stop in _stopWords) {
      piece = piece.replaceAll(stop, '');
    }
    piece = piece.trim();
    if (piece.length >= 2 &&
        !genres.contains(piece) &&
        !keywords.contains(piece)) {
      leftover.add(piece);
    }
  }
  keywords.addAll(leftover);

  return AiQuery(
    raw: raw,
    genres: genres,
    keywords: keywords,
    likeTitles: likeTitles,
    status: status,
    year: year,
    sort: sort,
  );
}
