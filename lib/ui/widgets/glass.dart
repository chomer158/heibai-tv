import 'dart:ui';

import 'package:flutter/material.dart';

import 'focus_ring.dart';

/// 玻璃质感的按钮和面板。
///
/// 参考 liquidglass 那套「液态玻璃」的视觉语言：半透明底色、细亮边、
/// 左上高光、按下时轻微收缩。Flutter 里用渐变 + 描边近似，
/// 只有需要真正「透出后面内容」的地方才用 BackdropFilter（比较贵）。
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
    final highlight = colors.primary;
    final base = dark ? Colors.white : Colors.black;
    return FocusRing(
      radius: 999,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? 0.96 : 1,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            height: widget.compact ? 28 : 32,
            padding: EdgeInsets.symmetric(horizontal: widget.compact ? 10 : 13),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: selected
                    ? [
                        highlight.withValues(alpha: 0.34),
                        highlight.withValues(alpha: 0.16),
                      ]
                    : [
                        base.withValues(alpha: dark ? 0.13 : 0.55),
                        base.withValues(alpha: dark ? 0.04 : 0.22),
                      ],
              ),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: selected
                    ? highlight.withValues(alpha: 0.62)
                    : base.withValues(alpha: dark ? 0.18 : 0.16),
                width: 1,
              ),
              boxShadow: [
                if (selected)
                  BoxShadow(
                    color: highlight.withValues(alpha: 0.34),
                    blurRadius: 16,
                    spreadRadius: -3,
                  )
                else
                  BoxShadow(
                    color: Colors.black.withValues(alpha: dark ? 0.28 : 0.05),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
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
                    color: selected ? highlight : colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 5),
                ],
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: widget.compact ? 12.5 : 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? highlight : colors.onSurfaceVariant,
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
    final base = dark ? Colors.white : Colors.black;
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
            duration: const Duration(milliseconds: 120),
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
                    base.withValues(alpha: dark ? 0.16 : 0.6),
                    base.withValues(alpha: dark ? 0.05 : 0.2),
                  ],
                ),
                border: Border.all(
                  color: base.withValues(alpha: dark ? 0.2 : 0.16),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: dark ? 0.3 : 0.06),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Icon(
                widget.icon,
                size: widget.size * 0.5,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 大一点的玻璃按钮，带图标和文字。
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    final highlight = colors.primary;
    final base = dark ? Colors.white : Colors.black;
    final disabled = widget.onPressed == null;
    final child = AnimatedScale(
      scale: _down ? 0.97 : 1,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: widget.height,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: widget.filled
                ? [
                    highlight.withValues(alpha: 0.95),
                    highlight.withValues(alpha: 0.72),
                  ]
                : [
                    base.withValues(alpha: dark ? 0.14 : 0.58),
                    base.withValues(alpha: dark ? 0.05 : 0.2),
                  ],
          ),
          border: Border.all(
            color: widget.filled
                ? Colors.white.withValues(alpha: 0.34)
                : base.withValues(alpha: dark ? 0.18 : 0.15),
          ),
          boxShadow: [
            BoxShadow(
              color: (widget.filled ? highlight : Colors.black)
                  .withValues(alpha: widget.filled ? 0.38 : 0.08),
              blurRadius: widget.filled ? 20 : 10,
              spreadRadius: widget.filled ? -4 : 0,
              offset: const Offset(0, 4),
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
    final body = disabled
        ? Opacity(opacity: 0.4, child: child)
        : GestureDetector(
            onTapDown: (_) => setState(() => _down = true),
            onTapCancel: () => setState(() => _down = false),
            onTapUp: (_) => setState(() => _down = false),
            onTap: widget.onPressed,
            child: child,
          );
    return FocusRing(radius: 14, child: body);
  }
}

/// 会真的透出下层内容的玻璃面板（用于弹层），Blur 只在打开时存在。
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.radius = 24,
  });

  final Widget child;
  final EdgeInsets padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = dark ? Colors.white : Colors.black;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                colors.surfaceContainerHighest.withValues(alpha: 0.82),
                colors.surfaceContainerLow.withValues(alpha: 0.9),
              ],
            ),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: base.withValues(alpha: dark ? 0.16 : 0.1)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 32,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Stack(
            children: [
              // 左上角那一道高光，玻璃的「反光边」。
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 70,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(radius),
                      ),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Colors.white.withValues(alpha: dark ? 0.09 : 0.5),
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
    );
  }
}
