import 'package:flutter/material.dart';

import '../services/haptics.dart';
import '../theme/ft_theme.dart';
import '../theme/tokens.dart';

/// 圆形勾选：选中时环先填满，再让对勾从起点描出来（320ms）。
class FtCheckbox extends StatelessWidget {
  const FtCheckbox({
    super.key,
    required this.value,
    this.onChanged,
    this.size = 22,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);

    final Widget box = TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value ? 1 : 0),
      duration: FtMotion.of(context, FtMotion.stroke),
      curve: FtMotion.enterCurve,
      builder: (context, progress, _) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _CheckPainter(
            progress: progress,
            accent: t.accent,
            ring: t.inkFaint,
            check: t.onAccent,
          ),
        ),
      ),
    );

    return Semantics(
      // 屏幕阅读器要能读成"复选框，已勾选/未勾选"，而不是一个无名按钮
      checked: value,
      label: '标记完成',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onChanged == null
            ? null
            : () {
                FtHaptics.medium();
                onChanged!(!value);
              },
        child: Padding(
          padding: const EdgeInsets.all(FtSpace.xs),
          child: box,
        ),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  _CheckPainter({
    required this.progress,
    required this.accent,
    required this.ring,
    required this.check,
  });

  final double progress;
  final Color accent;
  final Color ring;
  final Color check;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2 - 0.8;
    final double t = progress.clamp(0.0, 1.0).toDouble();

    // 环：从灰色描边过渡到强调色。
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Color.lerp(ring, accent, t)!,
    );

    // 填充：半径跟着 progress 长，形成“先环后实心”的感觉。
    if (t > 0) {
      canvas.drawCircle(
        center,
        radius * (0.55 + 0.45 * t),
        Paint()..color = accent.withValues(alpha: t.clamp(0.0, 1.0).toDouble()),
      );
    }

    if (t <= 0.4) {
      return;
    }

    final double stroke = ((t - 0.4) / 0.6).clamp(0.0, 1.0).toDouble();
    final path = Path()
      ..moveTo(size.width * 0.28, size.height * 0.53)
      ..lineTo(size.width * 0.44, size.height * 0.68)
      ..lineTo(size.width * 0.73, size.height * 0.34);

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = check.withValues(alpha: stroke.clamp(0.0, 1.0).toDouble());

    for (final metric in path.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * stroke), paint);
    }
  }

  @override
  bool shouldRepaint(_CheckPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.accent != accent ||
      oldDelegate.ring != ring ||
      oldDelegate.check != check;
}
