import 'dart:ui';

import 'package:flutter/material.dart';

import 'focus_ring.dart';

/// 玻璃质感的小控件。
///
/// 真正的「液态玻璃」要靠 WebGL 做折射，Flutter 里只能近似：
/// 半透明填充 + 1px 亮边 + 左上高光 + 按压缩放。
/// 关键是要有东西能透出来，所以用它的地方必须压在封面/画面上，
/// 压在纯色或压暗的遮罩上就会变成一块灰饼。
class GlassChip extends StatefulWidget {
  const GlassChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.compact = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final bool compact;

  @override
  State<GlassChip> createState() => _GlassChipState();
}

class _GlassChipState extends State<GlassChip> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final selected = widget.selected;
    final fill = dark ? Colors.white : Colors.white;
    return FocusRing(
      radius: 999,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? 0.96 : 1,
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: widget.compact ? 27 : 32,
            padding: EdgeInsets.symmetric(horizontal: widget.compact ? 11 : 13),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: selected
                    ? [
                        colors.primary.withValues(alpha: dark ? 0.42 : 0.30),
                        colors.primary.withValues(alpha: dark ? 0.22 : 0.14),
                      ]
                    : [
                        fill.withValues(alpha: dark ? 0.13 : 0.55),
                        fill.withValues(alpha: dark ? 0.04 : 0.28),
                      ],
              ),
              border: Border.all(
                color: selected
                    ? colors.primary.withValues(alpha: 0.75)
                    : fill.withValues(alpha: dark ? 0.20 : 0.72),
                width: 1,
              ),
              boxShadow: [
                if (selected)
                  BoxShadow(
                    color: colors.primary.withValues(alpha: 0.28),
                    blurRadius: 14,
                    spreadRadius: -3,
                  )
                else
                  BoxShadow(
                    color: Colors.black.withValues(alpha: dark ? 0.22 : 0.07),
                    blurRadius: 6,
                    offset: const Offset(0, 1),
                  ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.icon case final icon?) ...[
                  Icon(
                    icon,
                    size: widget.compact ? 13 : 14,
                    color: selected ? colors.primary : colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 5),
                ],
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: widget.compact ? 12.5 : 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? colors.primary : colors.onSurface,
                    height: 1.1,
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

/// 圆形玻璃按钮，替代原来的 IconButton 外观。
class GlassIconButton extends StatefulWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 36,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;

  @override
  State<GlassIconButton> createState() => _GlassIconButtonState();
}

