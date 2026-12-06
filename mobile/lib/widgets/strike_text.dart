import 'dart:math' as math;
import 'dart:ui' show LineMetrics;

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// 完成时的划线：从 0 长到整行宽度，而不是瞬间出现删除线。
///
/// Text 的 TextDecoration 只能全有或全无，所以这里用 CustomPaint 叠一层：
/// 一条带笔锋的斜线（中间粗、两头细），从左往右长出来。
///
/// 任务标题折成几行就画几条——按 `LineMetrics` 逐行量出每行的宽度，
/// 再按总长度分配进度，所以两行文字会得到两条划线。
class FtStrikeText extends StatelessWidget {
  const FtStrikeText({
    super.key,
    required this.text,
    required this.style,
    required this.struck,
  });

  final String text;
  final TextStyle style;
  final bool struck;

  @override
  Widget build(BuildContext context) {
    final Color lineColor = style.color?.withValues(alpha: 0.55) ?? Colors.grey;
    final TextScaler scaler = MediaQuery.textScalerOf(context);
    final TextDirection direction = Directionality.of(context);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double maxWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;

        return TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: struck ? 1 : 0),
          duration: FtMotion.of(context, FtMotion.stroke),
          curve: FtMotion.enterCurve,
          child: Text(text, style: style),
          builder: (BuildContext context, double progress, Widget? child) {
            return Stack(
              children: <Widget>[
                child!,
                if (progress > 0)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _StrikePainter(
                          text: text,
                          style: style,
                          maxWidth: maxWidth,
                          progress: progress,
                          color: lineColor,
                          scaler: scaler,
                          direction: direction,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

class _StrikePainter extends CustomPainter {
  _StrikePainter({
    required this.text,
    required this.style,
    required this.maxWidth,
    required this.progress,
    required this.color,
    required this.scaler,
    required this.direction,
  });

  final String text;
  final TextStyle style;
  final double maxWidth;
  final double progress;
  final Color color;
  final TextScaler scaler;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || progress <= 0 || text.isEmpty) {
      return;
    }

    final TextPainter painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
    )..layout(maxWidth: maxWidth);

    final List<LineMetrics> lines = painter.computeLineMetrics();
    final double totalWidth =
        lines.fold<double>(0, (double sum, LineMetrics line) => sum + line.width);
    if (lines.isEmpty || totalWidth <= 0) {
      painter.dispose();
      return;
    }

    double remaining = totalWidth * progress.clamp(0.0, 1.0);

    for (final LineMetrics line in lines) {
      if (remaining <= 0) {
        break;
      }
      final double width = math.min(line.width, remaining);
      remaining -= width;

      // 行内竖线位置：基线往上一点，看起来像划在字的中腰
      final double y = line.baseline - line.ascent * 0.38;
      _drawStroke(canvas, left: line.left, width: width, y: y);
    }

    painter.dispose();
  }

  void _drawStroke(Canvas canvas, {required double left, required double width, required double y}) {
    if (width <= 0) {
      return;
    }

    final double right = left + width;
    final double thick = math.min(2.0, 1.2 + width * 0.004);

    // 两头细、中间粗的笔锋
    final Path stroke = Path()
      ..moveTo(left, y - 0.3)
      ..quadraticBezierTo(left + width * 0.45, y - thick, right, y - 0.5)
      ..lineTo(right, y + 0.5)
      ..quadraticBezierTo(left + width * 0.45, y + thick * 0.7, left, y + 0.35)
      ..close();

    canvas.drawPath(stroke, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_StrikePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.text != text ||
      oldDelegate.maxWidth != maxWidth ||
      oldDelegate.style != style ||
      oldDelegate.scaler != scaler;
}
