import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// 一次入场的时间轴：**一个** controller 驱动整组，子项按 [index] 错开。
///
/// 为什么不用「每行一个 controller + Future.delayed」：
/// - 20 行就是 20 个 Ticker 和 20 个墙钟定时器，低端机上掉帧；
/// - 延迟走的是真实时间，列表在第 3 帧被重建时各行会自己漂移；
/// - 系统「减少动画」时没有一个统一的地方可以关掉。
///
/// 只负责**第一次出现**：后来插入的行交给 [FtDropIn]。让新行复用整组时间轴会
/// 等前面全部演完才动，反而更慢。
class FtCascadeScope extends StatefulWidget {
  const FtCascadeScope({
    super.key,
    required this.itemCount,
    required this.child,
    this.delay = Duration.zero,
    this.itemDuration = FtMotion.enter,
    this.stagger = FtMotion.stagger,
    this.staggerLimit = FtMotion.staggerLimit,
  });

  /// 组里有多少项（决定总时长）。
  final int itemCount;

  final Widget child;

  /// 整组开始前的等待。
  final Duration delay;

  /// 单项从 0 到 1 花多久。
  final Duration itemDuration;

  /// 相邻两项的间隔。
  final Duration stagger;

  /// 只错开前几项，再往后的同时进场（长列表不拖沓）。
  final int staggerLimit;

  static FtCascadeScopeState? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CascadeInherited>()?.state;

  @override
  State<FtCascadeScope> createState() => FtCascadeScopeState();
}

