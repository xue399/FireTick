import 'dart:ui' show FontFeature, PathMetric;

import 'package:flutter/material.dart';

import '../models/task.dart';
import '../theme/ft_theme.dart';
import '../theme/tokens.dart';
import '../theme/type.dart';
import 'ft_button.dart';
import 'ft_checkbox.dart';
import 'strike_text.dart';

/// 任务行：前导圆形勾选 / 主体标题 + 定时 / 后缀星标 + 计时 + 拖动手柄。
///
/// 手势：
/// - 长按整行任意位置 → 拖起（拖到别的任务上换顺序，拖到顶栏时钟或表盘上开始倒计时）；
/// - 双击整行 → 编辑任务；
/// - 左右滑 → 完成 / 删除（在 `FtSwipeRow` 里）。
class FtTaskRow extends StatelessWidget {
  const FtTaskRow({
    super.key,
    required this.task,
    required this.index,
    this.onToggleDone,
    this.onToggleImportant,
    this.onTimer,
    this.onEditDue,
    this.onEditSubtasks,
    this.onEditTitle,
    this.onDragStart,
    this.onDragMove,
    this.onDragEnd,
    this.selected,
    this.onSelect,
    this.showHandle = true,
    this.draggable = true,
    this.showDropBefore = false,
  });

  final Task task;
  final int index;
  final VoidCallback? onToggleDone;
  final VoidCallback? onToggleImportant;
  final VoidCallback? onTimer;

  /// 点定时小字（或没有定时时的「设置定时」）时回调：给已有任务改定时。
  final VoidCallback? onEditDue;

  /// 点子任务进度时回调：编辑子任务。
  final VoidCallback? onEditSubtasks;

  /// 多选模式下是否被选中；null 表示不处于多选模式。
  final bool? selected;

  /// 多选模式下点整行切换选中。
  final VoidCallback? onSelect;

  /// 双击整行时回调：编辑任务。
  final VoidCallback? onEditTitle;

  /// 拖动开始：页面用它让「时钟」落点提前亮起来。
  final VoidCallback? onDragStart;

  /// 拖动中：把手指的全局坐标交给页面，用来实时换顺序。
  final ValueChanged<Offset>? onDragMove;

  /// 拖动结束：页面借此落盘。
  final VoidCallback? onDragEnd;

  final bool showHandle;

  /// 是否支持长按拖起。
  final bool draggable;

  /// 拖动中：在这一行上方画一条 2px 落点线（绝对定位，不占高度、不推挤邻居）。
  final bool showDropBefore;