class _GlassIconButtonState extends State<GlassIconButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    // 透明质感那篇文章的做法：磨砂（模糊 + 提饱和度）打底，
    // 上面压 11%→3.5% 的白渐变，边缘留一道亮边和顶部高光。
    return FocusRing(
      radius: 999,
      child: Tooltip(
        message: widget.tooltip,
        child: GestureDetector(
          onTapDown: (_) => setState(() => _down = true),
          onTapCancel: () => setState(() => _down = false),
          onTapUp: (_) => setState(() => _down = false),
          onTap: widget.onPressed,
          child: AnimatedScale(
            scale: _down ? 0.92 : 1,
            duration: const Duration(milliseconds: 110),
            curve: Curves.easeOut,
            child: ClipOval(
              child: BackdropFilter(
                filter: _frosted(1.5),
                child: Container(
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.white.withValues(alpha: dark ? 0.13 : 0.11),
                        Colors.white.withValues(alpha: dark ? 0.04 : 0.035),
                      ],
                    ),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: dark ? 0.30 : 0.55),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: dark ? 0.32 : 0.10),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Stack(
                    children: [
                      Positioned(
                        left: 2,
                        right: 2,
                        top: 1,
                        height: widget.size * 0.42,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(widget.size),
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.white.withValues(
                                    alpha: dark ? 0.22 : 0.5,
                                  ),
                                  Colors.white.withValues(alpha: 0),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      Center(
                        child: Icon(
                          widget.icon,
                          size: widget.size * 0.48,
                          color: colors.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 磨砂滤镜：先模糊，再把饱和度提一点。
ImageFilter _frosted(double saturation) {
  const lr = 0.213, lg = 0.715, lb = 0.072;
  final inv = 1 - saturation;
  final matrix = <double>[
    lr * inv + saturation, lg * inv, lb * inv, 0, 0, //
    lr * inv, lg * inv + saturation, lb * inv, 0, 0, //
    lr * inv, lg * inv, lb * inv + saturation, 0, 0, //
    0, 0, 0, 1, 0,
  ];
  return ImageFilter.compose(
    inner: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
    outer: ColorFilter.matrix(matrix),
  );
}

/// 大一点的玻璃按钮。
class GlassButton extends StatefulWidget {
  const GlassButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.filled = false,
    this.expand = false,
    this.height = 44,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool filled;
  final bool expand;
  final double height;

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final disabled = widget.onPressed == null;
    final body = AnimatedScale(
      scale: _down ? 0.97 : 1,
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOut,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: widget.height,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: widget.filled
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    colors.primary,
                    colors.primary.withValues(alpha: 0.82),
                  ],
                )
              : null,
          color: widget.filled ? null : colors.surfaceContainerHigh,
          boxShadow: [
            BoxShadow(
              color: widget.filled
                  ? colors.primary.withValues(alpha: 0.35)
                  : Colors.black.withValues(alpha: 0.06),
              blurRadius: widget.filled ? 18 : 8,
              spreadRadius: widget.filled ? -4 : 0,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (widget.icon case final icon?) ...[
              Icon(
                icon,
                size: 18,
                color: widget.filled
                    ? colors.onPrimary
                    : colors.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
            ],
            Text(
              widget.label,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: widget.filled ? colors.onPrimary : colors.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
    final tappable = disabled
        ? Opacity(opacity: 0.4, child: body)
        : GestureDetector(
            onTapDown: (_) => setState(() => _down = true),
            onTapCancel: () => setState(() => _down = false),
            onTapUp: (_) => setState(() => _down = false),
            onTap: widget.onPressed,
            child: body,
          );
    return FocusRing(radius: 14, child: tappable);
  }
}

/// 会透出下层画面的玻璃面板。
///
/// 只有背后有内容（封面、海报、视频）时才像玻璃；
/// 所以调用方要保证底下不是纯色、也不是压暗的遮罩。
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.radius = 28,
  });

  final Widget child;
  final EdgeInsets padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: Container(
          padding: EdgeInsets.all(1),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: dark ? 0.45 : 0.95),
                Colors.white.withValues(alpha: dark ? 0.12 : 0.45),
                Colors.white.withValues(alpha: dark ? 0.3 : 0.7),
              ],
            ),
          ),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius - 1),
              color: colors.surface.withValues(alpha: dark ? 0.58 : 0.66),
            ),
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 90,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(radius - 1),
                        ),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Colors.white.withValues(alpha: dark ? 0.10 : 0.55),
                            Colors.white.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 底部导航的一项（图标 + 文字）。
class GlassNavDestination {
  const GlassNavDestination({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });

  final Widget icon;
  final Widget selectedIcon;
  final String label;
}

/// 液态玻璃底栏：模糊打底、多层渐变、顶部亮边，选中项是一颗玻璃胶囊。
///
/// 和 [GlassPanel] 一样，背后要有内容能透出来才像玻璃；
/// 页面底色深一点会更明显。
class GlassBottomBar extends StatelessWidget {
  const GlassBottomBar({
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
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      child: BackdropFilter(
        filter: _frosted(1.6),
        child: Container(
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              colors.primary.withValues(alpha: dark ? 0.10 : 0.06),
              colors.surface.withValues(alpha: dark ? 0.62 : 0.86),
            ),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: dark ? 0.10 : 0.55),
                Colors.white.withValues(alpha: dark ? 0.04 : 0.28),
              ],
            ),
            border: Border(
              top: BorderSide(
                color: Colors.white.withValues(alpha: dark ? 0.28 : 0.70),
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
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 30,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.white.withValues(alpha: dark ? 0.14 : 0.45),
                          Colors.white.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: SizedBox(
                  height: height,
                  child: Row(
                    children: [
                      for (var i = 0; i < destinations.length; i++)
                        Expanded(
                          child: _GlassNavItem(
                            destination: destinations[i],
                            selected: i == selectedIndex,
                            onTap: () => onSelect(i),
                          ),
                        ),
                    ],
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

class _GlassNavItem extends StatelessWidget {
  const _GlassNavItem({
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    return FocusRing(
      radius: 16,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: selected
                  ? LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        colors.primary.withValues(alpha: dark ? 0.34 : 0.20),
                        colors.primary.withValues(alpha: dark ? 0.16 : 0.07),
                      ],
                    )
                  : null,
              border: Border.all(
                color: selected
                    ? Colors.white.withValues(alpha: dark ? 0.34 : 0.65)
                    : Colors.transparent,
              ),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: colors.primary.withValues(alpha: 0.22),
                        blurRadius: 14,
                        spreadRadius: -4,
                      ),
                    ]
                  : null,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconTheme.merge(
                  data: IconThemeData(
                    size: 21,
                    color: selected
                        ? colors.primary
                        : colors.onSurfaceVariant,
                  ),
                  child: selected
                      ? destination.selectedIcon
                      : destination.icon,
                ),
                const SizedBox(height: 1),
                Text(
                  destination.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? colors.primary
                        : colors.onSurfaceVariant,
                    height: 1.15,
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
