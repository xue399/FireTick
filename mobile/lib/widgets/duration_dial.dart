import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/ft_theme.dart';

/// 表盘当前在拨的单位。
enum FtDialUnit { hour, minute, second }

/// 时长表盘：一圈代表当前单位（时 0–24 / 分 0–60 / 秒 0–60）的一整轮。
///
/// - 设定态：画轨道 + 60 格刻度 + 当前单位的进度弧 + 手柄 + 0/6/12/18
///   （分/秒是 0/15/30/45）刻度数字；
/// - 计时中：只画最外圈的剩余进度。
///
/// 只负责画，角度换算与手势在 `clock_panel.dart` 里。
class FtDurationDial extends StatelessWidget {
  const FtDurationDial({
    super.key,
    required this.size,
    required this.unit,
    required this.hours,
    required this.minutes,
    required this.seconds,
    required this.running,
    required this.remainingRatio,
    required this.child,
    this.strokeWidth = 8,
  });

  final double size;
  final FtDialUnit unit;
  final int hours;
  final int minutes;
  final int seconds;
  final bool running;
  final double remainingRatio;
  final Widget child;
  final double strokeWidth;

  /// 当前单位一圈有多少个整单位。
  static double maxOf(FtDialUnit unit) => unit == FtDialUnit.hour ? 24 : 60;

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);

    final double value = switch (unit) {
      FtDialUnit.hour => (hours % 24).toDouble(),
      FtDialUnit.minute => (minutes % 60).toDouble(),
      FtDialUnit.second => (seconds % 60).toDouble(),
    };
    final double ratio = running
        ? remainingRatio.clamp(0.0, 1.0).toDouble()
        : (value / maxOf(unit)).clamp(0.0, 1.0).toDouble();

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Positioned.fill(
            child: CustomPaint(
              painter: _DialPainter(
                ratio: ratio,
                unit: unit,
                running: running,
                accent: t.accent,
                track: t.line,
                tick: t.inkFaint,
                label: t.inkFaint,
                surface: t.surface,
                strokeWidth: strokeWidth,
              ),
            ),
          ),
          Padding(
            // 留出刻度数字的位置：中间那块只放数字，四周是环与刻度
            padding: EdgeInsets.all(size * 0.22),
            child: Center(child: child),
          ),
        ],
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter({
    required this.ratio,
    required this.unit,
    required this.running,
    required this.accent,
    required this.track,
    required this.tick,
    required this.label,
    required this.surface,
    required this.strokeWidth,
  });

  final double ratio;
  final FtDialUnit unit;
  final bool running;
  final Color accent;
  final Color track;
  final Color tick;
  final Color label;
  final Color surface;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }

    final Offset center = size.center(Offset.zero);
    final double radius = size.shortestSide / 2 - strokeWidth / 2 - 1;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..color = track,
    );

    // 60 格刻度，每 5 格加粗
    final Paint tickPaint = Paint()
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round;
    final double tickOuter = radius - strokeWidth - 4;
    for (int i = 0; i < 60; i++) {
      final double angle = -math.pi / 2 + i * math.pi / 30;
      final bool major = i % 5 == 0;
      tickPaint.color = tick.withValues(alpha: major ? 0.5 : 0.2);
      final double inner = tickOuter - (major ? 5 : 2.6);
      canvas.drawLine(
        center + Offset(math.cos(angle) * inner, math.sin(angle) * inner),
        center + Offset(math.cos(angle) * tickOuter, math.sin(angle) * tickOuter),
        tickPaint,
      );
    }

    const double start = -math.pi / 2;
    final double sweep = math.pi * 2 * ratio;

    if (ratio > 0) {
      final Rect rect = Rect.fromCircle(center: center, radius: radius);
      canvas.drawArc(
        rect,
        start,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth + 6
          ..strokeCap = StrokeCap.round
          ..color = accent.withValues(alpha: 0.12),
      );
      canvas.drawArc(
        rect,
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

    if (running) {
      return;
    }

    // 手柄：始终画，0 的时候停在 12 点方向，告诉用户“抓这里”
    final double handleAngle = start + sweep;
    final Offset handle =
        center + Offset(math.cos(handleAngle) * radius, math.sin(handleAngle) * radius);
    canvas.drawCircle(handle, strokeWidth + 4, Paint()..color = surface);
    canvas.drawCircle(handle, strokeWidth, Paint()..color = accent);
    canvas.drawCircle(handle, strokeWidth * 0.4, Paint()..color = surface);

    _paintLabels(canvas, center, radius);
  }

  void _paintLabels(Canvas canvas, Offset center, double radius) {
    final List<String> texts = unit == FtDialUnit.hour
        ? const <String>['0', '6', '12', '18']
        : const <String>['0', '15', '30', '45'];
    final double r = radius - strokeWidth - 13;

    for (int i = 0; i < texts.length; i++) {
      final double angle = -math.pi / 2 + i * math.pi / 2;
      final TextPainter painter = TextPainter(
        text: TextSpan(
          text: texts[i],
          style: TextStyle(
            fontSize: 9.5,
            height: 1,
            fontWeight: FontWeight.w500,
            color: label.withValues(alpha: 0.8),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final Offset position = center + Offset(math.cos(angle) * r, math.sin(angle) * r);
      painter.paint(
        canvas,
        position - Offset(painter.width / 2, painter.height / 2),
      );
      painter.dispose();
    }
  }

  @override
  bool shouldRepaint(_DialPainter oldDelegate) =>
      oldDelegate.ratio != ratio ||
      oldDelegate.unit != unit ||
      oldDelegate.running != running ||
      oldDelegate.accent != accent ||
      oldDelegate.track != track ||
      oldDelegate.tick != tick ||
      oldDelegate.strokeWidth != strokeWidth;
}
