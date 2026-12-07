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
    final base = dark ? Colors.white : Colors.white;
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
            child: Container(
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    base.withValues(alpha: dark ? 0.18 : 0.62),
                    base.withValues(alpha: dark ? 0.05 : 0.26),
                  ],
                ),
                border: Border.all(
                  color: base.withValues(alpha: dark ? 0.24 : 0.7),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: dark ? 0.26 : 0.07),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Icon(
                widget.icon,
                size: widget.size * 0.48,
                color: colors.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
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
