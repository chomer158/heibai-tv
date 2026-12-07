import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_language.dart';
import '../../home_ads.dart';
import '../../local_store.dart';
import '../../models.dart';
import '../../source_catalog.dart';
import '../app_scope.dart';
import '../detail/detail_page.dart';
import '../explore/ad_carousel.dart';
import '../explore/home_sections.dart';
import '../shell/app_shell.dart';
import '../widgets/drama_tile.dart';
import '../widgets/group_card.dart';
import '../widgets/page_header.dart';

/// 首页：精选横幅 + 广告轮播 + 每日推荐 + 推荐列表。
///
/// 数据直接从站源目录拉，避免依赖「发现」页的加载状态；
/// 加载中给骨架、失败给重试、空目录给空状态，不再是一整页空白。
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.store});
  final LocalStore store;

  @override
  State<HomePage> createState() => HomePageState();
}

class HomePageState extends State<HomePage> with WidgetsBindingObserver {
  List<Drama> _items = const [];
  List<HomeAd> _ads = const [];
  bool _loading = true;
  String _error = '';
  Timer? _adsTimer;
  bool _adsLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _adsTimer = Timer.periodic(const Duration(seconds: 45), (_) => _loadAds());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_items.isEmpty && _loading) _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadAds();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _adsTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    unawaited(_loadAds());
    try {
      final repository = AppScope.of(context).repository;
      final id = widget.store.source;
      if (id.isEmpty) {
        if (!mounted) return;
        setState(() {
          _items = const [];
          _loading = false;
          _error = '';
        });
        return;
      }
      final site = SourceSite.byId(id);
      final catalog = SourceCatalog(repository, site);
      await catalog.loadCategories();
      final categories = catalog.categories;
      final tab = categories.isEmpty ? null : categories.first;
      if (tab == null) {
        if (!mounted) return;
        setState(() {
          _items = const [];
          _loading = false;
          _error = '';
        });
        return;
      }
      final page = await catalog.fetch(tab);
      if (!mounted) return;
      setState(() {
        _items = page.items;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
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

  void _open(Drama drama) => openPage<void>(
    context,
    (_) => DetailPage(store: widget.store, drama: drama),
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
    final colors = Theme.of(context).colorScheme;
    final banner = _items.take(6).toList();
    final picks = _items.skip(1).take(12).toList();
    final rest = _items.skip(1).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 28),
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
          if (_loading) _skeleton(),          if (!_loading && _error.isNotEmpty) _errorCard(context, colors),
          if (!_loading && _error.isEmpty && _items.isEmpty)
            _emptyCard(context, colors),
          if (!_loading && _items.isNotEmpty) ...[
            const SizedBox(height: 4),
            BannerCarousel(dramas: banner, onOpen: _open),
            if (_ads.isNotEmpty) ...[
              const SizedBox(height: 14),
              AdCarousel(ads: _ads, onOpen: _openAd),
            ],
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SectionHeader(title: tr('每日推荐')),
            ),
            const SizedBox(height: 10),
            DailyPicks(dramas: picks, onOpen: _open),
            const SizedBox(height: 22),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SectionHeader(title: tr('最近更新')),
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 900
                    ? 6
                    : constraints.maxWidth >= 600
                    ? 4
                    : 3;
                return GridView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: rest.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 18,
                    childAspectRatio: 0.60,
                  ),
                  itemBuilder: (context, index) => DramaTile(
                    drama: rest[index],
                    onTap: () => _open(rest[index]),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _skeleton() {
    final colors = Theme.of(context).colorScheme;
    Widget bar(double height, {double width = double.infinity, double radius = 12}) =>
        Container(
          height: height,
          width: width,
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(radius),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          bar(180, radius: 20),
          bar(18, width: 120),
          bar(14, width: 220),
          bar(120, radius: 18),
          bar(14, width: 160),
        ],
      ),
    );
  }

  Widget _errorCard(BuildContext context, ColorScheme colors) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
    child: Column(
      children: [
        Icon(Icons.cloud_off_rounded, size: 42, color: colors.onSurfaceVariant),
        const SizedBox(height: 12),
        Text(
          tr('首页没拉到内容'),
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: colors.onSurface,
          ),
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
        FilledButton(onPressed: _load, child: Text(tr('重试'))),
      ],
    ),
  );

  Widget _emptyCard(BuildContext context, ColorScheme colors) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
    child: Column(
      children: [
        Icon(Icons.movie_outlined, size: 42, color: colors.onSurfaceVariant),
        const SizedBox(height: 12),
        Text(
          tr('这个站源暂时没有内容'),
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          tr('到「发现」右上角换一个站源，或者点下面重试。'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        FilledButton(onPressed: _load, child: Text(tr('重试'))),
      ],
    ),
  );
}
