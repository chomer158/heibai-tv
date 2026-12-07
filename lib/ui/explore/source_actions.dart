import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../local_store.dart';
import '../../models.dart';
import '../../source_categories.dart';
import '../search/search_page.dart';
import '../shell/app_shell.dart';
import '../widgets/choice_panel.dart';

Future<void> pickSource(BuildContext anchor, LocalStore store) async {
  final sources = store.sources;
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
