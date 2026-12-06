import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/ft_theme.dart';
import '../theme/tokens.dart';

/// 「全部完成」时的一次纸屑：**一次性、有上限、可关**。
///
/// 有意做得克制：
/// - 最多 [maxPieces] 片（默认 110），4–7px 的小纸片，不是彩带；
/// - 只用主题里的强调色 / 浅强调色 / 警示色，不出现第三种颜色以外的杂色；
/// - 720ms（[FtMotion.ceremony]）走完就结束，不循环、不发声、不震动；
/// - 系统要求减少动画时完全跳过（连一帧都不画）。
class FtConfetti extends StatefulWidget {
  const FtConfetti({
    super.key,
    this.maxPieces = 110,
    this.duration = FtMotion.ceremony,
  });

  final int maxPieces;
  final Duration duration;

  @override
  State<FtConfetti> createState() => FtConfettiState();
}

class FtConfettiState extends State<FtConfetti>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  final List<_Piece> _pieces = <_Piece>[];
  Offset _origin = Offset.zero;
  bool _played = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 从 [origin]（全局坐标换算成的本层坐标）喷一次。
  void burst(Offset origin) {
    if (!mounted || _played) {
      return;
    }
    final bool reduced = FtMotion.reduced(context);
    if (reduced) {
      return;
    }
    _played = true;
    _origin = origin;
    _pieces
      ..clear()
      ..addAll(_buildPieces(widget.maxPieces));
    _controller.duration = widget.duration;
    _controller.forward(from: 0).whenComplete(() {
      if (!mounted) {
        return;
      }
      setState(() {
        _pieces.clear();
        _played = false;
      });
    });
  }

  List<_Piece> _buildPieces(int count) {
    final math.Random random = math.Random(7);
    final List<_Piece> pieces = <_Piece>[];
    for (int i = 0; i < count; i++) {
      // 从原点向右上 45° 的扇形里喷出来，避免糊住左侧标题
      final double angle = -math.pi * 0.15 - random.nextDouble() * math.pi * 0.55;
      final double speed = 180 + random.nextDouble() * 260;
      pieces.add(
        _Piece(
          vx: math.cos(angle) * speed,
          vy: math.sin(angle) * speed,
          size: 4 + random.nextDouble() * 3,
          spin: (random.nextDouble() - 0.5) * 12,
          drift: (random.nextDouble() - 0.5) * 0.5,
          tone: random.nextInt(3),
        ),
      );
    }
    return pieces;
  }

  @override
  Widget build(BuildContext context) {
    if (FtMotion.reduced(context) || _pieces.isEmpty) {
      return const IgnorePointer(child: SizedBox.expand());
    }
    final Tint t = FtTheme.of(context);
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (BuildContext context, _) {
            return CustomPaint(
              painter: _ConfettiPainter(
                pieces: _pieces,
                origin: _origin,
                progress: _controller.value,
                colors: <Color>[t.accent, t.accentSoft, t.warning],
              ),
              child: const SizedBox.expand(),
            );
          },
        ),
      ),
    );
  }
}

class _Piece {
  const _Piece({
    required this.vx,
    required this.vy,
    required this.size,
    required this.spin,
    required this.drift,
    required this.tone,
  });

  final double vx;
  final double vy;
  final double size;
  final double spin;
  final double drift;
  final int tone;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter({
    required this.pieces,
    required this.origin,
    required this.progress,
    required this.colors,
  });

  final List<_Piece> pieces;
  final Offset origin;
  final double progress;
  final List<Color> colors;

  static const double _gravity = 1500;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) {
      return;
    }
    // 用「秒」算物理，时长固定为 0.72s，进度即归一化时间
    final double seconds = 0.72 * progress;
    final double fade = progress < 0.7 ? 1 : (1 - (progress - 0.7) / 0.3);

    for (final _Piece piece in pieces) {
      final double x = origin.dx +
          piece.vx * seconds +
          piece.drift * seconds * 60;
      final double y = origin.dy +
          piece.vy * seconds +
          0.5 * _gravity * seconds * seconds;
      if (y > size.height + 20 || x < -20 || x > size.width + 20) {
        continue;
      }
      final Color color = colors[piece.tone % colors.length];
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(piece.spin * seconds);
      final Paint paint = Paint()
        ..color = color.withValues(alpha: 0.9 * fade.clamp(0.0, 1.0));
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: piece.size, height: piece.size * 0.6),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.origin != origin;
}
