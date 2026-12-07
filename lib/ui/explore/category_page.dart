import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../explore_feed.dart';
import '../../models.dart';
import '../app_scope.dart';
import '../widgets/glass.dart';

/// 分类页：像鹿谷的「版块」那样，把分类铺成一张张卡片。
///
/// 原来是个弹层，一屏塞几十个小胶囊，看着糊成一片；
/// 现在改成独立页，站源分类按卡片网格排，题材单独一段。
class CategoryPage extends StatefulWidget {
  const CategoryPage({super.key, required this.explore});
  final ExploreFeed explore;

  @override
  State<CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends State<CategoryPage> {
  final _search = TextEditingController();
  String _query = '';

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
    final columns = switch (form) {
      FormFactor.phone => 3,
      FormFactor.pad || FormFactor.window => 5,
      FormFactor.television => 6,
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
                              ?.copyWith(fontSize: 24, fontWeight: FontWeight.w800),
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
                    padding: EdgeInsets.fromLTRB(inset, 20, inset, 28),
                    children: [
                      _SectionTitle(
                        title: tr('站源分类'),
                        subtitle: tr('{0} 个', [main.length]),
                      ),
                      const SizedBox(height: 12),
                      _CategoryGrid(
                        tabs: main,
                        selectedId: explore.tab.id,
                        labelOf: labelOf,
                        columns: columns,
                        onPick: _pick,
                      ),
                      if (genres.isNotEmpty) ...[
                        const SizedBox(height: 26),
                        _SectionTitle(
                          title: tr('题材'),
                          subtitle: tr('{0} 个', [genres.length]),
                        ),
                        const SizedBox(height: 12),
                        _CategoryGrid(
                          tabs: genres,
                          selectedId: explore.tab.id,
                          labelOf: (tab) => tab.name,
                          columns: columns,
                          onPick: _pick,
                        ),
                      ],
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

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.subtitle});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(width: 8),
        Text(
          subtitle,
          style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _CategoryGrid extends StatelessWidget {
  const _CategoryGrid({
    required this.tabs,
    required this.selectedId,
    required this.labelOf,
    required this.columns,
    required this.onPick,
  });

  final List<CatalogCategory> tabs;
  final String selectedId;
  final String Function(CatalogCategory) labelOf;
  final int columns;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      itemCount: tabs.length,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        mainAxisExtent: 50,
      ),
      itemBuilder: (context, index) {
        final tab = tabs[index];
        final selected = tab.id == selectedId;
        return Material(
          color: selected
              ? colors.primary.withValues(alpha: 0.16)
              : colors.surfaceContainerHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: selected
                  ? colors.primary.withValues(alpha: 0.75)
                  : Colors.transparent,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onPick(tab.id),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  labelOf(tab),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? colors.primary : colors.onSurface,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
