import 'package:flutter/material.dart';

import '../models/task.dart';
import '../theme/tokens.dart';
import '../theme/type.dart';
import 'heatmap.dart';

/// 完成情况：本周、连续天数、逾期，加一张 12 周热力图。
///
/// 数据来自每个任务的 `DoneAt`——这一版才开始记，所以老任务不会出现在图里。
class FtStatsSheet extends StatelessWidget {
  const FtStatsSheet({super.key, required this.tint, required this.tasks});

  final Tint tint;
  final List<Task> tasks;

  @override
  Widget build(BuildContext context) {
    final Tint t = tint;
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime monday = today.subtract(Duration(days: today.weekday - 1));

    final Map<DateTime, int> byDay = <DateTime, int>{};
    int total = 0;
    int thisWeek = 0;
    for (final Task task in tasks) {
      final DateTime? doneAt = task.doneAt;
      if (doneAt == null) {
        continue;
      }
      total++;
      final DateTime day = DateTime(doneAt.year, doneAt.month, doneAt.day);
      byDay[day] = (byDay[day] ?? 0) + 1;
      if (!day.isBefore(monday)) {
        thisWeek++;
      }
    }

    final int overdue = tasks.where((Task task) => task.isOverdue).length;
    final int todayCount = byDay[today] ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            _figure(t, '$thisWeek', '本周完成'),
            _figure(t, '${_streak(byDay, today)}', '连续天数'),
            _figure(t, '$todayCount', '今天'),
            _figure(t, '$overdue', '逾期', highlight: overdue > 0),
          ],
        ),
        const SizedBox(height: FtSpace.lg),
        Text('最近 12 周', style: FtType.caption(t.inkFaint)),
        const SizedBox(height: FtSpace.sm),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: FtHeatmap(days: byDay),
        ),
        const SizedBox(height: FtSpace.md),
        Row(
          children: <Widget>[
            Text('少', style: FtType.caption(t.inkFaint)),
            const SizedBox(width: FtSpace.xs),
            for (final double alpha in <double>[0, 0.28, 0.48, 0.72, 1])
              Padding(
                padding: const EdgeInsets.only(right: 3),
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: alpha == 0 ? t.line : t.accent.withValues(alpha: alpha),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            const SizedBox(width: FtSpace.xs),
            Text('多', style: FtType.caption(t.inkFaint)),
            const Spacer(),
            Text('累计 $total 条', style: FtType.caption(t.inkFaint)),
          ],
        ),
        const SizedBox(height: FtSpace.sm),
        Text(
          '从这一版开始记录完成时间，之前的任务不会出现在图里。',
          style: FtType.caption(t.inkFaint.withValues(alpha: 0.8)),
        ),
      ],
    );
  }

  Widget _figure(Tint t, String value, String label, {bool highlight = false}) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            value,
            style: FtType.mono(highlight ? t.accent : t.ink, size: 24),
          ),
          const SizedBox(height: 2),
          Text(label, style: FtType.caption(t.inkFaint)),
        ],
      ),
    );
  }

  /// 连续完成天数：从今天（或昨天）往前数，断一天就停。
  int _streak(Map<DateTime, int> byDay, DateTime today) {
    int streak = 0;
    DateTime cursor = today;
    if ((byDay[today] ?? 0) == 0) {
      // 今天还没完成不算断，从昨天开始数
      cursor = today.subtract(const Duration(days: 1));
    }
    while ((byDay[cursor] ?? 0) > 0) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }
}
