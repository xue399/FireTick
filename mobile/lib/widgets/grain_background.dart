import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/ft_theme.dart';

/// 纸纹噪点背景。
///
/// 噪点只生成一次（128×128 的贴图，全应用共享缓存），之后每次绘制只是把
/// 这张贴图平铺出来，不做随机数计算，也不逐点 drawCircle。
class FtGrainBackground extends StatefulWidget {
  const FtGrainBackground({
    super.key,
    required this.child,
    this.opacity = 0.05,
  });

  final Widget child;

  /// 噪点整体透明度。
  final double opacity;

  @override
  State<FtGrainBackground> createState() => _GrainBackgroundState();
}

class _GrainBackgroundState extends State<FtGrainBackground> {
  /// 全应用共享，只生成一次。
  static ui.Image? _tile;
  static Future<void>? _building;

  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    _image = _tile;
    if (_image == null) {
      _prepare();
    }
  }

  Future<void> _prepare() async {
    _building ??= _makeTile().then<void>((ui.Image image) {
      _tile = image;
    });
    try {
      await _building;
    } catch (_) {
      // 生成失败（低内存等）：清掉缓存的 future，下次再试，别把失败永久缓存下来
      _building = null;
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() => _image = _tile);
  }

  static Future<ui.Image> _makeTile() async {
    const double side = 128;
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder);
    final math.Random random = math.Random(20240719);
    final Paint paint = Paint()..isAntiAlias = false;

    for (int i = 0; i < 2600; i++) {
      final double x = random.nextDouble() * side;
      final double y = random.nextDouble() * side;
      final double alpha = 0.10 + random.nextDouble() * 0.55;
      paint.color = const Color(0xFFFFFFFF).withValues(alpha: alpha);
      canvas.drawCircle(
        Offset(x, y),
        0.4 + random.nextDouble() * 0.5,
        paint,
      );
    }

    final ui.Picture picture = recorder.endRecording();
    try {
      return await picture.toImage(side.toInt(), side.toInt());
    } finally {
      picture.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);
    final ui.Image? image = _image;

    return ColoredBox(
      color: t.bg,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (image != null)
            IgnorePointer(
              child: RepaintBoundary(
                child: Opacity(
                  opacity: widget.opacity,
                  child: CustomPaint(painter: _GrainPainter(image)),
                ),
              ),
            ),
          widget.child,
        ],
      ),
    );
  }
}

class _GrainPainter extends CustomPainter {
  _GrainPainter(this.tile);

  final ui.Image tile;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }

    final double tileWidth = tile.width.toDouble();
    final double tileHeight = tile.height.toDouble();
    final Rect source = Rect.fromLTWH(0, 0, tileWidth, tileHeight);
    final Paint paint = Paint()
      ..isAntiAlias = false
      ..filterQuality = FilterQuality.none;

    for (double top = 0; top < size.height; top += tileHeight) {
      for (double left = 0; left < size.width; left += tileWidth) {
        canvas.drawImageRect(
          tile,
          source,
          Rect.fromLTWH(left, top, tileWidth, tileHeight),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_GrainPainter oldDelegate) => !identical(oldDelegate.tile, tile);
}
