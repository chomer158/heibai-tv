import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_language.dart';
import '../../home_ads.dart';
import '../../local_store.dart';
import '../../models.dart';
import '../../proxy_core.dart';
import '../../source_catalog.dart';
import '../../startup_flow.dart';
import '../app_scope.dart';
import '../detail/detail_page.dart';
import '../explore/ad_carousel.dart';
import '../shell/app_shell.dart';
import '../widgets/cover_image.dart';
import '../widgets/drama_tile.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/page_header.dart';

/// 首页：流媒体应用的常见排版——大图 Hero + 横向内容轨。
///
/// 参考 Netflix / Disney+ 一类播放器 App 的信息结构：
/// 顶部一张主推（16:9 大图 + 标题 + 播放按钮），下面按主题分轨横滑；
/// 不做一整页三列网格，竖滑只负责切换「轨」，横滑才是浏览。
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.store, this.startup});
  final LocalStore store;

  /// 首页第一次加载的进度交给启动页显示；之后刷新不再走它。
  final StartupFlow? startup;

  @override
  State<HomePage> createState() => HomePageState();
}

class HomePageState extends State<HomePage> with WidgetsBindingObserver {
  List<Drama> _items = const [];
  List<HomeAd> _ads = const [];
  List<CatalogCategory> _categories = const [];
  String _categoryId = '';
  bool _loading = true;
  String _error = '';
  Timer? _adsTimer;
  bool _adsLoading = false;
  final PageController _heroController = PageController();
  Timer? _heroTimer;
  int _heroIndex = 0;
  int _heroCount = 0;
  Future<void>? _activeLoad;
  int _loadEpoch = 0;
  bool _firstLoad = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _adsTimer = Timer.periodic(const Duration(seconds: 45), (_) => _loadAds());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_items.isEmpty && _activeLoad == null) unawaited(_load());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadAds();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _adsTimer?.cancel();
    _heroTimer?.cancel();
    _heroController.dispose();
    super.dispose();
  }

  /// 主推位三条轮换：进入页面就开始转，回到前台也继续。
  void _syncHeroTimer(int count) {
    if (count == _heroCount) return;
    _heroCount = count;
    _heroTimer?.cancel();
    if (count < 2) return;
    _heroTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || !_heroController.hasClients) return;
      final next = (_heroIndex + 1) % count;
      _heroController.animateToPage(
        next,
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _startupStatus(String message) {
    if (_firstLoad) widget.startup?.status(message);
  }

  void _finishStartup({bool failed = false}) {
    if (!_firstLoad) return;
    _firstLoad = false;
    widget.startup?.finish(failed: failed);
  }

  Future<void> _load() {
    final running = _activeLoad;
    if (running != null) return running;
    final future = _runLoad();
    _activeLoad = future;
    unawaited(
      future.whenComplete(() {
        if (identical(_activeLoad, future)) _activeLoad = null;
      }),
    );
    return future;
  }

  Future<void> _runLoad() async {
    // 让出当前这一帧：didChangeDependencies 里会调 _load，
    // 这时直接通知启动页会碰到「build 期间 markNeedsBuild」。
    await Future<void>.delayed(Duration.zero);
    final epoch = ++_loadEpoch;
    _startupStatus(tr('正在连接站源…'));
    if (_items.isEmpty) {
      setState(() {
        _loading = true;
        _error = '';
      });
    } else {
      setState(() => _error = '');
    }
    unawaited(_loadAds());
    try {
      final repository = AppScope.of(context).repository;
      final id = widget.store.source;
      if (id.isEmpty) {
        if (!mounted || epoch != _loadEpoch) return;
        setState(() {
          _items = const [];
          _categories = const [];
          _loading = false;
          _error = '';
        });
        _finishStartup();
        return;
      }
      final catalog = SourceCatalog(
        repository,
        SourceSite.byId(id),
        consumer: 'home',
      );
      // 订阅开着的话，等内置内核监听好再请求；否则首页头几次会白失败。
      await ProxyCore.instance.ready;
      final result = await _withRetry(
        () async {
          await catalog.loadCategories();
          final categories = catalog.categories;
          final tab = categories.isEmpty ? null : categories.first;
          if (tab == null) return const _HomeSnapshot.empty();
          if (_items.isEmpty) {
            try {
              // 先拿上次缓存的内容把首屏填上，再慢慢刷新。
              final cached = await catalog.cached(tab);
              if (cached.items.isNotEmpty && mounted && epoch == _loadEpoch) {
                setState(() {
                  _items = cached.items;
                  _categories = categories;
                  _categoryId = tab.id;
                  _loading = false;
                });
                _finishStartup();
              }
            } catch (_) {}
          }
          _startupStatus(tr('正在拉取首页内容…'));
          final page = await catalog.fetch(tab);
          return _HomeSnapshot(categories: categories, tab: tab, page: page);
        },
        live: () => epoch == _loadEpoch,
      );
      if (!mounted || epoch != _loadEpoch) return;
      final tab = result.tab;
      setState(() {
        _loading = false;
        _error = '';
        _categories = result.categories;
        if (tab == null) {
          _items = const [];
        } else {
          _categoryId = tab.id;
          _items = result.page?.items ?? const [];
        }
      });
      _finishStartup();
    } catch (error) {
      if (!mounted || epoch != _loadEpoch) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
      _finishStartup(failed: true);
    }
  }

  /// 首屏常见的是「站源刚起来/请求被打断」这类一次性的失败，
  /// 连着重试两次就能自己恢复，不用让人手动点刷新。
  Future<T> _withRetry<T>(
    Future<T> Function() action, {
    bool Function()? live,
  }) async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await action();
      } catch (error) {
        if (attempt >= 3 || !_retryable(error)) rethrow;
        // 已经被更新的一次加载顶掉了，就别再重试把新的又取消掉。
        if (live != null && !live()) rethrow;
        _startupStatus(tr('网络有点慢，再试一次…'));
        await Future<void>.delayed(Duration(milliseconds: 400 * attempt));
      }
    }
  }

  bool _retryable(Object error) {
    final text = '$error'.toLowerCase();
    return text.contains('canceled') ||
        text.contains('cancelled') ||
        text.contains('超时') ||
        text.contains('timeout') ||
        text.contains('socket') ||
        text.contains('network') ||
        text.contains('connection') ||
        text.contains('网络') ||
        text.contains('连不上') ||
        text.contains('暂时') ||
        text.contains('请重试');
  }

  Future<void> _selectCategory(CatalogCategory tab) async {
    if (tab.id == _categoryId) return;
    final epoch = ++_loadEpoch;
    setState(() {
      _categoryId = tab.id;
      _loading = true;
      _error = '';
    });
    try {
      final repository = AppScope.of(context).repository;
      final catalog = SourceCatalog(
        repository,
        SourceSite.byId(widget.store.source),
        consumer: 'home',
      );
      final page = await _withRetry(
        () => catalog.fetch(tab),
        live: () => epoch == _loadEpoch,
      );
      if (!mounted || epoch != _loadEpoch) return;
      setState(() {
        _items = page.items;
        _loading = false;
        _error = '';
      });
    } catch (error) {
      if (!mounted || epoch != _loadEpoch) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<void> _loadAds() async {
    if (_adsLoading) return;
    _adsLoading = true;
    final ads = await HomeAds.fetch();
    _adsLoading = false;
    if (!mounted) return;
    setState(() => _ads = ads);
  }

  void _open(Drama drama, {bool autoplay = false}) => openPage<void>(
    context,
    (_) => DetailPage(store: widget.store, drama: drama, autoplay: autoplay),
  );

  Future<void> _openAd(HomeAd ad) async {
    HomeAds.click(ad.id);
    if (ad.link.isEmpty) return;
    final uri = Uri.tryParse(ad.link);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final heroes = _items.take(3).toList();
    final picks = _items.skip(heroes.length).take(10).toList();
    final latest = _items.skip(heroes.length + picks.length).take(24).toList();
    _syncHeroTimer(heroes.length);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + 4,
          bottom: 96,
        ),
        children: [
          PageHeader(
            title: tr('首页'),
            actions: [
              IconButton(
                tooltip: tr('刷新'),
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded),
              ),
              const SizedBox(width: 8),
            ],
          ),
          if (_loading && _items.isEmpty) _skeleton(context),
          if (!_loading && _items.isEmpty && _error.isNotEmpty)
            _errorCard(context),
          if (!_loading && _items.isEmpty && _error.isEmpty)
            _emptyCard(context),
          if (_items.isNotEmpty) ...[
            if (_loading) _refreshLine(context),
            if (_error.isNotEmpty) _staleNotice(context),
            // 吃瓜源（每日大赛）走「一条一条往下」的列表排版，别的源保持原样。
            if (widget.store.source == 'wmeirida1') ...[
              if (_categories.length > 1) ...[
                const SizedBox(height: 14),
                _categoryChipsWrap(context),
              ],
              if (_ads.isNotEmpty) ...[
                const SizedBox(height: 16),
                AdCarousel(ads: _ads, onOpen: _openAd),
              ],
              const SizedBox(height: 10),
              for (final drama in _items) _rowItem(context, drama),
            ] else ...[
              if (heroes.isNotEmpty) _hero(context, heroes),
              if (_categories.length > 1) ...[
                const SizedBox(height: 14),
                _categoryChips(context),
              ],
              if (_ads.isNotEmpty) ...[
                const SizedBox(height: 16),
                AdCarousel(ads: _ads, onOpen: _openAd),
              ],
              if (picks.isNotEmpty) ...[
                const SizedBox(height: 20),
                _rail(context, tr('每日推荐'), picks, first: true),
              ],
              if (latest.isNotEmpty) ...[
                const SizedBox(height: 22),
                _rail(context, tr('每日更新'), latest),
              ],
            ],
          ],
        ],
      ),
    );
  }

  Widget _categoryChips(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: _categories.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final tab = _categories[index];
          final selected = tab.id == _categoryId;
          return GestureDetector(
            onTap: () => _selectCategory(tab),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                color: selected
                    ? colors.primary
                    : colors.surfaceContainerHighest.withValues(alpha: 0.55),
                border: Border.all(
                  color: selected
                      ? colors.primary
                      : colors.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              child: Text(
                tab.name,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? colors.onPrimary : colors.onSurfaceVariant,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// 吃瓜源用的分类：换行铺开，不做横滑。
  Widget _categoryChipsWrap(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final tab in _categories)
            GestureDetector(
              onTap: () => _selectCategory(tab),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  color: tab.id == _categoryId
                      ? colors.primary
                      : colors.surfaceContainerHighest.withValues(alpha: 0.55),
                  border: Border.all(
                    color: tab.id == _categoryId
                        ? colors.primary
                        : colors.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
                child: Text(
                  tab.name,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: tab.id == _categoryId
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: tab.id == _categoryId
                        ? colors.onPrimary
                        : colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 吃瓜源的一条：左边封面、右边标题和信息，一条一条往下排。
  Widget _rowItem(BuildContext context, Drama drama) {
    final colors = Theme.of(context).colorScheme;
    final info = [
      if (drama.episodes > 0) tr('共 {0} 集', [drama.episodes]),
      if (drama.badge.isNotEmpty) drama.badge,
      if (drama.category.isNotEmpty) drama.category,
    ].where((text) => text.isNotEmpty).join(' · ');
    return InkWell(
      onTap: () => _open(drama),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 7, 10, 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 132,
              height: 74,
              child: DramaCover(drama: drama, radius: 10, details: false),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      drama.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      info,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: colors.onSurfaceVariant.withValues(alpha: 0.45),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hero(BuildContext context, List<Drama> dramas) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(
            fit: StackFit.expand,
            children: [
              PageView.builder(
                controller: _heroController,
                itemCount: dramas.length,
                onPageChanged: (index) => setState(() => _heroIndex = index),
                itemBuilder: (context, index) => _heroSlide(context, dramas[index]),
              ),
              if (dramas.length > 1)
                Positioned(
                  right: 14,
                  top: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${_heroIndex + 1}/${dramas.length}',
                      style: const TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                  ),
                ),
              if (dramas.length > 1)
                Positioned(
                  left: 18,
                  bottom: 9,
                  child: Row(
                    children: [
                      for (var i = 0; i < dramas.length; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          margin: const EdgeInsets.only(right: 5),
                          width: i == _heroIndex ? 16 : 6,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(
                              alpha: i == _heroIndex ? 0.95 : 0.4,
                            ),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _heroSlide(BuildContext context, Drama drama) {
    final colors = Theme.of(context).colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!DramaCover.imagesDisabled && drama.id.isNotEmpty)
          CoverImage(
            key: ValueKey('hero-${drama.id}-${drama.cover}'),
            drama: drama,
            repository: AppScope.of(context).repository,
            retryable: false,
            placeholder: Container(color: colors.surfaceContainerHighest),
          )
        else
          Container(color: colors.surfaceContainerHighest),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Color(0xF2000000)],
              stops: [0.45, 1],
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 26,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                drama.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                drama.category.isEmpty
                    ? tr('今日主推')
                    : '${drama.category} · ${tr('今日主推')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, color: Colors.white70),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  LiquidGlassButton(
                    primary: true,
                    onPressed: () => _open(drama, autoplay: true),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.play_arrow_rounded, size: 20),
                        const SizedBox(width: 4),
                        Text(tr('播放')),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  LiquidGlassButton(
                    onPressed: () => _open(drama),
                    child: Text(tr('详情')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _rail(
    BuildContext context,
    String title,
    List<Drama> dramas, {
    bool first = false,
  }) {
    final screen = MediaQuery.sizeOf(context).width;
    final cardWidth = screen >= 900 ? 150.0 : screen >= 600 ? 132.0 : 112.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Container(
                width: 3,
                height: 14,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Theme.of(context).colorScheme.primary,
                      Theme.of(context).colorScheme.primary.withValues(alpha: 0.2),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                title,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: cardWidth * 1.95,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: dramas.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) => SizedBox(
              width: cardWidth,
              child: DramaTile(
                drama: dramas[index],
                onTap: () => _open(dramas[index]),
                subtitle: first && index < 3 ? tr('新') : null,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _skeleton(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget block(double height, {double? width, double radius = 14}) => Container(
      height: height,
      width: width,
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          block(190, radius: 22),
          block(16, width: 120),
          Row(
            children: [
              for (var i = 0; i < 3; i++) ...[
                Expanded(child: block(170, radius: 14)),
                if (i < 2) const SizedBox(width: 10),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _refreshLine(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: LinearProgressIndicator(
          minHeight: 2,
          backgroundColor: colors.surfaceContainerHighest.withValues(alpha: 0.4),
        ),
      ),
    );
  }

  Widget _staleNotice(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(
              Icons.wifi_off_rounded,
              size: 16,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                tr('没刷新成功，先看上次的内容'),
                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
              ),
            ),
            TextButton(
              onPressed: _load,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(tr('重试')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorCard(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
      child: Column(
        children: [
          Icon(Icons.cloud_off_rounded, size: 42, color: colors.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(
            tr('首页没拉到内容'),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            _error,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          LiquidGlassButton(primary: true, onPressed: _load, child: Text(tr('重试'))),
        ],
      ),
    );
  }

  Widget _emptyCard(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
      child: Column(
        children: [
          Icon(Icons.movie_outlined, size: 42, color: colors.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(
            tr('这个站源暂时没有内容'),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            tr('到「发现」右上角换一个站源，或者点下面重试。'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          LiquidGlassButton(primary: true, onPressed: _load, child: Text(tr('重试'))),
        ],
      ),
    );
  }
}

class _HomeSnapshot {
  const _HomeSnapshot({
    required this.categories,
    required this.tab,
    required this.page,
  });

  const _HomeSnapshot.empty()
    : categories = const [],
      tab = null,
      page = null;

  final List<CatalogCategory> categories;
  final CatalogCategory? tab;
  final CatalogPage? page;
}
