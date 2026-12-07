import 'package:flutter/material.dart';

import '../../age_filters.dart';
import '../../app_language.dart';
import '../../explore_feed.dart';
import '../../models.dart';
import '../app_scope.dart';
import '../widgets/facet_row.dart';
import '../widgets/glass.dart';

/// 分类页：像网站的「筛选」面板那样，一行一个维度。
///
/// 左边是维度标签块，右边的选项按屏幕宽度自动换行；
/// 不再把所有分类挤进一根横向滚动的条里。
class CategoryPage extends StatefulWidget {
  const CategoryPage({super.key, required this.explore});
  final ExploreFeed explore;

  @override
  State<CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends State<CategoryPage> {
  final _search = TextEditingController();
  final _picked = <String, String>{};
  String _query = '';

  @override
  void initState() {
    super.initState();
    final id = widget.explore.tab.id;
    if (id.startsWith('agef:')) {
      _picked.addAll(parseAgeFilterSlug(id.substring(5)));
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<CatalogCategory> _filter(
    List<CatalogCategory> tabs,
    String Function(CatalogCategory) label,
  ) {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return tabs;
    return [
      for (final tab in tabs)
        if (label(tab).toLowerCase().contains(query)) tab,
    ];
  }

  void _pick(String id) {
    widget.explore.select(id);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final form = AppScope.formFactorOf(context);
    final inset = switch (form) {
      FormFactor.phone => 16.0,
      FormFactor.pad || FormFactor.window => 24.0,
      FormFactor.television => 32.0,
    };
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: widget.explore,
          builder: (context, _) {
            final explore = widget.explore;
            final mainTabs = [
              for (final tab in explore.tabs)
                if (!tab.id.startsWith('q:')) tab,
            ];
            final genreTabs = [
              for (final tab in explore.tabs)
                if (tab.id.startsWith('q:')) tab,
            ];
            String labelOf(CatalogCategory tab) =>
                tab.id == CatalogCategory.all.id ||
                    tab.id == recommendTab.id
                ? tr(tab.name)
                : tab.name;
            final main = _filter(mainTabs, labelOf);
            final genres = _filter(genreTabs, (tab) => tab.name);
            final anime = explore.source?.group == 'anime';
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(inset - 8, 8, inset, 0),
                  child: Row(
                    children: [
                      GlassIconButton(
                        icon: Icons.arrow_back_rounded,
                        tooltip: tr('返回'),
                        size: 34,
                        onPressed: () => Navigator.pop(context),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          tr('分类'),
                          style: Theme.of(context).textTheme.headlineMedium
                              ?.copyWith(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(inset, 14, inset, 0),
                  child: TextField(
                    controller: _search,
                    onChanged: (value) => setState(() => _query = value),
                    style: const TextStyle(fontSize: 14),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: colors.surfaceContainerHigh,
                      hintText: tr('搜分类'),
                      hintStyle: TextStyle(
                        fontSize: 13.5,
                        color: colors.onSurfaceVariant,
                      ),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        size: 19,
                        color: colors.onSurfaceVariant,
                      ),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: tr('清除'),
                              onPressed: () {
                                _search.clear();
                                setState(() => _query = '');
                              },
                              icon: const Icon(Icons.close_rounded, size: 18),
                            ),
                      contentPadding: const EdgeInsets.symmetric(vertical: 13),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(inset, 18, inset, 28),
                    children: [
                      if (anime) ...[
                        for (final group in ageFilterGroups)
                          FacetRow(
                            label: group.label,
                            options: [
                              FacetOption('all', tr('全部')),
                              for (final option in group.options)
                                FacetOption(option.value, option.name),
                            ],
                            selectedId: _picked[group.key] ?? 'all',
                            onSelected: (value) => setState(() {
                              if (value == 'all') {
                                _picked.remove(group.key);
                              } else {
                                _picked[group.key] = value;
                              }
                            }),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(top: 18),
                          child: Row(
                            children: [
                              Expanded(
                                child: FilledButton(
                                  onPressed: () {
                                    explore.applyAgeFilter(
                                      buildAgeFilterSlug(_picked),
                                      ageFilterSummary(_picked),
                                    );
                                    Navigator.pop(context);
                                  },
                                  child: Text(tr('应用筛选')),
                                ),
                              ),
                              const SizedBox(width: 10),
                              TextButton(
                                onPressed: () => setState(_picked.clear),
                                child: Text(tr('重置')),
                              ),
                            ],
                          ),
                        ),
                      ] else ...[
                        if (main.isNotEmpty)
                          FacetRow(
                            label: tr('分类'),
                            options: [
                              for (final tab in main)
                                FacetOption(tab.id, labelOf(tab)),
                            ],
                            selectedId: explore.tab.id,
                            onSelected: _pick,
                          ),
                        if (genres.isNotEmpty)
                          FacetRow(
                            label: tr('题材'),
                            options: [
                              for (final tab in genres)
                                FacetOption(tab.id, tab.name),
                            ],
                            selectedId: explore.tab.id,
                            onSelected: _pick,
                          ),
                        if (main.isEmpty && genres.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 40),
                            child: Center(
                              child: Text(
                                tr('没有找到这个分类'),
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
