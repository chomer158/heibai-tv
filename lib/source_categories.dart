import 'remote_sources.dart';

/// 内置站源的类型；后台加进来的源用 /ds/sources 里的 category。
const Map<String, String> builtinSourceCategories = {
  'hongguo': '短剧',
  'huangguobang': '短剧',
  'huangguowang': '短剧',
  'huangguo-video': '短剧',
  'huangguoai': '短剧',
  'huangdoushuang': '短剧',
  'duanjuapi': '短剧',
  'jinguoduanju': '短剧',
  'heitao': '短剧',
  'huangju': '短剧',
  'agedm': '动漫',
  'agedm2': '动漫',
  'omofun': '动漫',
  'jinpai': '动漫',
};

/// 分类的显示顺序；没归宿的排最后。
const List<String> sourceCategoryOrder = ['短剧', '动漫', '影视', '其他'];

/// 吃瓜类站源：首页和发现页用「一条一条往下」的列表排版。
/// 后台把分类标成「吃瓜」的源自动算进来；每日大赛后台分类是「其他」，单独兜底。
const Set<String> _feedSourceIds = {'wmeirida1'};

bool isFeedSource(String? id) {
  if (id == null || id.isEmpty) return false;
  if (RemoteSources.categoryOf(id) == '吃瓜') return true;
  return _feedSourceIds.contains(id);
}

/// 取一个站源的类型：后台标的优先，其次是内置表，都没有就当「其他」。
String sourceCategoryOf(String id) {
  final remote = RemoteSources.categoryOf(id);
  if (remote.isNotEmpty) return remote;
  final builtin = builtinSourceCategories[id];
  if (builtin != null && builtin.isNotEmpty) return builtin;
  return '其他';
}
