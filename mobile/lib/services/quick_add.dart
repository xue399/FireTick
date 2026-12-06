import 'dart:math' as math;

import '../models/repeat.dart';

/// 快速添加解析出来的一份草稿。
class QuickDraft {
  const QuickDraft({
    required this.title,
    this.important = false,
    this.dueAt,
    this.hasTime = false,
    this.repeat,
  });

  final String title;
  final bool important;
  final DateTime? dueAt;

  /// 用户是否**明确写了时刻**（`9 点` / `下午` / `30 分钟后`）。
  ///
  /// 只有日期时（「明天」）为 false：这时 [dueAt] 落在当天 08:00，
  /// 语义是"当天之内"，界面上只显示日期、不显示时刻。
  final bool hasTime;

  /// 从「每周三」这类说法里识别出来的重复规则；没写就是 null。
  final Repeat? repeat;

  /// 有没有解析出别的东西（用来决定要不要显示预览）。
  bool get hasMeta => important || dueAt != null || repeat != null;
}

/// 中文自然语言快速添加：`明天 9 点交周报 !重要`。
///
/// 纯本地正则，不联网、不加依赖。认得的写法：
/// - 强调：`!` / `!重要` / `！`
/// - 日期：`今天 今日 明天 明日 后天 大后天`、`周一…周日/周天`、`下周X`、
///   `12月24日`、`12-24`、`12/24`、`2026-12-24`
/// - 时刻：`9:30`、`9点`、`9点半`、`上午9点`、`下午3点`、`晚上8点`
/// - 只写时段：`明天下午`（= 15:00）、`明早`（= 第二天 08:00）、`今晚`（= 今天 20:00）
/// - 相对：`30分钟后`、`2小时后`、`半小时后`
///
/// 默认值的规则（这次专门修过）：
/// - **只写日期**：未来的日子默认早上 08:00；已经过去的日子停在当天 00:00，
///   不猜时刻也不推到明年，标签上只显示「明天 / 12-01」；
///   以前一律补 18:00，导致输入「明天」变成「明天 18:00」；
/// - 只写时刻且今天已经过了 → 顺延到明天（避免一添加就是"已过期"）；
/// - 今天日期 + 明确时刻（哪怕已过）保持原样：用户写的是"今天 9 点"就是 9 点。
///
/// 解析完把认出来的片段从标题里去掉，剩下的就是标题；如果全被吃光，
/// 就把原文当标题（宁可多留，也别把用户写的东西弄丢）。
QuickDraft parseQuickAdd(String input, {required DateTime now}) {
  String text = input;
  bool important = false;

  for (final String token in <String>['!重要', '！重要', '!', '！']) {
    if (text.contains(token)) {
      important = true;
      text = text.replaceFirst(token, ' ');
      break;
    }
  }

  // 0) 相对时间：30 分钟后 / 三分钟后 / 半小时后 / 几分钟后
  final RegExpMatch? rel = _relRe.firstMatch(text);
  if (rel != null) {
    final String amount = rel.group(1)!;
    final String unit = rel.group(2)!;
    final bool isHour = unit.contains('小时') || unit.contains('钟头');

    final Duration shift;
    if (amount == '半') {
      // 「半分钟」按 1 分钟算：落到整分钟上才不会一创建就显示"已过期"
      shift = isHour ? const Duration(minutes: 30) : const Duration(minutes: 1);
    } else {
      // 「几分钟后」没有精确值，按 5 分钟处理；中文数字（三、十五、二十五）走同一套换算
      final int count = amount == '几'
          ? 5
          : (int.tryParse(amount) ?? _parseChineseNumber(amount) ?? 1);
      shift = isHour ? Duration(minutes: count * 60) : Duration(minutes: count);
    }

    final DateTime target = now.add(shift);
    text = text.replaceRange(rel.start, rel.end, ' ');
    return QuickDraft(
      title: _clean(text, input),
      important: important,
      dueAt: DateTime(target.year, target.month, target.day, target.hour, target.minute),
      hasTime: true,
    );
  }

  int? hour;
  int? minute;
  String? period;

  // 1) 时刻：先 9:30，再 9点 / 9点半
  final RegExpMatch? timeMatch = _timeRe.firstMatch(text);
  if (timeMatch != null) {
    period = timeMatch.group(1);
    hour = _withPeriod(int.parse(timeMatch.group(2)!), period);
    minute = int.parse(timeMatch.group(3)!);
    text = text.replaceRange(timeMatch.start, timeMatch.end, ' ');
  } else {
    final RegExpMatch? pointMatch = _pointRe.firstMatch(text);
    if (pointMatch != null) {
      period = pointMatch.group(1);
      hour = _withPeriod(int.parse(pointMatch.group(2)!), period);
      minute = pointMatch.group(3) == '半'
          ? 30
          : int.tryParse(pointMatch.group(4) ?? '') ?? 0;
      text = text.replaceRange(pointMatch.start, pointMatch.end, ' ');
    }
  }

  // 2) 只写了时段（「明天下午」）：给这个时段的代表时刻
  if (hour == null) {
    final RegExpMatch? onlyPeriod = _periodRe.firstMatch(text);
    if (onlyPeriod != null) {
      period = onlyPeriod.group(1);
      hour = _hourForPeriod(period!);
      minute = 0;
      text = text.replaceRange(onlyPeriod.start, onlyPeriod.end, ' ');
    }
  }

  // 3) 日期
  DateTime? date;
  Repeat? repeat;

  // 3.0) 每周三：既定下一次，也定重复规则
  final RegExpMatch? weekly = _weeklyRe.firstMatch(text);
  if (weekly != null) {
    repeat = Repeat.weekly;
    date = _nextWeekday(_todayOf(now), _weekdayOf[weekly.group(1)!] ?? 1);
    text = text.replaceRange(weekly.start, weekly.end, ' ');
  }

  // 3.1) 今晚 / 明早 / 明晚：既是时段也锁定了哪一天
  DateTime? forcedDate;
  if (period == '今晚') {
    forcedDate = _todayOf(now);
  } else if (period == '明早' || period == '明晚') {
    forcedDate = _todayOf(now).add(const Duration(days: 1));
  }

  final RegExpMatch? iso = _isoRe.firstMatch(text);
  final RegExpMatch? afterDays = _afterDaysRe.firstMatch(text);
  final RegExpMatch? afterWeeks = afterDays == null ? _afterWeeksRe.firstMatch(text) : null;
  final RegExpMatch? nextMonthDay = _nextMonthDayRe.firstMatch(text);
  final RegExpMatch? monthEnd = _monthEndRe.firstMatch(text);
  final RegExpMatch? monthDay = iso == null ? _monthDayRe.firstMatch(text) : null;
  final RegExpMatch? slashDay = iso == null && monthDay == null
      ? _slashDayRe.firstMatch(text)
      : null;

  if (date != null) {
    // 「每周三」已经定好了，不再找别的日期
  } else if (iso != null) {
    date = DateTime(
      int.parse(iso.group(1)!),
      int.parse(iso.group(2)!),
      int.parse(iso.group(3)!),
    );
    text = text.replaceRange(iso.start, iso.end, ' ');
    if (hour == null && iso.group(4) != null) {
      hour = int.parse(iso.group(4)!);
      minute = int.parse(iso.group(5)!);
    }
  } else if (afterDays != null) {
    final int days =
        int.tryParse(afterDays.group(1)!) ?? _parseChineseNumber(afterDays.group(1)!) ?? 1;
    date = _todayOf(now).add(Duration(days: days));
    text = text.replaceRange(afterDays.start, afterDays.end, ' ');
  } else if (afterWeeks != null) {
    final int weeks =
        int.tryParse(afterWeeks.group(1)!) ?? _parseChineseNumber(afterWeeks.group(1)!) ?? 1;
    date = _todayOf(now).add(Duration(days: weeks * 7));
    text = text.replaceRange(afterWeeks.start, afterWeeks.end, ' ');
  } else if (nextMonthDay != null) {
    final int month = now.month == 12 ? 1 : now.month + 1;
    final int year = now.month == 12 ? now.year + 1 : now.year;
    date = _safeDate(year, month, int.parse(nextMonthDay.group(1)!));
    text = text.replaceRange(nextMonthDay.start, nextMonthDay.end, ' ');
  } else if (monthEnd != null) {
    date = DateTime(now.year, now.month + 1, 0);
    text = text.replaceRange(monthEnd.start, monthEnd.end, ' ');
  } else if (monthDay != null) {
    date = _safeDate(now.year, int.parse(monthDay.group(1)!), int.parse(monthDay.group(2)!));
    text = text.replaceRange(monthDay.start, monthDay.end, ' ');
  } else if (slashDay != null) {
    date = _safeDate(now.year, int.parse(slashDay.group(1)!), int.parse(slashDay.group(2)!));
    text = text.replaceRange(slashDay.start, slashDay.end, ' ');
  } else {
    final RegExpMatch? day = _dayRe.firstMatch(text);
    if (day != null) {
      date = _dayFor(day.group(1)!, now);
      text = text.replaceRange(day.start, day.end, ' ');
    }
  }

  date ??= forcedDate;

  DateTime? dueAt;
  bool hasTime = hour != null;

  if (date != null) {
    if (hour != null) {
      dueAt = DateTime(date.year, date.month, date.day, hour, minute ?? 0);
    } else {
      // 只给了日期：未来的日子默认早上 8:00；已经过去的日子就停在当天 00:00，
      // 不猜日期也不猜时刻（标签只显示日期，任务会直接显示为「已过期」）。
      final DateTime day = DateTime(date.year, date.month, date.day);
      final DateTime today = DateTime(now.year, now.month, now.day);
      dueAt = day.isBefore(today) ? day : DateTime(date.year, date.month, date.day, 8);
      hasTime = false;
    }
  } else if (hour != null) {
    final DateTime today = DateTime(now.year, now.month, now.day, hour, minute ?? 0);
    // 只给时刻且今天已过：顺延到明天，别让人一添加就看到"已过期"
    dueAt = today.isAfter(now) ? today : today.add(const Duration(days: 1));
  }

  return QuickDraft(
    title: _clean(text, input),
    important: important,
    dueAt: dueAt,
    hasTime: hasTime,
    repeat: repeat,
  );
}

