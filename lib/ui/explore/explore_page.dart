import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../age_filters.dart';
import '../../app_language.dart';
import '../../content_translation.dart';
import '../../drama_feed.dart';
import '../../explore_feed.dart';
import '../../local_store.dart';
import '../../models.dart';
import '../../source_categories.dart';
import '../app_scope.dart';
import '../cover_blur.dart';
import '../shell/app_shell.dart';
import '../theme/motion.dart';
import '../detail/detail_page.dart';
import '../widgets/age_time_sheet.dart';
import '../widgets/agedm_week_card.dart';
import '../widgets/bar_button.dart';
import '../widgets/category_tabs.dart';
import '../widgets/choice_panel.dart';
import '../widgets/drama_grid.dart';
import '../widgets/facet_row.dart';
import '../widgets/follow_button.dart';
import '../widgets/motion/motion_widgets.dart';
import '../widgets/page_header.dart';
import '../widgets/pull_refresh.dart';
import '../widgets/source_bar.dart';
import '../widgets/status_view.dart';
import 'category_page.dart';
import 'ad_carousel.dart';
import 'age_filter_sheet.dart';
import 'explore_hero.dart';
import 'home_sections.dart';
import 'source_actions.dart';
import '../search/ai_search_page.dart';

class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key, required this.store});
  final LocalStore store;

  @override
  State<ExplorePage> createState() => ExplorePageState();
}

class ExplorePageState extends State<ExplorePage> {
  ExploreFeed? _explore;
  final _scroll = ScrollController();
  final _search = TextEditingController();
  final _tabsKey = GlobalKey();

