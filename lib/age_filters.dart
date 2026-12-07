/// AGE 动漫自己的筛选维度（从它目录页的筛选链接里逐条抄下来的）。
///
/// 地址格式：/catalog/<版本>-<年份>-<首字母>-<类型>-<资源>-<排序>-<页码>-<地区>-<季度>-<状态>
/// 各段默认 "all"，排序默认 "time"。
class AgeFilterOption {
  const AgeFilterOption(this.name, this.value);
  final String name;
  final String value;
}

class AgeFilterGroup {
  const AgeFilterGroup({
    required this.key,
    required this.label,
    required this.options,
  });
  final String key;
  final String label;
  final List<AgeFilterOption> options;
}

const ageFilterGroups = <AgeFilterGroup>[
  AgeFilterGroup(
    key: 'area',
    label: '地区',
    options: const [
    AgeFilterOption('日本', '日本'),
    AgeFilterOption('中国', '中国'),
    AgeFilterOption('欧美', '欧美'),
    ],
  ),
  AgeFilterGroup(
    key: 'version',
    label: '版本',
    options: const [
    AgeFilterOption('TV', 'TV'),
    AgeFilterOption('剧场版', '剧场版'),
    AgeFilterOption('OVA', 'OVA'),
    ],
  ),
  AgeFilterGroup(
    key: 'letter',
    label: '首字母',
    options: const [
    AgeFilterOption('A', 'A'),
    AgeFilterOption('B', 'B'),
    AgeFilterOption('C', 'C'),
    AgeFilterOption('D', 'D'),
    AgeFilterOption('E', 'E'),
    AgeFilterOption('F', 'F'),
    AgeFilterOption('H', 'H'),
    AgeFilterOption('I', 'I'),
    AgeFilterOption('J', 'J'),
    AgeFilterOption('K', 'K'),
    AgeFilterOption('L', 'L'),
    AgeFilterOption('M', 'M'),
    AgeFilterOption('N', 'N'),
    AgeFilterOption('O', 'O'),
    AgeFilterOption('P', 'P'),
    AgeFilterOption('Q', 'Q'),
    AgeFilterOption('R', 'R'),
    AgeFilterOption('S', 'S'),
    AgeFilterOption('T', 'T'),
    AgeFilterOption('U', 'U'),
    AgeFilterOption('V', 'V'),
    AgeFilterOption('W', 'W'),
    AgeFilterOption('X', 'X'),
    AgeFilterOption('Y', 'Y'),
    AgeFilterOption('Z', 'Z'),
    ],
  ),
  AgeFilterGroup(
    key: 'year',
    label: '年份',
    options: const [
    AgeFilterOption('2026', '2026'),
    AgeFilterOption('2025', '2025'),
    AgeFilterOption('2024', '2024'),
    AgeFilterOption('2023', '2023'),
    AgeFilterOption('2022', '2022'),
    AgeFilterOption('2021', '2021'),
    AgeFilterOption('2020', '2020'),
    AgeFilterOption('2019', '2019'),
    AgeFilterOption('2018', '2018'),
    AgeFilterOption('2017', '2017'),
    AgeFilterOption('2016', '2016'),
    AgeFilterOption('2015', '2015'),
    AgeFilterOption('2014', '2014'),
    AgeFilterOption('2013', '2013'),
    AgeFilterOption('2012', '2012'),
    AgeFilterOption('2011', '2011'),
    AgeFilterOption('2010', '2010'),
    AgeFilterOption('2009', '2009'),
    AgeFilterOption('2008', '2008'),
    AgeFilterOption('2007', '2007'),
    AgeFilterOption('2006', '2006'),
    AgeFilterOption('2005', '2005'),
    AgeFilterOption('2004', '2004'),
    AgeFilterOption('2003', '2003'),
    AgeFilterOption('2002', '2002'),
    AgeFilterOption('2001', '2001'),
    AgeFilterOption('2000以前', '2000以前'),
    ],
  ),
  AgeFilterGroup(
    key: 'season',
    label: '季度',
    options: const [
    AgeFilterOption('1月', '1月'),
    AgeFilterOption('4月', '4月'),
    AgeFilterOption('7月', '7月'),
    AgeFilterOption('10月', '10月'),
    ],
  ),
  AgeFilterGroup(
    key: 'status',
    label: '状态',
    options: const [
    AgeFilterOption('连载', '连载'),
    AgeFilterOption('完结', '完结'),
    AgeFilterOption('未播放', '未播放'),
    ],
  ),
  AgeFilterGroup(
    key: 'tag',
    label: '类型',
    options: const [
    AgeFilterOption('搞笑', '搞笑'),
    AgeFilterOption('运动', '运动'),
    AgeFilterOption('励志', '励志'),
    AgeFilterOption('热血', '热血'),
    AgeFilterOption('战斗', '战斗'),
    AgeFilterOption('竞技', '竞技'),
    AgeFilterOption('校园', '校园'),
    AgeFilterOption('青春', '青春'),
    AgeFilterOption('爱情', '爱情'),
    AgeFilterOption('恋爱', '恋爱'),
    AgeFilterOption('冒险', '冒险'),
    AgeFilterOption('后宫', '后宫'),
    AgeFilterOption('百合', '百合'),
    AgeFilterOption('治愈', '治愈'),
    AgeFilterOption('萝莉', '萝莉'),
    AgeFilterOption('魔法', '魔法'),
    AgeFilterOption('悬疑', '悬疑'),
    AgeFilterOption('推理', '推理'),
    AgeFilterOption('奇幻', '奇幻'),
    AgeFilterOption('科幻', '科幻'),
    AgeFilterOption('游戏', '游戏'),
    AgeFilterOption('神魔', '神魔'),
    AgeFilterOption('恐怖', '恐怖'),
    AgeFilterOption('血腥', '血腥'),
    AgeFilterOption('机战', '机战'),
    AgeFilterOption('战争', '战争'),
    AgeFilterOption('犯罪', '犯罪'),
    AgeFilterOption('历史', '历史'),
    AgeFilterOption('社会', '社会'),
    AgeFilterOption('职场', '职场'),
    AgeFilterOption('剧情', '剧情'),
    AgeFilterOption('伪娘', '伪娘'),
    AgeFilterOption('耽美', '耽美'),
    AgeFilterOption('童年', '童年'),
    AgeFilterOption('教育', '教育'),
    AgeFilterOption('亲子', '亲子'),
    AgeFilterOption('真人', '真人'),
    AgeFilterOption('歌舞', '歌舞'),
    AgeFilterOption('肉番', '肉番'),
    AgeFilterOption('美少女', '美少女'),
    AgeFilterOption('轻小说', '轻小说'),
    AgeFilterOption('吸血鬼', '吸血鬼'),
    AgeFilterOption('女性向', '女性向'),
    AgeFilterOption('泡面番', '泡面番'),
    AgeFilterOption('欢乐向', '欢乐向'),
    ],
  ),
  AgeFilterGroup(
    key: 'source',
    label: '资源',
    options: const [
    AgeFilterOption('BDRIP', 'BDRIP'),
    AgeFilterOption('AGE-RIP', 'AGE-RIP'),
    ],
  ),
  AgeFilterGroup(
    key: 'order',
    label: '时间排序',
    options: const [
    AgeFilterOption('点击量', '点击量'),
    ],
  ),
];