  @override
  Widget build(BuildContext context) {
    final t = FtTheme.of(context);
    final bool overdue = task.isOverdue;

    final Widget body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // 标题颜色跟着勾选走：320ms 插值到"已完成"的浅灰，而不是瞬间变
        TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: task.done ? t.inkFaint : t.ink),
          duration: FtMotion.of(context, FtMotion.stroke),
          curve: FtMotion.enterCurve,
          builder: (BuildContext context, Color? color, _) => FtStrikeText(
            text: task.title,
            struck: task.done,
            style: FtType.body(color ?? (task.done ? t.inkFaint : t.ink)),
          ),
        ),
        const SizedBox(height: 3),
        // 定时那一行始终在：没有定时时显示「设置定时」，点一下就能补上
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onEditDue?.call(),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                task.hasDue ? Icons.schedule : Icons.alarm_add,
                size: 11,
                color: overdue
                    ? t.accent
                    : t.inkFaint.withValues(alpha: task.hasDue ? 1 : 0.75),
              ),
              const SizedBox(width: 4),
              Text(
                task.hasDue ? task.dueLabel : '设置定时',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.2,
                  color: overdue
                      ? t.accent
                      : t.inkFaint.withValues(alpha: task.hasDue ? 1 : 0.75),
                  fontWeight: overdue ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
              if (task.repeats)
                Padding(
                  padding: const EdgeInsets.only(left: 5),
                  child: Icon(
                    Icons.repeat,
                    size: 10,
                    color: t.inkFaint.withValues(alpha: 0.8),
                  ),
                ),
              if (task.hasNote)
                Padding(
                  padding: const EdgeInsets.only(left: 5),
                  child: Icon(
                    Icons.notes,
                    size: 10,
                    color: t.inkFaint.withValues(alpha: 0.8),
                  ),
                ),
              if (overdue) ...<Widget>[
                const SizedBox(width: 5),
                Text(
                  '已过期',
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.2,
                    color: t.accent.withValues(alpha: 0.85),
                  ),
                ),
              ],
              if (task.hasSubtasks)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onEditSubtasks?.call(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: task.subtasksAllDone ? t.accentSoft : Colors.transparent,
                        borderRadius: BorderRadius.circular(FtRadius.full),
                        border: Border.all(
                          color: task.subtasksAllDone
                              ? t.accent.withValues(alpha: 0.55)
                              : t.line,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.checklist,
                            size: 10,
                            color: task.subtasksAllDone ? t.accent : t.inkFaint,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '${task.subtaskDone}/${task.subtasks.length}',
                            style: TextStyle(
                              fontSize: 10,
                              height: 1.2,
                              color: task.subtasksAllDone ? t.accent : t.inkSoft,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    final bool selecting = selected != null;

    final Widget row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: FtSpace.xxs),
        child: Row(
          children: <Widget>[
            FtCheckbox(
              value: selecting ? (selected ?? false) : task.done,
              onChanged: (_) =>
                  selecting ? onSelect?.call() : onToggleDone?.call(),
            ),
            const SizedBox(width: FtSpace.sm),
            Expanded(child: body),
            const SizedBox(width: FtSpace.xs),
            FtIconButton(
              icon: task.important ? Icons.star_rounded : Icons.star_outline_rounded,
              size: 32,
              iconSize: 19,
              tooltip: task.important ? '取消重要' : '标记重要',
              color: task.important ? t.accent : t.inkFaint.withValues(alpha: 0.75),
              onTap: () => onToggleImportant?.call(),
            ),
            FtIconButton(
              icon: Icons.timer_outlined,
              size: 32,
              iconSize: 18,
              tooltip: '按定时计时',
              color: task.hasDue ? t.accent.withValues(alpha: 0.9) : t.inkFaint.withValues(alpha: 0.5),
              onTap: () => onTimer?.call(),
            ),
            if (showHandle && !selecting)
              Semantics(
                label: '拖动排序',
                child: ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.only(left: FtSpace.xs, right: FtSpace.xs),
                    child: Icon(
                      Icons.drag_indicator,
                      size: 18,
                      color: t.inkFaint.withValues(alpha: 0.6),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    // 落点线：绝对定位叠在行上方，不占高度，所以不会在拖动时推挤邻居
    final Widget content = showDropBefore
        ? Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              row,
              Positioned(
                left: 0,
                right: 0,
                top: -1,
                child: IgnorePointer(
                  child: Container(
                    height: 2,
                    decoration: BoxDecoration(
                      color: t.accent,
                      borderRadius: BorderRadius.circular(FtRadius.full),
                    ),
                  ),
                ),
              ),
            ],
          )
        : row;

    // 多选模式：整行点一下切换选中，不拖、不滑
    if (selecting) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onSelect,
        child: content,
      );
    }

    if (!draggable) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: onEditTitle,
        child: content,
      );
    }

    return LongPressDraggable<Task>(
      data: task,
      delay: const Duration(milliseconds: 400),
      hapticFeedbackOnStart: true,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: _TaskDragFeedback(task: task, tint: t),
      // 原位留一个虚线框占位：高度不变，所以整列不会塌一下再弹回来
      childWhenDragging: _DragPlaceholder(tint: t),
      onDragStarted: onDragStart,
      onDragUpdate: onDragMove == null
          ? null
          : (DragUpdateDetails details) => onDragMove!(details.globalPosition),
      onDragEnd: (_) => onDragEnd?.call(),
      // opaque：行内空白处（标题两侧、行上下留白）长按也能拖起，
      // 而不只是压在文字或星标上
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: onEditTitle,
        child: content,
      ),
    );
  }
}

/// 拖动时原位留下的虚线占位。
class _DragPlaceholder extends StatelessWidget {
  const _DragPlaceholder({required this.tint});

  final Tint tint;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: FtSpace.xxs),
      child: SizedBox(
        height: 48,
        child: CustomPaint(
          painter: _DashedBoxPainter(
            color: tint.accent.withValues(alpha: 0.38),
            radius: FtRadius.sm,
          ),
        ),
      ),
    );
  }
}

class _DashedBoxPainter extends CustomPainter {
  _DashedBoxPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = color;
    final RRect box = RRect.fromRectAndRadius(
      Rect.fromLTWH(0.6, 0.6, size.width - 1.2, size.height - 1.2),
      Radius.circular(radius),
    );
    final Path path = Path()..addRRect(box);
    for (final PathMetric metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final double next = distance + 5;
        final double end = next.clamp(0.0, metric.length).toDouble();
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance = next + 4;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBoxPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

/// 拖动时跟着手指走的小卡片。
class _TaskDragFeedback extends StatelessWidget {
  const _TaskDragFeedback({required this.task, required this.tint});

  final Task task;
  final Tint tint;

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      offset: const Offset(-110, -24),
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 220,
          padding: const EdgeInsets.symmetric(
            horizontal: FtSpace.md,
            vertical: FtSpace.sm,
          ),
          decoration: BoxDecoration(
            color: tint.surface,
            borderRadius: BorderRadius.circular(FtRadius.md),
            border: Border.all(color: tint.line),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: tint.shadow,
                blurRadius: 22,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            children: <Widget>[
              Icon(Icons.drag_indicator, size: 16, color: tint.accent),
              const SizedBox(width: FtSpace.sm),
              Expanded(
                child: Text(
                  task.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: tint.ink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
