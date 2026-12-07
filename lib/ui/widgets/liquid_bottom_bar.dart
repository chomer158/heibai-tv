import 'dart:ui';

import 'package:flutter/material.dart';

import 'focus_ring.dart';
import 'glass.dart';

/// 液态玻璃底栏（动态版）。
///
/// 比 [GlassBottomBar] 多了两处「会动」的地方：
/// 1. 选中胶囊在两格之间滑动，不是原地淡入；
/// 2. 整条玻璃上有一道慢速扫过的高光，像液体表面在流动。
class LiquidBottomBar extends StatefulWidget {
  const LiquidBottomBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
    this.height = 58,
  });

  final List<GlassNavDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final double height;

  @override
  State<LiquidBottomBar> createState() => _LiquidBottomBarState();
}

class _LiquidBottomBarState extends State<LiquidBottomBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sheen = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  )..repeat();

  @override
  void dispose() {
    _sheen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final count = widget.destinations.length;
    final index = count == 0 ? 0 : widget.selectedIndex.clamp(0, count - 1);
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              colors.primary.withValues(alpha: dark ? 0.10 : 0.06),
              colors.surface.withValues(alpha: dark ? 0.66 : 0.88),
            ),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: dark ? 0.10 : 0.55),
                Colors.white.withValues(alpha: dark ? 0.04 : 0.26),
              ],
            ),
            border: Border(
              top: BorderSide(
                color: Colors.white.withValues(alpha: dark ? 0.30 : 0.72),
              ),
              left: BorderSide(
                color: Colors.white.withValues(alpha: dark ? 0.10 : 0.30),
              ),
              right: BorderSide(
                color: Colors.white.withValues(alpha: dark ? 0.10 : 0.30),
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.35 : 0.08),
                blurRadius: 24,
                offset: const Offset(0, -6),
              ),
            ],
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _sheen,
                    builder: (context, _) => CustomPaint(
                      painter: _BarSweepPainter(
                        progress: _sheen.value,
                        peak: dark ? 0.07 : 0.16,
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: SizedBox(
                  height: widget.height,
                  child: LayoutBuilder(
                    builder: (context, box) {
                      if (count == 0) return const SizedBox.shrink();
                      final itemWidth = box.maxWidth / count;
                      final pillWidth = itemWidth - 14;
                      final pillHeight = widget.height - 14;
                      return Stack(
                        children: [
                          AnimatedPositioned(
                            duration: const Duration(milliseconds: 280),
                            curve: Curves.easeOutCubic,
                            left: itemWidth * index + 7,
                            top: (widget.height - pillHeight) / 2,
                            width: pillWidth,
                            height: pillHeight,
                            child: _GlassPill(
                              colors: colors,
                              dark: dark,
                            ),
                          ),
                          Row(
                            children: [
                              for (var i = 0; i < count; i++)
                                Expanded(
                                  child: _LiquidNavItem(
                                    destination: widget.destinations[i],
                                    selected: i == index,
                                    onTap: () => widget.onSelect(i),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlassPill extends StatelessWidget {
  const _GlassPill({required this.colors, required this.dark});

  final ColorScheme colors;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colors.primary.withValues(alpha: dark ? 0.36 : 0.20),
            colors.primary.withValues(alpha: dark ? 0.16 : 0.06),
          ],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: dark ? 0.34 : 0.65),
        ),
        boxShadow: [
          BoxShadow(
            color: colors.primary.withValues(alpha: 0.24),
            blurRadius: 16,
            spreadRadius: -4,
          ),
        ],
      ),
    );
  }
}

class _LiquidNavItem extends StatelessWidget {
  const _LiquidNavItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final GlassNavDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = selected ? colors.primary : colors.onSurfaceVariant;
    return FocusRing(
      radius: 16,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: AnimatedScale(
            scale: selected ? 1.06 : 1,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutBack,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconTheme.merge(
                  data: IconThemeData(size: 21, color: color),
                  child: selected
                      ? destination.selectedIcon
                      : destination.icon,
                ),
                const SizedBox(height: 1),
                AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 220),
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: color,
                    height: 1.15,
                  ),
                  child: Text(
                    destination.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BarSweepPainter extends CustomPainter {
  _BarSweepPainter({required this.progress, required this.peak});

  final double progress;
  final double peak;

  @override
  void paint(Canvas canvas, Size size) {
    final band = size.width * 0.5;
    final x = -band + (size.width + band * 2) * progress;
    final rect = Rect.fromLTWH(x, -size.height, band, size.height * 3);
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Colors.white.withValues(alpha: 0),
          Colors.white.withValues(alpha: peak),
          Colors.white.withValues(alpha: 0),
        ],
        stops: const [0, 0.5, 1],
      ).createShader(rect);
    canvas.drawRect(rect, paint);
  }

  @override
  bool shouldRepaint(_BarSweepPainter old) =>
      old.progress != progress || old.peak != peak;
}
