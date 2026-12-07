import 'dart:ui';

import 'package:flutter/material.dart';

/// 液态玻璃按钮：模糊打底 + 半透明渐变 + 亮边 + 会移动的高光 + 按下回弹。
///
/// 真折射（边缘把背景弯折）需要 WebGL2 实时抓背景，Flutter 里做不到；
/// 这里用「背景磨砂 + 缓慢扫过的高光 + 手指处聚焦光」把玻璃的动态做出来。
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

class _LiquidGlassButtonState extends State<LiquidGlassButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sheen = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  )..repeat();

  bool _pressed = false;
  Offset? _glow;

  @override
  void dispose() {
    _sheen.dispose();
    super.dispose();
  }

  void _down(PointerDownEvent event) {
    if (widget.onPressed == null) return;
    setState(() {
      _pressed = true;
      _glow = event.localPosition;
    });
  }

  void _move(PointerMoveEvent event) {
    if (_glow == null) return;
    setState(() => _glow = event.localPosition);
  }

  void _up() {
    if (widget.onPressed == null) return;
    setState(() {
      _pressed = false;
      _glow = null;
    });
    widget.onPressed?.call();
  }

  void _cancel() {
    if (_glow == null) return;
    setState(() {
      _pressed = false;
      _glow = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = widget.primary ? colors.primary : colors.onSurface;
    final fillTop = accent.withValues(
      alpha: widget.primary ? 0.40 : (dark ? 0.16 : 0.10),
    );
    final fillBottom = accent.withValues(
      alpha: widget.primary ? 0.16 : (dark ? 0.07 : 0.035),
    );
    final edge = accent.withValues(
      alpha: widget.primary ? 0.55 : (dark ? 0.28 : 0.16),
    );
    final textColor = widget.primary
        ? (ThemeData.estimateBrightnessForColor(colors.primary) ==
                  Brightness.dark
              ? Colors.white
              : Colors.black87)
        : (dark ? Colors.white : colors.onSurface);

    final button = Listener(
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: (_) => _up(),
      onPointerCancel: (_) => _cancel(),
      child: AnimatedScale(
        scale: _pressed ? 0.955 : 1,
        duration: Duration(milliseconds: _pressed ? 90 : 260),
        curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(widget.radius),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: SizedBox(
              height: widget.height,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [fillTop, fillBottom],
                        ),
                        border: Border.all(color: edge, width: 1),
                        borderRadius: BorderRadius.circular(widget.radius),
                      ),
                    ),
                  ),
                  // 缓慢扫过的高光：玻璃会「动」的地方。
                  Positioned.fill(
                    child: IgnorePointer(
                      child: AnimatedBuilder(
                        animation: _sheen,
                        builder: (context, _) => CustomPaint(
                          painter: _SweepPainter(
                            progress: _sheen.value,
                            color: Colors.white,
                            peak: dark ? 0.10 : 0.22,
                          ),
                        ),
                      ),
                    ),
                  ),
                  // 手指按住时的聚焦光：跟着手指走。
                  if (_glow case final glow?)
                    Positioned(
                      left: glow.dx - 90,
                      top: glow.dy - 90,
                      width: 180,
                      height: 180,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                Colors.white.withValues(
                                  alpha: dark ? 0.20 : 0.30,
                                ),
                                Colors.white.withValues(alpha: 0),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: widget.padding,
                    child: Center(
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
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!widget.expand) return button;
    return SizedBox(width: double.infinity, child: button);
  }
}

/// 一道斜着扫过的窄光带。
class _SweepPainter extends CustomPainter {
  _SweepPainter({required this.progress, required this.color, this.peak = 0.2});

  final double progress;
  final Color color;
  final double peak;

  @override
  void paint(Canvas canvas, Size size) {
    final band = size.width * 0.45;
    final travel = size.width + band * 2;
    final x = -band + travel * progress;
    final rect = Rect.fromLTWH(x, -size.height * 0.5, band, size.height * 2);
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          color.withValues(alpha: 0),
          color.withValues(alpha: peak),
          color.withValues(alpha: 0),
        ],
        stops: const [0, 0.5, 1],
      ).createShader(rect);
    canvas.drawRect(rect, paint);
  }

  @override
  bool shouldRepaint(_SweepPainter old) =>
      old.progress != progress || old.peak != peak;
}