class FtCascadeScopeState extends State<FtCascadeScope> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  bool _started = false;

  /// 实际错开的项数（不超过 [FtCascadeScope.staggerLimit]）。
  int get _spread {
    final int last = widget.itemCount - 1;
    if (last <= 0) {
      return 0;
    }
    return last > widget.staggerLimit ? widget.staggerLimit : last;
  }

  Duration get _total => widget.delay + widget.stagger * _spread + widget.itemDuration;

  @override
  void initState() {
    super.initState();
    // 至少留一帧，避免 itemCount 为 0 时 duration 为 0 触发断言
    final Duration total = _total.inMilliseconds <= 0 ? const Duration(milliseconds: 1) : _total;
    _controller = AnimationController(vsync: this, duration: total);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      return;
    }
    _started = true;
    // 系统要求减少动画：直接落在终态，不启动 Ticker
    if (FtMotion.reduced(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void didUpdateWidget(covariant FtCascadeScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    final Duration total = _total.inMilliseconds <= 0 ? const Duration(milliseconds: 1) : _total;
    _controller.duration = total;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Animation<double> get animation => _controller;

  bool get finished => _controller.value >= 1;

  /// 第 [index] 项当前的局部进度（已过 [FtMotion.enterCurve]）。
  double progressFor(int index) {
    final int spread = _spread;
    final int capped = index < 0 ? 0 : (index > spread ? spread : index);
    final int totalMs = _controller.duration?.inMilliseconds ?? 0;
    if (totalMs <= 0) {
      return 1;
    }
    final double begin =
        (widget.delay + widget.stagger * capped).inMilliseconds / totalMs;
    final double end = (begin + widget.itemDuration.inMilliseconds / totalMs).clamp(0.0, 1.0);
    final double span = end - begin;
    if (span <= 0) {
      return 1;
    }
    final double t = ((_controller.value - begin) / span).clamp(0.0, 1.0);
    return FtMotion.enterCurve.transform(t);
  }

  @override
  Widget build(BuildContext context) {
    return _CascadeInherited(state: this, child: widget.child);
  }
}

class _CascadeInherited extends InheritedWidget {
  const _CascadeInherited({required this.state, required super.child});

  final FtCascadeScopeState state;

  @override
  bool updateShouldNotify(_CascadeInherited oldWidget) => !identical(state, oldWidget.state);
}

/// 组里的一项：按 [index] 从共享时间轴取自己那段，做位移 + 淡入。
class FtCascadeItem extends StatefulWidget {
  const FtCascadeItem({
    super.key,
    required this.index,
    required this.child,
    this.offset = FtMotion.rise,
    this.fade = true,
  });

  final int index;
  final Widget child;

  /// 起始时向下位移多少（正数从下往上浮）。
  final double offset;

  final bool fade;

  @override
  State<FtCascadeItem> createState() => _FtCascadeItemState();
}

class _FtCascadeItemState extends State<FtCascadeItem> {
  FtCascadeScopeState? _scope;

  void _tick() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final FtCascadeScopeState? next = FtCascadeScope.maybeOf(context);
    if (identical(next, _scope)) {
      return;
    }
    _scope?.animation.removeListener(_tick);
    _scope = next;
    _scope?.animation.addListener(_tick);
  }

  @override
  void dispose() {
    _scope?.animation.removeListener(_tick);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final FtCascadeScopeState? scope = _scope;
    if (scope == null || scope.finished || FtMotion.reduced(context)) {
      return widget.child;
    }
    final double t = scope.progressFor(widget.index);
    Widget content = Transform.translate(
      offset: Offset(0, (1 - t) * widget.offset),
      child: widget.child,
    );
    if (widget.fade) {
      content = Opacity(opacity: t.clamp(0.0, 1.0), child: content);
    }
    return content;
  }
}

/// 单独一项的入场（没有 [FtCascadeScope] 时用，比如新增的任务行）。
///
/// 和旧的 `FtFlowIn` 的区别：不再用 `Future.delayed` 等延迟，延迟做在同一个
/// controller 的时长里，重建、热重载都不会漂。
class FtDropIn extends StatefulWidget {
  const FtDropIn({
    super.key,
    required this.child,
    this.offset = -14,
    this.delay = Duration.zero,
    this.duration = FtMotion.enter,
  });

  final Widget child;

  /// 起始位移（负数 = 从上方落下）。
  final double offset;

  final Duration delay;
  final Duration duration;

  @override
  State<FtDropIn> createState() => _FtDropInState();
}

class _FtDropInState extends State<FtDropIn> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  bool _started = false;

  Duration get _total => widget.delay + widget.duration;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      return;
    }
    _started = true;
    _controller.duration = _total;
    if (FtMotion.reduced(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (FtMotion.reduced(context)) {
      return widget.child;
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        final int totalMs = _total.inMilliseconds;
        final int delayMs = widget.delay.inMilliseconds;
        if (totalMs <= 0) {
          return child!;
        }
        final double raw = _controller.value * totalMs;
        final double carveMs = (totalMs - delayMs).toDouble();
        final double t = carveMs <= 0
            ? 1
            : ((raw - delayMs) / carveMs).clamp(0.0, 1.0);
        final double curved = FtMotion.enterCurve.transform(t);
        return Opacity(
          opacity: curved,
          child: Transform.translate(
            offset: Offset(0, (1 - curved) * widget.offset),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// 页面级的一条总时间轴：用毫秒窗口给各处切「槽」。
///
/// 日期、标题、输入框、列表各占一段，共用一个 controller——所以总时长是确定的
/// （1.1s 内落定），而不是几个 `Future.delayed` 拼出来的大概值。
class FtTimelineScope extends StatefulWidget {
  const FtTimelineScope({
    super.key,
    required this.total,
    required this.child,
  });

  final Duration total;
  final Widget child;

  static FtTimelineScopeState? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_TimelineInherited>()?.state;

  @override
  State<FtTimelineScope> createState() => FtTimelineScopeState();
}

class FtTimelineScopeState extends State<FtTimelineScope>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller = AnimationController(
    vsync: this,
    duration: widget.total,
  );
  final Map<int, CurvedAnimation> _slots = <int, CurvedAnimation>{};
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      return;
    }
    _started = true;
    if (FtMotion.reduced(context)) {
      controller.value = 1;
    } else {
      controller.forward();
    }
  }

  @override
  void dispose() {
    for (final CurvedAnimation slot in _slots.values) {
      slot.dispose();
    }
    _slots.clear();
    controller.dispose();
    super.dispose();
  }

  /// 取 [beginMs, endMs] 这一段（父级时间轴上的绝对毫秒）。
  Animation<double> slot(
    int beginMs,
    int endMs, {
    Curve curve = FtMotion.enterCurve,
  }) {
    final int totalMs = widget.total.inMilliseconds;
    final int key = Object.hash(beginMs, endMs, curve);
    return _slots.putIfAbsent(key, () {
      double begin = totalMs <= 0 ? 0 : beginMs / totalMs;
      double end = totalMs <= 0 ? 1 : endMs / totalMs;
      begin = begin.clamp(0.0, 1.0);
      end = end.clamp(0.0, 1.0);
      if (end <= begin) {
        end = (begin + 0.01).clamp(0.0, 1.0);
        begin = end - 0.01;
      }
      return CurvedAnimation(
        parent: controller,
        curve: Interval(begin.clamp(0.0, 1.0), end.clamp(0.0, 1.0), curve: curve),
      );
    });
  }

  void replay() {
    if (FtMotion.reduced(context)) {
      return;
    }
    controller.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return _TimelineInherited(state: this, child: widget.child);
  }
}

class _TimelineInherited extends InheritedWidget {
  const _TimelineInherited({required this.state, required super.child});

  final FtTimelineScopeState state;

  @override
  bool updateShouldNotify(_TimelineInherited oldWidget) => !identical(state, oldWidget.state);
}

/// 用总时间轴上的一段窗口做「上浮 + 淡入」。
///
/// 没有 [FtTimelineScope]（或系统要求减少动画）时直接显示，不会留在半透明态。
class FtTimelineAppear extends StatelessWidget {
  const FtTimelineAppear({
    super.key,
    required this.beginMs,
    required this.endMs,
    required this.child,
    this.offset = 12,
  });

  final int beginMs;
  final int endMs;
  final Widget child;
  final double offset;

  @override
  Widget build(BuildContext context) {
    final FtTimelineScopeState? scope = FtTimelineScope.maybeOf(context);
    if (scope == null || FtMotion.reduced(context)) {
      return child;
    }
    final Animation<double> slot = scope.slot(beginMs, endMs);
    return AnimatedBuilder(
      animation: slot,
      builder: (BuildContext context, Widget? child) {
        final double t = slot.value.clamp(0.0, 1.0);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * offset),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}