/// 用选中的条件拼出 AGE 的筛选地址段；没选的项保持 all。
String buildAgeFilterSlug(Map<String, String> picked) {
  String value(String key) {
    final v = picked[key];
    return (v == null || v.isEmpty) ? 'all' : v;
  }

  return [
    value('version'),
    value('year'),
    value('letter'),
    value('tag'),
    value('source'),
    picked['order'] ?? 'time',
    '1',
    value('area'),
    value('season'),
    value('status'),
  ].join('-');
}

/// 把现有的筛选地址段还原成已选项（点开筛选页时回填）。
Map<String, String> parseAgeFilterSlug(String slug) {
  final parts = slug.split('-');
  if (parts.length < 7) return {};
  String pick(int index) {
    if (index >= parts.length) return '';
    final v = parts[index];
    return (v == 'all' || v == 'time') ? '' : v;
  }

  return {
    if (pick(0).isNotEmpty) 'version': pick(0),
    if (pick(1).isNotEmpty) 'year': pick(1),
    if (pick(2).isNotEmpty) 'letter': pick(2),
    if (pick(3).isNotEmpty) 'tag': pick(3),
    if (pick(4).isNotEmpty) 'source': pick(4),
    if (parts.length > 5 && parts[5] != 'all' && parts[5] != 'time')
      'order': parts[5],
    if (pick(7).isNotEmpty) 'area': pick(7),
    if (pick(8).isNotEmpty) 'season': pick(8),
    if (pick(9).isNotEmpty) 'status': pick(9),
  };
}

/// 给用户看的一行摘要，比如「日本 · 2026 · 连载」。
String ageFilterSummary(Map<String, String> picked) {
  final parts = <String>[];
  for (final group in ageFilterGroups) {
    final value = picked[group.key];
    if (value == null || value.isEmpty) continue;
    for (final option in group.options) {
      if (option.value == value) {
        parts.add(option.name);
        break;
      }
    }
  }
  return parts.isEmpty ? '筛选' : parts.join(' · ');
}
