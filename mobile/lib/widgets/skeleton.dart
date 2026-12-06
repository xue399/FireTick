import 'package:flutter/material.dart';

import '../theme/ft_theme.dart';
import '../theme/tokens.dart';

/// 骨架屏色块：圆角 + 呼吸动画，用于数据还没读出来的时候。
class FtSkeletonBox extends StatefulWidget {
  const FtSkeletonBox({
    super.key,
    required this.height,
    this.width,
    this.radius = FtRadius.sm,
  });

  final double height;
  final double? width;
  final double radius;

  @override
  State<FtSkeletonBox> createState() => _FtSkeletonBoxState();
}

class _FtSkeletonBoxState extends State<FtSkeletonBox> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      return;
    }
    _started = true;
    // 系统要求减少动画：停成一块静态浅灰（不是纯白，否则像没画出来）
    if (!FtMotion.reduced(context)) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);

    if (FtMotion.reduced(context)) {
      return Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: t.divider,
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      );
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        final double value = Curves.easeInOut.transform(_controller.value);
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: Color.lerp(t.divider, t.line, value),
            borderRadius: BorderRadius.circular(widget.radius),
          ),
        );
      },
    );
  }
}

/// 3 行任务占位：圆形勾选位 + 标题条 + 定时条。
class FtSkeletonList extends StatelessWidget {
  const FtSkeletonList({super.key, this.rows = 3});

  final int rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        for (int i = 0; i < rows; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: FtSpace.md),
            child: Row(
              children: <Widget>[
                const FtSkeletonBox(width: 22, height: 22, radius: FtRadius.full),
                const SizedBox(width: FtSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      FtSkeletonBox(height: 13, width: 150 + (i * 40).toDouble()),
                      const SizedBox(height: FtSpace.sm),
                      const FtSkeletonBox(height: 10, width: 76),
                    ],
                  ),
                ),
                const SizedBox(width: FtSpace.md),
                const FtSkeletonBox(width: 32, height: 16),
              ],
            ),
          ),
      ],
    );
  }
}
