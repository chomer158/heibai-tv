import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../local_store.dart';
import '../../models.dart';
import '../../remote_config.dart';
import '../../remote_sources.dart';
import '../../source_categories.dart';
import '../search/search_page.dart';
import '../shell/app_shell.dart';
import '../widgets/choice_panel.dart';

/// 站源切换面板：以后台下发的清单为准，App 不再写死白名单。
///
/// 面板里显示哪些源由后台决定：
///   - 后台标了 listed=false 的源不列出来（仍可能被回退逻辑用到）；
///   - 后台关掉的源（enabled=false）不列出来；
///   - 当前正在用的源即使不满足上面两条也留着，免得切不回来。
/// 清单没拉到（断网、首次启动）时退回显示本机全部已装源，不让人对着空面板。
Future<void> pickSource(BuildContext anchor, LocalStore store) async {
  final current = store.source;
  final hidden = RemoteConfig.hiddenSources;
  final listed = <String>{
    for (final entry in RemoteSources.items)
      if (entry.enabled && entry.listed) entry.id,
  };
  final sources = store.sources
      .where((s) => !hidden.contains(s.id))
      .where((s) => listed.isEmpty || listed.contains(s.id) || s.id == current)
      .toList();
  if (sources.isEmpty) return;
  final grouped = <String, List<ChoiceOption<String>>>{};
  ChoiceOption<String>? pinned;
  for (final source in sources) {
    // 当前在用的源单独置顶，不在分组里重复出现。
    if (source.id == current) {
      pinned = ChoiceOption(source.id, source.name);
      continue;
    }
    final category = sourceCategoryOf(source.id);
    (grouped[category] ??= []).add(
      ChoiceOption(source.id, source.name),
    );
  }
  final labels = <String>[
    for (final name in sourceCategoryOrder)
      if (grouped.containsKey(name)) name,
    for (final name in grouped.keys)
      if (!sourceCategoryOrder.contains(name)) name,
  ];
  final sections = [
    for (final label in labels)
      ChoiceSection<String>(tr(label), grouped[label]!),
  ];
  final value = await showChoicePanel<String>(
    context: anchor,
    title: tr('全部站源'),
    options: [
      for (final source in sources) ChoiceOption(source.id, source.name),
    ],
    sections: sections,
    selected: store.source,
    grid: ChoiceGrid.sources,
    searchable: sources.length > 6,
    pinned: pinned,
    pinnedLabel: tr('正在使用'),
  );
  if (value == null || value == store.source) return;
  try {
    await store.setSource(value);
  } catch (_) {
    if (!anchor.mounted) return;
    ScaffoldMessenger.maybeOf(
      anchor,
    )?.showSnackBar(SnackBar(content: Text(tr('未能切换站源，请重试'))));
  }
}

Future<void> openSearch(
  BuildContext context,
  LocalStore store,
  SourceSite source, {
  String query = '',
}) => openPage<void>(
  context,
  (_) => SearchPage(store: store, source: source, query: query),
);