String _clean(String text, String original) {
  final String title = text.replaceAll(_spaces, ' ').trim();
  return title.isEmpty ? original.trim() : title;
}

DateTime _todayOf(DateTime now) => DateTime(now.year, now.month, now.day);

/// 下一个 [target] 星期几（今天就是那天时算下周，和「周三」的语义一致）。
DateTime _nextWeekday(DateTime today, int target) {
  final int ahead = (target - today.weekday + 7) % 7;
  final int offset = ahead == 0 ? 7 : ahead;
  return today.add(Duration(days: math.max(1, offset)));
}

/// 月日里的天数按当月天数夹取（`2月30日` 落到 2 月最后一天，而不是抛异常）。
DateTime _safeDate(int year, int month, int day) {
  final int safeMonth = month.clamp(1, 12);
  final int lastDay = DateTime(year, safeMonth + 1, 0).day;
  return DateTime(year, safeMonth, day.clamp(1, lastDay));
}

/// 中文数字换算：三、十、十五、二十五、两……
///
/// 只覆盖相对时间会用到的范围（1–99），够用就好；认不出来返回 null。
int? _parseChineseNumber(String text) {
  const Map<String, int> digits = <String, int>{
    '零': 0,
    '〇': 0,
    '一': 1,
    '二': 2,
    '两': 2,
    '三': 3,
    '四': 4,
    '五': 5,
    '六': 6,
    '七': 7,
    '八': 8,
    '九': 9,
  };
  if (text.isEmpty) {
    return null;
  }
  if (text == '十') {
    return 10;
  }
  if (text.contains('十')) {
    final List<String> parts = text.split('十');
    final int tens = parts[0].isEmpty ? 1 : (digits[parts[0]] ?? -1);
    final int ones = parts.length > 1 && parts[1].isNotEmpty ? (digits[parts[1]] ?? -1) : 0;
    if (tens < 0 || ones < 0) {
      return null;
    }
    return tens * 10 + ones;
  }
  return digits[text];
}

