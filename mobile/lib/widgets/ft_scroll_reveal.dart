import 'package:flutter/material.dart';

/// 滚动时「进入视口」的可见度：露出越多，越不透明、越接近原尺寸。
///
/// 灵感来自 Wonderous 的 `ScalingListItem`（那边是 1.35 → 1）。任务行只有
/// 52px，放大到 1.35 会像放大镜，所以这里只给 1.0 → 1.015，主体仍是淡入。
///
/// [listen] 一般是页面级 `ValueNotifier<double>`（滚动偏移），一帧只读一次
/// render box，代价是 O(深度)；为了不把 30 行全算一遍，调用方只给前几行挂。
class FtScrollReveal extends StatefulWidget {
  const FtScrollReveal({
    super.key,
    required this.listen,
    required this.child,
    this.minOpacity = 0.55,
    this.maxScale = 1.015,
    this.threshold = 0.5,
  });

  final Listenable listen;
  final Widget child;

  /// 完全没露出来时的不透明度（不是 0：一进屏就整行淡入会显得"闪"）。
  final double minOpacity;

  final double maxScale;

  /// 露出多少比例算「看全了」。
  final double threshold;

  @override
  State<FtScrollReveal> createState() => _FtScrollRevealState();
}

class _FtScrollRevealState extends State<FtScrollReveal> {
  double _visible = 1;
  bool _listening = false;

  /// 屏幕高度在依赖变化时缓存：滚动回调里不能再去 dependOnInheritedWidget。
  double _screenHeight = 0;

  @override
  void initState() {
    super.initState();
    // 首次布局后再量：否则折叠线下方那几行会先满亮、滚动时才突然变暗
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final double next = _measure();
      if (next != _visible) {
        setState(() => _visible = next);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _screenHeight = MediaQuery.sizeOf(context).height;
    if (_listening) {
      return;
    }
    _listening = true;
    widget.listen.addListener(_tick);
  }

  @override
  void didUpdateWidget(covariant FtScrollReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listen != widget.listen) {
      oldWidget.listen.removeListener(_tick);
      widget.listen.addListener(_tick);
    }
  }

  @override
  void dispose() {
    widget.listen.removeListener(_tick);
    super.dispose();
  }

  void _tick() {
    if (!mounted) {
      return;
    }
    setState(() => _visible = _measure());
  }

  /// 读自己的位置算露出比例。拿不到 render box 时按"已看全"处理。
  double _measure() {
    final RenderObject? object = context.findRenderObject();
    if (object is! RenderBox || !object.hasSize || !object.attached) {
      return 1;
    }
    final double screenHeight = _screenHeight;
    final double top = object.localToGlobal(Offset.zero).dy;
    final double height = object.size.height;
    if (height <= 0) {
      return 1;
    }
    final double visible = ((screenHeight - top) / height).clamp(0.0, 1.0);
    return visible;
  }

  @override
  Widget build(BuildContext context) {
    // 首次构建不要立刻跳成半透明：先按"已看全"渲染一帧
    final double visible = _visible;
    final double t = (visible / widget.threshold).clamp(0.0, 1.0);
    final double opacity = widget.minOpacity + (1 - widget.minOpacity) * t;
    final double scale = 1 + (widget.maxScale - 1) * t;

    if (opacity >= 1 && scale >= 1) {
      return widget.child;
    }
    return Opacity(
      opacity: opacity,
      child: Transform.scale(
        scale: scale,
        alignment: Alignment.centerLeft,
        child: widget.child,
      ),
    );
  }
}
