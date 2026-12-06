import 'package:flutter/material.dart';

import '../theme/ft_theme.dart';
import '../theme/tokens.dart';

/// 完成热力图：最近 [weeks] 周，一列一周、一行一个工作日。
///
/// [days] 是「日期 → 当天完成数」，键只用到年月日。
class FtHeatmap extends StatelessWidget {
  const FtHeatmap({
    super.key,
    required this.days,
    this.weeks = 12,
    this.cell = 12,
    this.gap = 3,
  });

  final Map<DateTime, int> days;
  final int weeks;
  final double cell;
  final double gap;

  int _countOf(DateTime day) => days[DateTime(day.year, day.month, day.day)] ?? 0;

  Color _colorFor(int count, Tint t) {
    if (count <= 0) {
      return t.line;
    }
    final double alpha = switch (count) {
      1 => 0.28,
      2 => 0.48,
      3 => 0.72,
      _ => 1.0,
    };
    return t.accent.withValues(alpha: alpha);
  }

  @override
  Widget build(BuildContext context) {
    final Tint t = FtTheme.of(context);
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    // 从这周周一往前推 (weeks-1) 周
    final DateTime thisMonday = today.subtract(Duration(days: today.weekday - 1));
    final DateTime start = thisMonday.subtract(Duration(days: (weeks - 1) * 7));

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (int w = 0; w < weeks; w++)
          Padding(
            padding: EdgeInsets.only(right: gap),
            child: Column(
              children: <Widget>[
                for (int d = 0; d < 7; d++)
                  Padding(
                    padding: EdgeInsets.only(bottom: gap),
                    child: _cell(
                      color: _colorFor(
                        _countOf(start.add(Duration(days: w * 7 + d))),
                        t,
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _cell({required Color color}) {
    return Container(
      width: cell,
      height: cell,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(3),
      ),
    );
  }
}
