import '../models/repeat.dart';
import '../models/task.dart';

/// 重复任务的下一次到期时间。
///
/// [due] 是上一次的到期时间，[now] 用来保证「下一次」一定在未来：
/// 手机放了两周没开，回来勾一次应该直接跳到下一次未来的时间，而不是补一堆过期的。
///
/// 时、分、秒保留 `due` 的取值；月末（31 号）会按当月天数收口。
DateTime? nextDue(DateTime due, Repeat repeat, {required DateTime now}) {
  if (repeat == Repeat.none) {
    return null;
  }

  DateTime candidate = due;
  // 上限只是防御死循环：一天一次的话 4000 天足够（约 11 年）
  for (int i = 0; i < 4000; i++) {
    candidate = _step(candidate, repeat);
    if (candidate.isAfter(now)) {
      return candidate;
    }
  }
  return candidate;
}

DateTime _step(DateTime from, Repeat repeat) {
  switch (repeat) {
    case Repeat.none:
      return from;
    case Repeat.daily:
      return DateTime(from.year, from.month, from.day + 1, from.hour, from.minute, from.second);
    case Repeat.weekdays:
      var next = DateTime(from.year, from.month, from.day + 1, from.hour, from.minute, from.second);
      while (next.weekday == DateTime.saturday || next.weekday == DateTime.sunday) {
        next = DateTime(next.year, next.month, next.day + 1, from.hour, from.minute, from.second);
      }
      return next;
    case Repeat.weekly:
      return DateTime(from.year, from.month, from.day + 7, from.hour, from.minute, from.second);
    case Repeat.monthly:
      // 月末收口：如果这次是当月最后一天（比如 1/31 → 2/28），下个月也取月末，
      // 否则「每月 31 号」会从 2 月起永久漂成 28 号
      final int lastDayThis = DateTime(from.year, from.month + 1, 0).day;
      final bool atMonthEnd = from.day == lastDayThis;
      final int nextMonth = from.month + 1;
      final int year = nextMonth > 12 ? from.year + 1 : from.year;
      final int month = nextMonth > 12 ? 1 : nextMonth;
      final int lastDay = DateTime(year, month + 1, 0).day;
      final int day = atMonthEnd ? lastDay : (from.day > lastDay ? lastDay : from.day);
      return DateTime(
        year,
        month,
        day,
        from.hour,
        from.minute,
        from.second,
      );
  }
}

/// 重复任务下一次的「到期时间」：没有 DueAt 的任务用现在往后推一个周期。
DateTime? nextDueForTask(Task task, {required DateTime now}) {
  final DateTime base = task.dueAt ?? now;
  return nextDue(base, task.repeat, now: now);
}
