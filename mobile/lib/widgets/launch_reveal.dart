import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/ft_theme.dart';
import '../theme/tokens.dart';

/// 启动揭示（LaunchReveal 思路）：
/// 橙色圆从屏幕中心扩散盖住画面，再淡出，内容同时自下而上浮入。
///
/// 只在第一次冷启动时由外层打开一次（`state.json` 里记 `LaunchSeen`）。
class FtLaunchReveal extends StatelessWidget {
  const FtLaunchReveal({
    super.key,
    required this.animation,
    required this.active,
    required this.child,
  });

  final Animation<double> animation;

  /// false 时完全不参与：内容正常显示，不画遮罩。
  final bool active;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);
    // 系统要求减少动画：不画遮罩、不位移，内容直接是最终状态
    final bool enabled = active && !FtMotion.reduced(context);

    return AnimatedBuilder(
      animation: animation,
      builder: (BuildContext context, Widget? child) {
        final double v = enabled ? animation.value.clamp(0.0, 1.0).toDouble() : 1.0;

        // 0 → 0.55 铺满；0.45 → 1 遮罩淡出 + 内容浮入
        final double cover = Curves.easeOutCubic.transform((v / 0.55).clamp(0.0, 1.0).toDouble());
        final double fade = ((v - 0.45) / 0.55).clamp(0.0, 1.0).toDouble();
        final double content = Curves.easeOutCubic.transform(fade);

        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            // 揭示期间内容还没浮上来，先铺一层纸色，避免露出黑底
            if (active) ColoredBox(color: t.bg),
            Transform.translate(
              offset: Offset(0, 18 * (1 - content)),
              child: Opacity(
                opacity: content.clamp(0.0, 1.0).toDouble(),
                child: child,
              ),
            ),
            if (active && fade < 1)
              IgnorePointer(
                child: Opacity(
                  opacity: (1 - fade).clamp(0.0, 1.0).toDouble(),
                  child: CustomPaint(
                    painter: _RevealPainter(color: t.accent, progress: cover),
                  ),
                ),
              ),
          ],
        );
      },
      child: child,
    );
  }
}

class _RevealPainter extends CustomPainter {
  _RevealPainter({required this.color, required this.progress});

  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || size.isEmpty) {
      return;
    }

    final Offset center = size.center(Offset.zero);
    final double maxRadius =
        math.sqrt(math.pow(size.width, 2) + math.pow(size.height, 2)) / 2 + 8;
    final double radius = maxRadius * progress;

    canvas.drawCircle(center, radius, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_RevealPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
