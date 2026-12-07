import 'dart:async';

import 'package:flutter/material.dart';

import '../../app_language.dart';
import '../../home_ads.dart';

/// 首页最上面的广告轮播：后台「首页广告」里配的图。
class AdCarousel extends StatefulWidget {
  const AdCarousel({super.key, required this.ads, required this.onOpen});

  final List<HomeAd> ads;
  final void Function(HomeAd) onOpen;

  @override
  State<AdCarousel> createState() => _AdCarouselState();
}

class _AdCarouselState extends State<AdCarousel> {
  final _controller = PageController(viewportFraction: 0.92);
  Timer? _timer;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    if (widget.ads.length > 1) {
      _timer = Timer.periodic(const Duration(seconds: 5), (_) {
        if (!mounted || !_controller.hasClients) return;
        final next = (_index + 1) % widget.ads.length;
        _controller.animateToPage(
          next,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
        );
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 200,
      child: Stack(
        children: [
          PageView.builder(
            controller: _controller,
            itemCount: widget.ads.length,
            onPageChanged: (value) => setState(() => _index = value),
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: _AdCard(
                ad: widget.ads[index],
                onTap: () => widget.onOpen(widget.ads[index]),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 10,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < widget.ads.length; i++)
                  Container(
                    width: i == _index ? 14 : 6,
                    height: 6,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      color: i == _index
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AdCard extends StatelessWidget {
  const _AdCard({required this.ad, required this.onTap});

  final HomeAd ad;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (ad.image.isNotEmpty)
            Image.network(
              ad.image,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) => ColoredBox(
                color: colors.surfaceContainerHighest,
                child: Center(
                  child: Text(
                    ad.title,
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ),
              ),
            )
          else
            ColoredBox(color: colors.surfaceContainerHighest),
          Positioned.fill(
            child: Material(
              color: Colors.transparent,
              child: InkWell(onTap: onTap),
            ),
          ),
        ],
      ),
    );
  }
}