  /// 分类栏里的「年份 · 季度」入口：不是真实分类，点了先弹时间面板。
  static const _ageTimeTabId = 'agef::time';
  static const _ageFilterTabId = 'agef::filter';
  final _refreshKey = GlobalKey<PullRefreshState>();
  final _pages = <String, _CategoryPageState>{};
  PageController? _pager;
  String? _pagerSource;
  int? _pagerTarget;
  bool _paged = false;
  bool _dragging = false;
  String _shown = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _explore ??= ExploreFeed(AppScope.of(context).repository, widget.store);
  }

  @override
  void dispose() {
    _explore?.dispose();
    _pager?.dispose();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  ScrollController? get _activeScroll =>
      _paged ? _pages[_explore?.tab.id]?.scroll : _scroll;

  GlobalKey<PullRefreshState>? get _activeRefresh =>
      _paged ? _pages[_explore?.tab.id]?.refresh : _refreshKey;

  Future<void> refresh() async {
    final scroll = _activeScroll;
    if (scroll != null && scroll.hasClients) scroll.jumpTo(0);
    await _explore?.refresh();
  }

  void reselect() {
    final scroll = _activeScroll;
    if (scroll == null || !scroll.hasClients) return;
    if (scroll.offset <= 0) {
      unawaited(_activeRefresh?.currentState?.show());
      return;
    }
    unawaited(
      scroll.animateTo(
        0,
        duration: Motion.of(context, Motion.long),
        curve: Motion.enter,
      ),
    );
  }

  void _selectTab(String id) {
    if (id == _ageTimeTabId) {
      unawaited(_pickAgeTime());
      return;
    }
    if (id == _ageFilterTabId) {
      unawaited(_pickAgeFilter());
      return;
    }
    if (id != _explore!.tab.id) {
      _explore!.select(id);
      return;
    }
    final scroll = _activeScroll;
    if (scroll == null || !scroll.hasClients || scroll.offset <= 0) return;
    unawaited(
      scroll.animateTo(
        0,
        duration: Motion.of(context, Motion.long),
        curve: Motion.enter,
      ),
    );
  }

  bool _supportsAgeTime(ExploreFeed explore) {
    final id = explore.source?.id ?? '';
    return id == 'agedm' || id == 'agedm2';
  }

  /// 「年份 · 季度」：先选年、再选季，选完按 AGE 的 /catalog/ 地址段拉那一季。
  Future<void> _pickAgeTime() async {
    final explore = _explore;
    if (explore == null) return;
    final tabId = explore.tab.id;
    final current = tabId.startsWith('agef:')
        ? parseAgeFilterSlug(tabId.substring(5))
        : const <String, String>{};
    final picked = await showAgeTimeSheet(context, current: current);
    if (picked == null || !mounted) return;
    explore.applyAgeFilter(
      buildAgeFilterSlug(picked),
      ageTimeFilterLabel(picked),
    );
  }

  /// AGE 官网那种整屏筛选：选完按 agef 地址拉那一版。
  Future<void> _pickAgeFilter() async {
    final explore = _explore;
    if (explore == null) return;
    final tabId = explore.tab.id;
    final current = tabId.startsWith('agef:')
        ? parseAgeFilterSlug(tabId.substring(5))
        : const <String, String>{};
    final picked = await showAgeFilterSheet(context, current: current);
    if (picked == null || !mounted) return;
    explore.applyAgeFilter(
      buildAgeFilterSlug(picked),
      ageFilterSummary(picked),
    );
  }

  void _open(Drama drama, {bool autoplay = false}) => openPage<void>(
    context,
    (_) => DetailPage(store: widget.store, drama: drama, autoplay: autoplay),
  );

  String _tabName(CatalogCategory tab) =>
      tab.id == CatalogCategory.all.id || tab.id == recommendTab.id
      ? tr(tab.name)
      : tab.name;

  String? _tabTranslation(CatalogCategory tab) =>
      contentTranslation.active.value
      ? contentTranslation.lookup(_tabName(tab))
      : null;

  String _tabLabel(CatalogCategory tab) {
    final name = _tabName(tab);
    final english = _tabTranslation(tab);
    return english == null ? name : '$name · $english';
  }

  /// 全部分类：打开独立的分类页（像鹿谷的版块页），不再是糊成一团的弹层。
  Future<void> _pickCategory(BuildContext anchor) async {
    final explore = _explore!;
    await openPage<void>(context, (_) => CategoryPage(explore: explore));
  }

  void _searchSubmitted(SourceSite source, String query) {
    if (query.trim().isEmpty) return;
    _search.clear();
    openSearch(context, widget.store, source, query: query);
  }

  void _resetScroll(ExploreFeed explore, {required bool deferred}) {
    final source = '${explore.source?.id}|';
    final shown = '$source${explore.tab.id}';
    if (shown == _shown) return;
    final switched = _shown.startsWith(source);
    _shown = shown;
    if (deferred && switched) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _toTop());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_explore!, widget.store]),
    builder: (context, _) {
      final explore = _explore!;
      final source = explore.source;
      final form = AppScope.formFactorOf(context);
      final television = form == FormFactor.television;
      final desktop = form == FormFactor.window;
      _paged = _swipes(form);
      if (!_paged) _resetScroll(explore, deferred: false);
      if (source == null) {
        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                if (!television) PageHeader(title: tr('发现')),
                Expanded(
                  child: SourceSite.values.isEmpty
                      ? StatusView(
                          title: tr('还没有可用的来源'),
                          message: tr('稍等一下再打开看看。'),
                          icon: Icons.extension_off_rounded,
                        )
                      : StatusView(
                          title: tr('这个来源暂时连不上'),
                          message: tr('播放页会自己换线路、换来源再试；一直不行就是这部暂时没有能播的源。'),
                          icon: Icons.public_off_rounded,
                        ),
                ),
              ],
            ),
          ),
        );
      }
      final inset = switch (form) {
        FormFactor.phone => 16.0,
        FormFactor.pad || FormFactor.window => 24.0,
        FormFactor.television => televisionInset,
      };
      // 分类分两层：上面一行是站源自己的分类，下面一行小胶囊是题材。
      // 题材不再和站源分类挤在同一根横条里。
      final genreTabs = [
        for (final tab in explore.tabs)
          if (tab.id.startsWith('q:')) tab,
      ];
      final mainTabs = [
        for (final tab in explore.tabs)
          if (!tab.id.startsWith('q:')) tab,
      ];
      final onGenre = explore.tab.id.startsWith('q:');
      final tabs = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ListenableBuilder(
            listenable: Listenable.merge([
              contentTranslation.active,
              contentTranslation.revision,
            ]),
            builder: (context, _) => Padding(
              padding: EdgeInsets.symmetric(
                horizontal: form == FormFactor.phone ? 0 : inset,
              ),
              child: CategoryTabs<String>(
                key: _tabsKey,
                options: [
                  for (final tab in mainTabs)
                    ChoiceOption(tab.id, _tabLabel(tab)),
                  if (_supportsAgeTime(explore)) ...[
                    ChoiceOption(_ageTimeTabId, tr('年份·季度')),
                    ChoiceOption(_ageFilterTabId, tr('筛选')),
                  ],
                ],
                selected: onGenre
                    ? (mainTabs.isEmpty ? '' : mainTabs.first.id)
                    : explore.tab.id,
                pager: _paged ? _pagerFor(explore) : null,
                onSelected: _selectTab,
                onShowAll: _pickCategory,
              ),
            ),
          ),
          if (genreTabs.isNotEmpty)
            _GenreRow(
              tabs: genreTabs,
              selectedId: onGenre ? explore.tab.id : '',
              onSelected: _selectTab,
              inset: form == FormFactor.phone ? 12 : inset,
            ),
        ],
      );
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              if (!television)
                HideOnScroll(
                  alignment: Alignment.bottomCenter,
                  child: SourceBar(
                    source: source.name,
                    title: tr('发现'),
                    searchController: _search,
                    recentSearches: widget.store.recentSearches,
                    onForgetSearch: (query) => widget.store
                        .forgetSearch(query)
                        .catchError((Object _) {}),
                    onSwitchSource: widget.store.healthMode
                        ? null
                        : (anchor) => pickSource(anchor, widget.store),
                    onOpenSearch: () =>
                        openSearch(context, widget.store, source),
                    onSearchSubmitted: (query) =>
                        _searchSubmitted(source, query),
                    leading: [
                      if (widget.store.blurCoversButton)
                        if (CoverBlurScope.of(context) case final blur?)
                          BarButton(
                            icon: blur.mode != CoverBlur.off
                                ? Icons.visibility_off_rounded
                                : Icons.visibility_rounded,
                            tooltip: blur.mode != CoverBlur.off
                                ? tr('显示封面')
                                : tr('模糊封面'),
                            onPressed: blur.onToggle,
                          ),
                    ],
                    actions: [
                      BarButton(
                        icon: Icons.auto_awesome_rounded,
                        tooltip: tr('AI 搜索'),
                        onPressed: () => openPage<void>(
                          context,
                          (_) => AiSearchPage(store: widget.store),
                        ),
                      ),
                      if (desktop)
                        BarButton(
                          icon: Icons.refresh_rounded,
                          tooltip: tr('刷新'),
                          onPressed: explore.refresh,
                        ),
                    ],
                  ),
                ),
              if (!television || explore.feed!.items.isEmpty) tabs,
              Expanded(
                child: _paged
                    ? _pagerView(explore, inset, tabs)
                    : _content(
                        explore,
                        explore.tab,
                        explore.feed!,
                        inset,
                        television,
                        tabs,
                        _scroll,
                        _refreshKey,
                      ),
              ),
            ],
          ),
        ),
      );
    },
  );

  bool _swipes(FormFactor form) =>
      form == FormFactor.phone || form == FormFactor.pad;

  PageController _pagerFor(ExploreFeed explore) {
    final source = explore.source?.id;
    final pager = _pager;
    if (pager != null && source == _pagerSource) return pager;
    if (pager != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => pager.dispose());
    }
    _pagerSource = source;
    _pagerTarget = null;
    _dragging = false;
    final index = explore.tabs.indexWhere((tab) => tab.id == explore.tab.id);
    return _pager = PageController(initialPage: math.max(index, 0));
  }

  Widget _pagerView(ExploreFeed explore, double inset, Widget tabs) {
    final pager = _pagerFor(explore);
    final pages = explore.tabs;
    final index = pages.indexWhere((tab) => tab.id == explore.tab.id);
    if (index >= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow(index));
    }
    return NotificationListener<ScrollNotification>(
      onNotification: _pageScrolled,
      child: PageView.builder(
        key: ValueKey(explore.source?.id),
        controller: pager,
        itemCount: pages.length,
        itemBuilder: (context, index) {
          final tab = pages[index];
          return _CategoryPage(
            key: ValueKey(tab.id),
            id: tab.id,
            pages: _pages,
            builder: (context, page) {
              final feed = explore.feedOf(tab);
              final warm = page.warm ??= feed.items.isNotEmpty;
              return _content(
                explore,
                tab,
                feed,
                inset,
                false,
                tabs,
                page.scroll,
                page.refresh,
                fade: !warm,
              );
            },
          );
        },
      ),
    );
  }

  bool _pageScrolled(ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.horizontal) {
      return false;
    }
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _dragging = true;
      _pagerTarget = null;
    } else if (notification is ScrollEndNotification && _dragging) {
      _dragging = false;
      final explore = _explore!;
      final page = _pager?.page?.round();
      final pages = explore.tabs;
      if (page != null && page >= 0 && page < pages.length) {
        explore.select(pages[page].id);
      }
    }
    return false;
  }

  void _follow(int index) {
    final pager = _pager;
    if (!mounted || pager == null || !pager.hasClients || _dragging) return;
    final page = pager.page;
    if (page == null || _pagerTarget == index) return;
    if ((page - index).abs() < .01) return;
    final from = page.round();
    if ((index - from).abs() > 1) {
      pager.jumpToPage(index > from ? index - 1 : index + 1);
    }
    _pagerTarget = index;
    unawaited(
      pager
          .animateToPage(
            index,
            duration: Motion.of(context, Motion.long),
            curve: Motion.standard,
          )
          .whenComplete(() {
            if (_pagerTarget == index) _pagerTarget = null;
          }),
    );
  }

  void _toTop() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Widget _content(
    ExploreFeed explore,
    CatalogCategory tab,
    DramaFeed feed,
    double inset,
    bool television,
    Widget tabs,
    ScrollController scroll,
    GlobalKey<PullRefreshState> refreshKey, {
    bool fade = true,
  }) {
    final hero = _hero(explore, tab);
    final items = explore.itemsIn(tab);
    if (feed.items.isEmpty) {
      return FadeSwitcher(child: _status(feed, inset));
    }
    final phone = AppScope.formFactorOf(context) == FormFactor.phone;
    final desktop = AppScope.formFactorOf(context) == FormFactor.window;
    return FadeIn(
      enabled: fade,
      child: _grid(
        explore,
        tab,
        feed,
        hero,
        items,
        inset,
        television,
        tabs,
        phone,
        desktop,
        scroll,
        refreshKey,
      ),
    );
  }

  Widget _status(DramaFeed feed, double inset) {
    if (feed.loading) {
      final desktop = AppScope.formFactorOf(context) == FormFactor.window;
      return DramaGridSkeleton(
        key: const ValueKey('loading'),
        padding: EdgeInsets.fromLTRB(inset, desktop ? 20 : 16, inset, 0),
      );
    }
    if (feed.error.isNotEmpty) {
      return StatusView(
        key: const ValueKey('error'),
        title: tr('暂时无法加载'),
        message: feed.error,
        icon: Icons.cloud_off_rounded,
        action: tr('重试'),
        onAction: () => feed.reload(force: true),
      );
    }
    return StatusView(
      key: const ValueKey('empty'),
      title: tr('这里还没有剧'),
      message: tr('换一个分类看看'),
      icon: Icons.inbox_outlined,
      action: tr('刷新'),
      onAction: () => feed.reload(force: true),
    );
  }

  Widget _grid(
    ExploreFeed explore,
    CatalogCategory tab,
    DramaFeed feed,
    Widget? hero,
    List<Drama> items,
    double inset,
    bool television,
    Widget tabs,
    bool phone,
    bool desktop,
    ScrollController controller,
    GlobalKey<PullRefreshState> refreshKey,
  ) {
    final heroSection = hero == null
        ? const SizedBox(key: ValueKey('none'), width: double.infinity)
        : Padding(
            key: hero.key,
            padding: EdgeInsets.fromLTRB(inset, phone ? 12 : 16, inset, 0),
            child: hero,
          );
    final picks = _dailyPicks(feed.items);
    // 分类页/筛选结果页只放结果本身：每日推荐、每周放送这些「首页推荐位」
    // 只在站源的首页（全部 / 推荐）露出，跟 GitHub 上那些浏览页的做法一致——
    // 筛选结果页 = 筛选条 + 结果网格，不塞别的模块。
    final primaryTab =
        tab.id == CatalogCategory.all.id || tab.id == recommendTab.id;
    // 吃瓜源用一条一条的列表排版，别的源保持网格。
    final gossip = isFeedSource(explore.source?.id);
    return LayoutBuilder(
      builder: (context, constraints) {
        final scroll = CustomScrollView(
          controller: controller,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (television)
              SliverPadding(
                padding: const EdgeInsets.only(top: 8),
                sliver: SliverToBoxAdapter(child: tabs),
              ),
            SliverToBoxAdapter(
              child: television
                  ? heroSection
                  : AnimatedSize(
                      key: ValueKey(tab.id),
                      duration: Motion.of(context, Motion.long),
                      curve: Motion.enter,
                      alignment: Alignment.topCenter,
                      clipBehavior: Clip.none,
                      child: FadeSwitcher(
                        alignment: Alignment.topCenter,
                        child: heroSection,
                      ),
                    ),
            ),
            if (picks.isNotEmpty && !gossip && primaryTab)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    inset,
                    phone ? 16 : 20,
                    inset,
                    0,
                  ),
                  child: DailyPicks(
                    key: ValueKey(('picks', tab.id)),
                    dramas: picks,
                    onOpen: _open,
                  ),
                ),
              ),
            if (explore.source?.group == 'anime' && primaryTab)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    inset,
                    phone ? 18 : 22,
                    inset,
                    0,
                  ),
                  child: AgedmWeekCard(
                    source: explore.source!.id,
                    onOpen: _open,
                  ),
                ),
              ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(inset, desktop ? 20 : 16, inset, 0),
              sliver: gossip
                  ? DramaSliverList(
                      items: items,
                      inset: inset,
                      watchedOf: (drama) =>
                          widget.store.watched(drama.id) != null,
                      onOpen: _open,
                    )
                  : DramaSliverGrid(
                      width: constraints.maxWidth - inset * 2,
                      items: items,
                      rankOf: (drama) => explore.rankIn(tab, drama),
                      watchedOf: (drama) =>
                          widget.store.watched(drama.id) != null,
                      autofocus:
                          television &&
                          hero == null &&
                          ShellForeground.of(context),
                      showScore: tab.id != recommendTab.id,
                      exploreBlur: true,
                      onOpen: _open,
                      onMore: (drama) =>
                          quickFollow(context, widget.store, drama),
                    ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                inset,
                8,
                inset,
                television ? 27 : 96,
              ),
              sliver: SliverToBoxAdapter(child: FeedFooter(feed: feed)),
            ),
          ],
        );
        return Stack(
          children: [
            AutoLoadMore(
              feed: feed,
              child: television
                  ? scroll
                  : PullRefresh(
                      key: refreshKey,
                      onRefresh: explore.refresh,
                      child: scroll,
                    ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  excluding: !feed.loading,
                  child: AnimatedOpacity(
                    opacity: feed.loading ? 1 : 0,
                    duration: Motion.of(context, Motion.medium),
                    curve: Motion.standard,
                    child: TickerMode(
                      enabled: feed.loading,
                      child: const LinearProgressIndicator(minHeight: 2),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget? _hero(ExploreFeed explore, CatalogCategory tab) {
    if (explore.resumeIn(tab) case final entry?) {
      final drama = entry.drama;
      final total = drama.episodes;
      final next = entry.finished && entry.episode < total
          ? entry.episode + 1
          : entry.episode;
      return ExploreHero(
        key: ValueKey(('resume', drama.id)),
        drama: drama,
        kicker: tr('继续观看'),
        meta: total > 0
            ? tr('看到第 {0} 集 · 共 {1} 集', [entry.episode, total])
            : tr('看到第 {0} 集', [entry.episode]),
        progress: total > 0 ? entry.episode / total : null,
        action: tr('继续第 {0} 集', [next]),
        onPlay: () => _open(drama, autoplay: true),
        onDetail: () => _open(drama),
      );
    }
    if (explore.featuredIn(tab) case final featured?) {
      final rest = explore.itemsIn(tab);
      final dramas = [featured, ...rest.take(4)];
      return BannerCarousel(
        key: ValueKey(('banner', tab.id, dramas.map((d) => d.id).join(','))),
        dramas: dramas,
        onOpen: _open,
      );
    }
    return null;
  }

  /// 每天稳定换一批：同一天内顺序固定，过了零点换一批。
  List<Drama> _dailyPicks(List<Drama> items) {
    if (items.isEmpty) return const [];
    final now = DateTime.now();
    final day = now.year * 1000 + now.month * 40 + now.day;
    final sorted = [...items]
      ..sort((a, b) {
        final ka = (a.id.hashCode ^ day) & 0x7fffffff;
        final kb = (b.id.hashCode ^ day) & 0x7fffffff;
        return ka.compareTo(kb);
      });
    return sorted.take(6).toList();
  }
}

class _CategoryPage extends StatefulWidget {
  const _CategoryPage({
    super.key,
    required this.id,
    required this.pages,
    required this.builder,
  });
  final String id;
  final Map<String, _CategoryPageState> pages;
  final Widget Function(BuildContext context, _CategoryPageState page) builder;

  @override
  State<_CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends State<_CategoryPage> {
  final scroll = ScrollController();
  final refresh = GlobalKey<PullRefreshState>();
  bool? warm;

  @override
  void initState() {
    super.initState();
    widget.pages[widget.id] = this;
  }

  @override
  void dispose() {
    if (identical(widget.pages[widget.id], this)) {
      widget.pages.remove(widget.id);
    }
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, this);
}

/// 题材筛选项：左侧「题材」标签块，右侧选项自动换行铺开，不再横向滚动。
class _GenreRow extends StatelessWidget {
  const _GenreRow({
    required this.tabs,
    required this.selectedId,
    required this.onSelected,
    required this.inset,
  });
  final List<CatalogCategory> tabs;
  final String selectedId;
  final ValueChanged<String> onSelected;
  final double inset;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 2, inset, 2),
      child: FacetRow(
        label: tr('题材'),
        options: [for (final tab in tabs) FacetOption(tab.id, tab.name)],
        selectedId: selectedId,
        onSelected: onSelected,
      ),
    );
  }
}
