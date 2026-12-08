import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app_build.dart';
import '../../app_language.dart';
import '../../startup_flow.dart';
import '../app_scope.dart';

/// 动态启动页：盖在应用上面，等首页第一份内容回来再淡出。
///
/// 画面是深色底 + 缓慢转动的光环 + 呼吸光斑，文案跟着真实加载阶段走，
/// 所以慢的时候看到的是一块在动的画面，而不是一屏「没拉到内容」。
class StartupSplash extends StatefulWidget {
  const StartupSplash({
    super.key,
    required this.flow,
    required this.onFinished,
  });

  final StartupFlow flow;
  final VoidCallback onFinished;

  @override
  State<StartupSplash> createState() => _StartupSplashState();
}

class _StartupSplashState extends State<StartupSplash>
    with TickerProviderStateMixin {
  static const _minimumVisible = Duration(milliseconds: 1200);
  static const _maximumVisible = Duration(seconds: 12);
  static const _accent = Color(0xFF5B8CFF);
  static const _accentDeep = Color(0xFF7C4DFF);

  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  )..forward();
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
  )..repeat();
  late final AnimationController _exit = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  final _shownAt = DateTime.now();
  bool _closing = false;
  bool _overdue = false;
  Timer? _maxTimer;

  @override
  void initState() {
    super.initState();
    widget.flow.addListener(_flowChanged);
    _maxTimer = Timer(_maximumVisible, _tooLong);
    WidgetsBinding.instance.addPostFrameCallback((_) => _flowChanged());
  }

  @override
  void dispose() {
    _maxTimer?.cancel();
    widget.flow.removeListener(_flowChanged);
    _intro.dispose();
    _loop.dispose();
    _exit.dispose();
    super.dispose();
  }

  void _tooLong() {
    if (!mounted || widget.flow.done || _closing) return;
    setState(() => _overdue = true);
    _beginExit();
  }

  void _flowChanged() {
    if (!widget.flow.done || _closing) return;
    _maxTimer?.cancel();
    _beginExit();
  }

  void _beginExit() {
    if (_closing) return;
    _closing = true;
    final elapsed = DateTime.now().difference(_shownAt);
    final wait = _minimumVisible - elapsed;
    Future<void>.delayed(wait.isNegative ? Duration.zero : wait, () async {
      if (!mounted) return;
      try {
        await _exit.forward();
      } catch (_) {
        return;
      }
      if (mounted) widget.onFinished();
    });
  }

  @override
  Widget build(BuildContext context) {
    final version = AppScope.of(context).version;
    return FadeTransition(
      opacity: ReverseAnimation(
        CurvedAnimation(parent: _exit, curve: Curves.easeOutCubic),
      ),
      child: Material(
        color: const Color(0xFF070B14),
        child: AnimatedBuilder(
          animation: Listenable.merge([_intro, _loop, widget.flow]),
          builder: (context, _) {
            final t = _loop.value;
            final intro = Curves.easeOutCubic.transform(_intro.value);
            return Stack(
              fit: StackFit.expand,
              children: [
                const _Backdrop(),
                Positioned(
                  left: -110,
                  top: -80,
                  child: _Glow(
                    size: 380,
                    color: _accent,
                    alpha: 0.22 + 0.07 * math.sin(t * math.pi * 2),
                  ),
                ),
                Positioned(
                  right: -130,
                  bottom: -120,
                  child: _Glow(
                    size: 420,
                    color: _accentDeep,
                    alpha: 0.17 + 0.06 * math.cos(t * math.pi * 2),
                  ),
                ),
                Center(
                  child: Opacity(
                    opacity: intro,
                    child: Transform.translate(
                      offset: Offset(0, (1 - intro) * 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _logo(t),
                          const SizedBox(height: 30),
                          Text(
                            appName,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.5,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            tr('短剧 · 动漫 · 影视'),
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.46),
                              fontSize: 12,
                              letterSpacing: 4,
                            ),
                          ),
                          const SizedBox(height: 36),
                          _status(t),
                        ],
                      ),
                    ),
                  ),
                ),
                if (version.isNotEmpty)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 30,
                    child: Text(
                      'v$version',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.22),
                        fontSize: 11,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SizedBox(
                    height: 2,
                    child: LinearProgressIndicator(
                      minHeight: 2,
                      backgroundColor: Colors.transparent,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        _accent.withValues(alpha: 0.75),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _logo(double t) {
    final angle = t * math.pi * 2;
    return Transform.translate(
      offset: Offset(0, math.sin(angle * 2) * 3),
      child: SizedBox(
        width: 148,
        height: 148,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 148,
              height: 148,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: SweepGradient(
                  transform: GradientRotation(angle),
                  colors: [
                    _accent.withValues(alpha: 0),
                    _accent.withValues(alpha: 0.85),
                    _accentDeep.withValues(alpha: 0.85),
                    _accent.withValues(alpha: 0),
                  ],
                  stops: const [0, 0.32, 0.62, 1],
                ),
              ),
            ),
            Container(
              width: 138,
              height: 138,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFF0A1020),
              ),
            ),
            Container(
              width: 116,
              height: 116,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(32),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF2F6BFF), Color(0xFF7C4DFF)],
                ),
                boxShadow: [
                  BoxShadow(
                    color: _accent.withValues(alpha: 0.32),
                    blurRadius: 34,
                    spreadRadius: 2,
                  ),
                  BoxShadow(
                    color: _accentDeep.withValues(alpha: 0.22),
                    blurRadius: 54,
                    spreadRadius: 6,
                  ),
                ],
              ),
              child: const Icon(
                Icons.movie_filter_rounded,
                size: 56,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _status(double t) {
    final message = _overdue && !widget.flow.done
        ? tr('网络有点慢，先进去等它')
        : widget.flow.message;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _accent.withValues(alpha: 0.45 + 0.45 * math.sin(t * 8)),
            ),
          ),
          const SizedBox(width: 9),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            child: Text(
              message,
              key: ValueKey(message),
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.72),
                fontSize: 12.5,
                letterSpacing: 0.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Backdrop extends StatelessWidget {
  const _Backdrop();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF070B14), Color(0xFF0C1630), Color(0xFF070B14)],
          stops: [0, 0.52, 1],
        ),
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({
    required this.size,
    required this.color,
    required this.alpha,
  });

  final double size;
  final Color color;
  final double alpha;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              color.withValues(alpha: alpha.clamp(0.0, 1.0).toDouble()),
              color.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );
  }
}
