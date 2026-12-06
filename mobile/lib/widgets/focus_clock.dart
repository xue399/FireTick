import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/task.dart';
import '../services/timer_controller.dart';
import '../theme/ft_theme.dart';
import '../theme/tokens.dart';
import '../theme/type.dart';
import 'countdown_ring.dart';
import 'ft_button.dart';

/// 专注模式：时钟铺满整屏，只露出它正在倒计时的那条任务。
///
/// 两级形态：
/// - **专注**：任务名在表盘上方（两行省略、点开全文），下面是表盘和操作；
/// - **完全全屏**：点表盘进入，任务、按钮、顶栏全部消失，只剩时钟和倒计时。
///   再点一下回到专注；返回键也先退回专注。
///
/// 手动计时（没有关联任务）时不显示引导文案：一开跑就只剩时钟。
class FtFocusClock extends StatefulWidget {
  const FtFocusClock({
    super.key,
    required this.controller,
    required this.onExit,
    required this.immersive,
    required this.onToggleImmersive,
    this.task,
  });

  final TimerController controller;
  final VoidCallback onExit;
  final bool immersive;
  final VoidCallback onToggleImmersive;

  /// 页面侧保留的任务引用（比 controller 里的关联更可靠）。
  final Task? task;

  @override
  State<FtFocusClock> createState() => _FtFocusClockState();
}

