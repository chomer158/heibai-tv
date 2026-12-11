import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../local_store.dart';
import '../../models.dart';
import '../../source_categories.dart';
import '../search/search_page.dart';
import '../shell/app_shell.dart';
import '../widgets/choice_panel.dart';

/// 只留这几个站源：短剧合集、红果、黄果短剧、黄豆爽、AGE（新旧两个模块）、OmoFun。
/// 别的源（云端加的、内置的备份站）不显示，但已经装着的不会卸载。
const _keptSourceIds = {
  'duanjuapi',
  'hongguo',
  'huangguobang',
  'huangdoushuang',
  'drama91',
  'agedm',
  'agedm2',
  'omofun',
  'wmeirida1',
  'waiwu01',
  'w53fafcbf',
  'wcdf50496',
  'wc547a8e9',
};

Future<void> pickSource(BuildContext anchor, LocalStore store) async {
  final current = store.source;
  final sources = store.sources
      .where((s) => _keptSourceIds.contains(s.id) || s.id == current)
      .toList();
  if (sources.isEmpty) return;
  final grouped = <String, List<ChoiceOption<String>>>{};
  for (final source in sources) {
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