final RegExp _relRe = RegExp(
    r'(\d{1,3}|半|[一二两三四五六七八九十]+|几)\s*(分钟|分|个小时|小时|钟头)\s*(?:后|以后|之后)');
final RegExp _timeRe =
    RegExp(r'(凌晨|早上|上午|中午|下午|傍晚|晚上|夜里|今晚|明早|明晚)?\s*(\d{1,2})\s*[:：]\s*(\d{2})');
final RegExp _pointRe = RegExp(
    r'(凌晨|早上|上午|中午|下午|傍晚|晚上|夜里|今晚|明早|明晚)?\s*(\d{1,2})\s*[点時时]\s*(半|(\d{1,2})\s*分?)?');
final RegExp _periodRe = RegExp(r'(凌晨|早上|上午|中午|下午|傍晚|晚上|夜里|今晚|明早|明晚)');
final RegExp _isoRe = RegExp(r'(\d{4})-(\d{1,2})-(\d{1,2})(?:\s+(\d{1,2})[:：](\d{2}))?');
final RegExp _weeklyRe = RegExp(r'每周([一二三四五六日天])');
final RegExp _afterDaysRe = RegExp(r'(\d{1,3}|[一二两三四五六七八九十]+)\s*天\s*(?:后|以后|之后)');
final RegExp _afterWeeksRe =
    RegExp(r'(\d{1,2}|[一二两三四五六七八九十]+)\s*(?:个)?(?:周|星期)\s*(?:后|以后|之后)');
