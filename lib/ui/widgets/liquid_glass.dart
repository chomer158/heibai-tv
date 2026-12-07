import 'package:flutter/material.dart';

/// 液态玻璃按钮：半透明渐变底 + 细亮边 + 左上高光 + 按下轻缩。
///
/// 真折射（背景弯折）需要 WebGL2 实时抓背景，Flutter 里做不到；
/// 这里用多层渐变和高光把「玻璃」那套视觉语言画出来，
/// 纯 Canvas 绘制，不额外吃性能。
class LiquidGlassButton extends StatefulWidget {
  const LiquidGlassButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.height = 46,
    this.padding = const EdgeInsets.symmetric(horizontal: 20),
    this.primary = false,
    this.radius = 16,
    this.expand = false,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final double height;
  final EdgeInsets padding;
  final bool primary;
  final double radius;
  final bool expand;

  @override
  State<LiquidGlassButton> createState() => _LiquidGlassButtonState();
}

class _LiquidGlassButtonState extends State<LiquidGlassButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = widget.primary ? colors.primary : colors.onSurface;
    final fillTop = accent.withValues(alpha: widget.primary ? 0.42 : (dark ? 0.16 : 0.10));
    final fillBottom = accent.withValues(alpha: widget.primary ? 0.18 : (dark ? 0.07 : 0.035));
    final edge = accent.withValues(alpha: widget.primary ? 0.55 : (dark ? 0.28 : 0.18));
    final textColor = widget.primary
        ? (ThemeData.estimateBrightnessForColor(colors.primary) == Brightness.dark
              ? Colors.white
              : Colors.black87)
        : colors.onSurface;

    final button = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onPressed == null ? null : (_) => setState(() => _pressed = true),
      onTapCancel: widget.onPressed == null ? null : () => setState(() => _pressed = false),
      onTapUp: widget.onPressed == null
          ? null
          : (_) {
              setState(() => _pressed = false);
              widget.onPressed?.call();
            },
      onTap: widget.onPressed == null ? null : () {},
      child: AnimatedScale(
        scale: _pressed ? 0.965 : 1,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: Container(
          height: widget.height,
          padding: widget.padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [fillTop, fillBottom],
            ),
            border: Border.all(color: edge, width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.35 : 0.10),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Stack(
            children: [
              // 左上高光：一道白色到透明的斜向渐变。
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(widget.radius - 1),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.center,
                        colors: [
                          Colors.white.withValues(alpha: dark ? 0.28 : 0.55),
                          Colors.white.withValues(alpha: 0),
                        ],
                        stops: const [0, 0.65],
                      ),
                    ),
                  ),
                ),
              ),
              Center(
                child: DefaultTextStyle(
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: textColor,
                  ),
                  child: IconTheme(
                    data: IconThemeData(color: textColor, size: 20),
                    child: widget.child,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!widget.expand) return button;
    return SizedBox(width: double.infinity, child: button);
  }
}