class _FtFocusClockState extends State<FtFocusClock> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final Tint t = FtTheme.of(context);

    return AnimatedBuilder(
      animation: widget.controller,
      builder: (BuildContext context, _) {
        return ColoredBox(
          color: t.bg,
          child: SafeArea(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                if (widget.immersive) {
                  return _buildImmersive(constraints);
                }
                return _buildFocus(t, constraints);
              },
            ),
          ),
        );
      },
    );
  }

  // ---- 完全全屏：只有时钟 ----

  Widget _buildImmersive(BoxConstraints constraints) {
    final double side = math
        .min(constraints.maxWidth * 0.9, constraints.maxHeight * 0.62)
        .clamp(160.0, 520.0)
        .toDouble();

    // 只有时钟 + 暂停/继续 + 重置；任务、顶栏、退出按钮都不显示
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: Semantics(
            button: true,
            label: '退出全屏时钟',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onToggleImmersive,
              child: Center(
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: side),
                  duration: FtMotion.of(context, FtMotion.enter),
                  curve: FtMotion.enterCurve,
                  builder: (BuildContext context, double size, _) {
                    return FtCountdownRing(
                      size: size,
                      ratio: _ratio,
                      strokeWidth: 12,
                      showTicks: true,
                      child: FtCountdownDisplay(
                        time: widget.controller.label,
                        badge: widget.controller.needsDate
                            ? widget.controller.dateBadge
                            : null,
                        caption: _caption,
                        timeSize: (size * 0.14).clamp(20.0, 60.0).toDouble(),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: FtSpace.md),
        _buildActions(),
        const SizedBox(height: FtSpace.xxl),
      ],
    );
  }

  // ---- 专注：任务 + 表盘 + 操作 ----

  Widget _buildFocus(Tint t, BoxConstraints constraints) {
    final bool compact = constraints.maxHeight < 640;
    final double baseRing = math
        .min(
          constraints.maxWidth * 0.74,
          constraints.maxHeight * (compact ? 0.42 : 0.5),
        )
        .clamp(140.0, 420.0)
        .toDouble();
    // 展开全文时把表盘让小一档，给文字腾地方
    final double ring = _expanded
        ? (baseRing * 0.66).clamp(110.0, 420.0).toDouble()
        : baseRing;

    // 只有"按截止时间起的倒计时"才有任务；手拨表盘（deadline 为空）不显示任务
    final Task? task =
        widget.controller.deadline != null ? (widget.task ?? widget.controller.linkedTask) : null;

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: FtSpace.xxl,
          vertical: compact ? FtSpace.md : FtSpace.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _buildTopBar(t),
            SizedBox(height: compact ? FtSpace.sm : FtSpace.lg),
            _buildTask(t, task, compact),
            SizedBox(height: compact ? FtSpace.md : FtSpace.lg),
            Semantics(
              button: true,
              label: '只显示时钟',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onToggleImmersive,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: ring),
                  duration: FtMotion.of(context, FtMotion.enter),
                  curve: FtMotion.enterCurve,
                  builder: (BuildContext context, double size, _) {
                    return FtCountdownRing(
                      size: size,
                      ratio: _ratio,
                      strokeWidth: compact ? 8 : 10,
                      showTicks: !compact,
                      child: FtCountdownDisplay(
                        time: widget.controller.label,
                        badge: widget.controller.needsDate
                            ? widget.controller.dateBadge
                            : null,
                        caption: _caption,
                        timeSize: (size * 0.13).clamp(18.0, 46.0).toDouble(),
                      ),
                    );
                  },
                ),
              ),
            ),
            SizedBox(height: compact ? FtSpace.md : FtSpace.xl),
            _buildActions(),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(Tint t) {
    return Row(
      children: <Widget>[
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text('专注', style: FtType.caption(t.inkSoft)),
        const Spacer(),
        FtIconButton(
          icon: Icons.close,
          tooltip: '退出专注',
          onTap: widget.onExit,
        ),
      ],
    );
  }

  /// 任务信息：标题两行省略、点击展开全文；没有任务时只在"还没开始"时给引导。
  Widget _buildTask(Tint t, Task? task, bool compact) {
    if (task == null) {
      // 手动计时已经开跑（或暂停中）：提示消失，只剩时钟
      final bool started = widget.controller.running ||
          widget.controller.remaining != widget.controller.total;
      if (started) {
        return const SizedBox.shrink();
      }
      return Text(
        '把任务拖到时钟上，专注时只显示它',
        textAlign: TextAlign.center,
        style: FtType.caption(t.inkFaint),
      );
    }

    final List<Widget> meta = <Widget>[];
    if (task.hasDue) {
      meta.add(Text(
        '截止 ${task.dueLabel}',
        textAlign: TextAlign.center,
        style: FtType.caption(t.inkSoft),
      ));
    }
    if (task.hasSubtasks) {
      meta.add(Text(
        '子任务 ${task.subtaskDone}/${task.subtasks.length}',
        textAlign: TextAlign.center,
        style: FtType.caption(t.inkFaint),
      ));
    }
    if (!compact && task.hasNote) {
      meta.add(Text(
        task.note.trim(),
        textAlign: TextAlign.center,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: FtType.caption(t.inkSoft),
      ));
    }

    return Semantics(
      button: true,
      label: _expanded ? '收起任务全文' : '展开任务全文',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _expanded = !_expanded),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            AnimatedSize(
              duration: FtMotion.of(context, FtMotion.enter),
              curve: FtMotion.enterCurve,
              alignment: Alignment.topCenter,
              child: Text(
                task.title,
                textAlign: TextAlign.center,
                maxLines: _expanded ? null : 2,
                overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
                style: FtType.title(t.ink),
              ),
            ),
            const SizedBox(height: FtSpace.xxs),
            Icon(
              _expanded ? Icons.expand_less : Icons.expand_more,
              size: 15,
              color: t.inkFaint,
            ),
            if (meta.isNotEmpty) ...<Widget>[
              const SizedBox(height: FtSpace.xxs),
              ...meta,
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildActions() {
    final bool finished = widget.controller.remaining <= Duration.zero;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        FtButton(
          label: finished ? '重新开始' : (widget.controller.running ? '暂停' : '继续'),
          icon: finished
              ? Icons.refresh
              : (widget.controller.running ? Icons.pause : Icons.play_arrow),
          onPressed: widget.controller.toggle,
        ),
        const SizedBox(width: FtSpace.sm),
        FtButton(
          label: '重置',
          tone: FtButtonTone.ghost,
          onPressed: widget.controller.reset,
        ),
      ],
    );
  }

  double get _ratio {
    final int total = widget.controller.total.inMilliseconds;
    if (total <= 0) {
      return 0;
    }
    return (widget.controller.remaining.inMilliseconds / total).clamp(0.0, 1.0);
  }

  String get _caption {
    if (widget.controller.remaining <= Duration.zero) {
      return '已结束';
    }
    return widget.controller.running ? '专注中' : '已暂停';
  }
}