final RegExp _nextMonthDayRe = RegExp(r'下个?月\s*(\d{1,2})\s*[日号]');
final RegExp _monthEndRe = RegExp(r'月底');
final RegExp _monthDayRe = RegExp(r'(\d{1,2})\s*月\s*(\d{1,2})\s*[日号]');
final RegExp _slashDayRe = RegExp(r'(\d{1,2})\s*[-/．.]\s*(\d{1,2})');
final RegExp _dayRe = RegExp(r'(大后天|后天|今天|今日|明天|明日|下周[一二三四五六日天]|周[一二三四五六日天])');
final RegExp _spaces = RegExp(r'\s+');

int _withPeriod(int hour, String? period) {
  switch (period) {
    case '下午':
    case '傍晚':
    case '晚上':
    case '夜里':
    case '今晚':
    case '明晚':
      return hour < 12 ? hour + 12 : hour;
    case '中午':
      return hour < 11 ? hour + 12 : hour;
    case '早上':
    case '上午':
    case '凌晨':
    case '明早':
      return hour == 12 ? 0 : hour;
  }
  return hour;
}

/// 只写时段时给的代表时刻。
int _hourForPeriod(String period) {
  switch (period) {
    case '凌晨':
      return 6;
    case '早上':
    case '明早':
      return 8;
    case '上午':
      return 10;
    case '中午':
      return 12;
    case '下午':
      return 15;
    case '傍晚':
      return 18;
    case '晚上':
    case '今晚':
    case '明晚':
      return 20;
    case '夜里':
      return 22;
  }
  return 9;
}

const Map<String, int> _weekdayOf = <String, int>{
  '一': 1,
  '二': 2,
  '三': 3,
  '四': 4,
  '五': 5,
  '六': 6,
  '日': 7,
  '天': 7,
};

DateTime _dayFor(String token, DateTime now) {
  final DateTime today = DateTime(now.year, now.month, now.day);
  switch (token) {
    case '今天':
    case '今日':
      return today;
    case '明天':
    case '明日':
      return today.add(const Duration(days: 1));
    case '后天':
      return today.add(const Duration(days: 2));
    case '大后天':
      return today.add(const Duration(days: 3));
  }

  final bool nextWeek = token.startsWith('下周');
  final String key = token.substring(token.length - 1);
  final int target = _weekdayOf[key] ?? 1;
  final int weekday = today.weekday; // 1 = 周一 … 7 = 周日

  if (nextWeek) {
    // 「下周三」= 下一个自然周（下周一算起）的周三。
    // 不能写成「今天往后数到周三再加 7 天」：今天就是周日时，那个周三
    // 本来就在下周，再加 7 天会多跳一整周。
    final int toNextMonday = 8 - weekday; // 周一 → 7，周日 → 1
    return today.add(Duration(days: toNextMonday + (target - 1)));
  }

  // 一周里「下一个」这一天：今天就是这天时算下周（说「周一」不会指今天）
  final int ahead = (target - weekday + 7) % 7;
  final int offset = ahead == 0 ? 7 : ahead;
  return today.add(Duration(days: math.max(1, offset)));
}
