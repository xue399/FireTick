import 'package:firetick_mobile/models/repeat.dart';
import 'package:firetick_mobile/services/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // 2026-12-06 是星期日
  final DateTime now = DateTime(2026, 12, 6, 10, 0);

  test('不重复没有下一次', () {
    expect(nextDue(DateTime(2026, 12, 6, 9), Repeat.none, now: now), isNull);
  });

  test('每天：已经过点的今天不算，跳到明天', () {
    expect(
      nextDue(DateTime(2026, 12, 6, 9), Repeat.daily, now: now),
      DateTime(2026, 12, 7, 9),
    );
  });

  test('每天：很久没开，也只给一个未来的', () {
    expect(
      nextDue(DateTime(2026, 1, 1, 9), Repeat.daily, now: now),
      DateTime(2026, 12, 7, 9),
    );
  });

  test('工作日：跳过周末', () {
    // 周五的活，周日回来勾，下一次是周一
    expect(
      nextDue(DateTime(2026, 12, 4, 9), Repeat.weekdays, now: now),
      DateTime(2026, 12, 7, 9),
    );
  });

  test('每周：加七天', () {
    expect(
      nextDue(DateTime(2026, 11, 29, 9), Repeat.weekly, now: now),
      DateTime(2026, 12, 13, 9),
    );
  });

  test('每月：31 号遇到短月收口', () {
    expect(
      nextDue(DateTime(2026, 1, 31, 9), Repeat.monthly, now: DateTime(2026, 2, 1)),
      DateTime(2026, 2, 28, 9),
    );
  });

  test('每月：12 月接 1 月', () {
    expect(
      nextDue(DateTime(2026, 12, 31, 9), Repeat.monthly, now: DateTime(2027, 1, 1)),
      DateTime(2027, 1, 31, 9),
    );
  });

  test('每月：月末被短月收口后，长月要回到月末（不永久漂成 28）', () {
    expect(
      nextDue(DateTime(2026, 2, 28, 9), Repeat.monthly, now: DateTime(2026, 3, 1)),
      DateTime(2026, 3, 31, 9),
    );
  });
}
