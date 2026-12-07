import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_language.dart';
import '../../explore_feed.dart';
import '../../home_ads.dart';
import '../../local_store.dart';
import '../../models.dart';
import '../app_scope.dart';
import '../detail/detail_page.dart';
import '../explore/ad_carousel.dart';
import '../explore/home_sections.dart';
import '../shell/app_shell.dart';
import '../widgets/group_card.dart';
import '../widgets/drama_tile.dart';
import '../widgets/page_header.dart';

/// 首页：广告轮播 + 精选横幅 + 每日推荐 + 推荐列表。
/// 广告每隔 45 秒、以及 App 回到前台时重新拉一次，保证后台改了能很快看到。
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.store});
  final LocalStore store;

  @override
  State<HomePage> createState() => HomePageState();
}

class HomePageState extends State<HomePage> with WidgetsBindingObserver {
  ExploreFeed? _feed;
  List<HomeAd> _ads = const [];
  Timer? _adsTimer;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _adsTimer = Timer.periodic(
      const Duration(seconds: 45),
      (_) => _loadAds(),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_feed == null) {
      _feed = ExploreFeed(AppScope.of(context).repository, widget.store)
        ..addListener(_changed);
      _feed!.refresh();
      _loadAds();
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _loadAds() async {
    if (_loading) return;
    _loading = true;
    final ads = await HomeAds.fetch();
    _loading = false;
    if (!mounted) return;
    setState(() => _ads = ads);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadAds();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _adsTimer?.cancel();
    _feed?.removeListener(_changed);
    _feed?.dispose();
    super.dispose();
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
    final feed = _feed;
    final items = feed?.items ?? const <Drama>[];
    final featured = feed?.featured;
    final banner = <Drama>[
      if (featured != null) featured,
      ...items.where((d) => d.id != featured?.id),
    ].take(6).toList();
    return RefreshIndicator(
      onRefresh: () async {
        await feed?.refresh();
        await _loadAds();
      },
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          PageHeader(
            title: tr('首页'),
            actions: [
              IconButton(
                tooltip: tr('刷新'),
                onPressed: () {
                  feed?.refresh();
                  _loadAds();
                },
                icon: const Icon(Icons.refresh_rounded),
              ),
              const SizedBox(width: 8),
            ],
          ),
          if (_ads.isNotEmpty) ...[
            const SizedBox(height: 4),
            AdCarousel(ads: _ads, onOpen: _openAd),
          ],
          if (banner.isNotEmpty) ...[
            const SizedBox(height: 12),
            BannerCarousel(dramas: banner, onOpen: _open),
          ],
          if (items.isNotEmpty) ...[
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SectionHeader(title: tr('每日推荐')),
            ),
            const SizedBox(height: 10),
            DailyPicks(dramas: items, onOpen: _open),
          ],
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SectionHeader(title: tr('推荐给你')),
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
                itemCount: items.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 16,
                  childAspectRatio: 0.62,
                ),
                itemBuilder: (context, index) => DramaTile(
                  drama: items[index],
                  onTap: () => _open(items[index]),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
