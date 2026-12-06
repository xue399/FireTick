import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../theme/ft_theme.dart';
import '../theme/tokens.dart';
import '../theme/type.dart';

/// 月历：点某天筛到那天，再点一次取消。
///
/// 自己画，不引依赖。有任务的日期下面有个小点，今天套一圈，选中的填强调色。
class FtMonthCalendar extends StatelessWidget {
  const FtMonthCalendar({
    super.key,
    required this.month,
    required this.selected,
    required this.counts,
    required this.onPick,
    required this.onMonth,
  });

  /// 当前显示的月份（只用到年月）。
  final DateTime month;

  /// 选中的那天；null 表示不筛。
  final DateTime? selected;

  /// 「日期 → 当天任务数」，用来画小点。
  final Map<DateTime, int> counts;

  final ValueChanged<DateTime> onPick;

  /// 翻月：-1 上个月，+1 下个月。
  final ValueChanged<int> onMonth;

  static const List<String> _weekLabels = <String>['一', '二', '三', '四', '五', '六', '日'];

  static DateTime dayOf(DateTime value) => DateTime(value.year, value.month, value.day);

  @override
  Widget build(BuildContext context) {
    final Tint t = FtTheme.of(context);
    final DateTime first = DateTime(month.year, month.month, 1);
    final int leading = first.weekday - 1;
    final int days = DateTime(month.year, month.month + 1, 0).day;
    final DateTime today = dayOf(DateTime.now());

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              '${month.year} 年 ${month.month} 月',
              style: FtType.caption(t.inkSoft),
            ),
            const Spacer(),
            _arrow(t, Icons.chevron_left, () => onMonth(-1)),
            const SizedBox(width: FtSpace.xs),
            _arrow(t, Icons.chevron_right, () => onMonth(1)),
          ],
        ),
        const SizedBox(height: FtSpace.xs),
        Row(
          children: <Widget>[
            for (final String label in _weekLabels)
              Expanded(
                child: Center(
                  child: Text(label, style: FtType.caption(t.inkFaint)),
                ),
              ),
          ],
        ),
        const SizedBox(height: FtSpace.xxs),
        for (int row = 0; row < 6; row++)
          Row(
            children: <Widget>[
              for (int col = 0; col < 7; col++)
                Expanded(
                  child: _cell(
                    t: t,
                    day: row * 7 + col - leading + 1,
                    days: days,
                    month: month,
                    today: today,
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _arrow(Tint t, IconData icon, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(FtSpace.xs),
        child: Icon(icon, size: 16, color: t.inkSoft),
      ),
    );
  }

  Widget _cell({
    required Tint t,
    required int day,
    required int days,
    required DateTime month,
    required DateTime today,
  }) {
    if (day < 1 || day > days) {
      return const SizedBox(height: 34);
    }

    final DateTime date = DateTime(month.year, month.month, day);
    final bool isToday = date == today;
    final bool isSelected = selected != null && dayOf(selected!) == date;
    final bool hasTasks = (counts[date] ?? 0) > 0;

    final Color textColor = isSelected
        ? t.onAccent
        : (isToday ? t.accent : t.ink);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onPick(date),
      child: SizedBox(
        height: 34,
        child: Center(
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isSelected ? t.accent : Colors.transparent,
              border: isToday && !isSelected
                  ? Border.all(color: t.accent, width: 1.2)
                  : null,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(
                  '$day',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.1,
                    fontWeight: isToday || isSelected ? FontWeight.w600 : FontWeight.w400,
                    color: textColor,
                    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 1),
                Container(
                  width: 3,
                  height: 3,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: hasTasks
                        ? (isSelected ? t.onAccent : t.accent.withValues(alpha: 0.7))
                        : Colors.transparent,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
