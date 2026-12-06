import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/ft_theme.dart';
import '../theme/tokens.dart';
import '../theme/type.dart';
import 'digit_roll.dart';

/// 环形倒计时表盘：外圈环形进度 + 中间内容（等宽数字）+ 内圈刻度。
///
/// 只负责画，不持有计时状态；[ratio] 是剩余比例（1 = 满，0 = 走完）。
class FtCountdownRing extends StatelessWidget {
  const FtCountdownRing({
    super.key,
    required this.size,
    required this.ratio,
    required this.child,
    this.strokeWidth = 9,
    this.showTicks = true,
  });

  final double size;
  final double ratio;
  final Widget child;
  final double strokeWidth;
  final bool showTicks;

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Positioned.fill(
            child: CustomPaint(
              painter: _RingPainter(
                ratio: ratio.clamp(0.0, 1.0).toDouble(),
                accent: t.accent,
                track: t.line,
                tick: t.inkFaint,
                strokeWidth: strokeWidth,
                showTicks: showTicks,
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.all(strokeWidth + FtSpace.lg),
            child: Center(child: child),
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.ratio,
    required this.accent,
    required this.track,
    required this.tick,
    required this.strokeWidth,
    required this.showTicks,
  });

  final double ratio;
  final Color accent;
  final Color track;
  final Color tick;
  final double strokeWidth;
  final bool showTicks;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = size.shortestSide / 2 - strokeWidth / 2 - 1;

    // 轨道。
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..color = track,
    );

    // 内圈刻度：60 格，每 5 格加粗一点。
    if (showTicks) {
      final Paint tickPaint = Paint()
        ..strokeWidth = 1.1
        ..strokeCap = StrokeCap.round;
      final double tickRadius = radius - strokeWidth - 9;
      for (int i = 0; i < 60; i++) {
        final double angle = -math.pi / 2 + i * math.pi / 30;
        final bool major = i % 5 == 0;
        tickPaint.color = tick.withValues(alpha: major ? 0.55 : 0.22);
        final double inner = tickRadius - (major ? 5 : 2.6);
        canvas.drawLine(
          center + Offset(math.cos(angle) * inner, math.sin(angle) * inner),
          center + Offset(math.cos(angle) * tickRadius, math.sin(angle) * tickRadius),
          tickPaint,
        );
      }
    }

    if (ratio <= 0) {
      return;
    }

    // 外圈进度：先铺一层很淡的辉光，再画实线，末端圆头。
    final Rect arcRect = Rect.fromCircle(center: center, radius: radius);
    const double start = -math.pi / 2;
    final double sweep = math.pi * 2 * ratio;

    canvas.drawArc(
      arcRect,
      start,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth + 7
        ..strokeCap = StrokeCap.round
        ..color = accent.withValues(alpha: 0.12),
    );

    canvas.drawArc(
      arcRect,
      start,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..color = accent,
    );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.ratio != ratio ||
      oldDelegate.accent != accent ||
      oldDelegate.track != track ||
      oldDelegate.tick != tick ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.showTicks != showTicks;
}

/// 环中间的内容：上方小字（日期）+ 等宽时间 + 下方说明。
class FtCountdownDisplay extends StatelessWidget {
  const FtCountdownDisplay({
    super.key,
    required this.time,
    this.badge,
    this.caption,
    this.onTapTime,
    this.timeSize = 40,
  });

  final String time;
  final String? badge;
  final String? caption;
  final VoidCallback? onTapTime;
  final double timeSize;

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (badge != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(badge!, style: FtType.caption(t.inkFaint)),
          ),
        GestureDetector(
          onTap: onTapTime,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: FtDigitRoll(
              text: time,
              style: FtType.mono(t.ink, size: timeSize),
            ),
          ),
        ),
        if (caption != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              caption!,
              textAlign: TextAlign.center,
              style: FtType.caption(t.inkFaint),
            ),
          ),
      ],
    );
  }
}
