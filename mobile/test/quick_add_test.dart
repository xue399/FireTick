import 'package:firetick_mobile/models/repeat.dart';
import 'package:firetick_mobile/models/task.dart';
import 'package:firetick_mobile/services/quick_add.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // 2026-12-06 是周日
  final DateTime now = DateTime(2026, 12, 6, 10, 0);

  group('时间 + 日期', () {
    test('中文日期 + 时间 + 重要标记', () {
      final QuickDraft draft = parseQuickAdd('明天 9 点交周报 !重要', now: now);
      expect(draft.title, '交周报');
      expect(draft.important, isTrue);
      expect(draft.dueAt, DateTime(2026, 12, 7, 9));
      expect(draft.hasTime, isTrue);
    });

    test('只有时间：算今天', () {
      final QuickDraft draft = parseQuickAdd('下午3点开会', now: now);
      expect(draft.title, '开会');
      expect(draft.important, isFalse);
      expect(draft.dueAt, DateTime(2026, 12, 6, 15));
    });

    test('绝对日期带时间', () {
      final QuickDraft draft = parseQuickAdd('2026-12-24 07:45 买礼物', now: now);
      expect(draft.title, '买礼物');
      expect(draft.dueAt, DateTime(2026, 12, 24, 7, 45));
    });

    test('没有识别到任何东西时原样保留', () {
      final QuickDraft draft = parseQuickAdd('写代码', now: now);
      expect(draft.title, '写代码');
      expect(draft.hasMeta, isFalse);
      expect(draft.dueAt, isNull);
    });

    test('全被吃光时退回原文，不把用户写的东西弄丢', () {
      final QuickDraft draft = parseQuickAdd('晚上8点', now: now);
      expect(draft.dueAt, DateTime(2026, 12, 6, 20));
      expect(draft.title, '晚上8点');
    });
  });

  group('默认时刻（这次修的重点）', () {
    test('只写「明天」→ 默认早上 8:00，标签仍只显示「明天」', () {
      final QuickDraft draft = parseQuickAdd('明天交周报', now: now);
      expect(draft.title, '交周报');
      expect(draft.dueAt, DateTime(2026, 12, 7, 8));
      expect(draft.hasTime, isFalse);
    });

    test('只写「今天」→ 今天 8:00（已经过了就显示已过期，不顺延）', () {
      final QuickDraft draft = parseQuickAdd('今天 写周报', now: now);
      expect(draft.dueAt, DateTime(2026, 12, 6, 8));
    });

    test('只写「后天」→ 后天 8:00', () {
      final QuickDraft draft = parseQuickAdd('后天 洗床单', now: now);
      expect(draft.title, '洗床单');
      expect(draft.dueAt, DateTime(2026, 12, 8, 8));
    });

    test('只写时刻且今天已过 → 顺延到明天', () {
      final QuickDraft draft = parseQuickAdd('9点 交周报', now: now);
      expect(draft.dueAt, DateTime(2026, 12, 7, 9));
    });

    test('明确写了日期和时刻，就算已过也照写（今天 9 点）', () {
      final QuickDraft draft = parseQuickAdd('今天 9 点 交周报', now: now);
      expect(draft.dueAt, DateTime(2026, 12, 6, 9));
    });
  });

  group('只写时段', () {
    test('明天下午 → 明天 15:00', () {
      final QuickDraft draft = parseQuickAdd('明天下午开会', now: now);
      expect(draft.title, '开会');
      expect(draft.dueAt, DateTime(2026, 12, 7, 15));
    });

    test('明早 → 明天 08:00', () {
      final QuickDraft draft = parseQuickAdd('明早跑步', now: now);
      expect(draft.title, '跑步');
      expect(draft.dueAt, DateTime(2026, 12, 7, 8));
    });

    test('今晚 → 今天 20:00，不会滚到明天', () {
      final QuickDraft draft = parseQuickAdd('今晚看电影', now: now);
      expect(draft.title, '看电影');
      expect(draft.dueAt, DateTime(2026, 12, 6, 20));
    });

    test('下午 3 点半', () {
      final QuickDraft draft = parseQuickAdd('下午 3 点半 开会', now: now);
      expect(draft.dueAt, DateTime(2026, 12, 6, 15, 30));
    });
  });

  group('相对时间', () {
    test('30 分钟后', () {
      final QuickDraft draft = parseQuickAdd('30分钟后 喝水', now: now);
      expect(draft.title, '喝水');
      expect(draft.dueAt, DateTime(2026, 12, 6, 10, 30));
      expect(draft.hasTime, isTrue);
    });

    test('2 小时后', () {
      final QuickDraft draft = parseQuickAdd('2小时后 开会', now: now);
      expect(draft.dueAt, DateTime(2026, 12, 6, 12));
    });

    test('半小时后', () {
      final QuickDraft draft = parseQuickAdd('半小时后 看锅', now: now);
      expect(draft.dueAt, DateTime(2026, 12, 6, 10, 30));
    });
  });

  group('月日与星期', () {
    test('12月24日', () {
      final QuickDraft draft = parseQuickAdd('12月24日 买礼物', now: now);
      expect(draft.title, '买礼物');
      expect(draft.dueAt, DateTime(2026, 12, 24, 8));
    });

    test('12/24', () {
      final QuickDraft draft = parseQuickAdd('12/24 买礼物', now: now);
      expect(draft.dueAt, DateTime(2026, 12, 24, 8));
    });

    test('以前的日子保持原样：不推到明年、也不补 8:00', () {
      final QuickDraft draft = parseQuickAdd('1月2日 交总结', now: now);
      expect(draft.dueAt, DateTime(2026, 1, 2));
      expect(draft.hasTime, isFalse);
    });

    test('过去日期按当天 00:00 存，标签只显示日期', () {
      final QuickDraft draft = parseQuickAdd('12月1日 补记录', now: now);
      expect(draft.dueAt, DateTime(2026, 12, 1));
      expect(draft.hasTime, isFalse);
      expect(Task.formatDue(draft.dueAt!, hasTime: false, now: now), '12-01');
    });

    test('不存在的日子按当月最后一天夹取', () {
      final QuickDraft draft = parseQuickAdd('12月32日 交总结', now: now);
      expect(draft.dueAt, DateTime(2026, 12, 31, 8));
    });

    test('周一是明天（今天是周日）', () {
      final QuickDraft draft = parseQuickAdd('周一 开会', now: now);
      expect(draft.dueAt, DateTime(2026, 12, 7, 8));
    });

    test('下周三落在下一个自然周（今天周日 → 12-09）', () {
      final QuickDraft draft = parseQuickAdd('下周三 交报告', now: now);
      expect(draft.dueAt, DateTime(2026, 12, 9, 8));
    });
  });

  group('重复与相对天', () {
    test('每周三 → 下一个周三 + 每周重复', () {
      final QuickDraft draft = parseQuickAdd('每周三 交报告', now: now);
      expect(draft.title, '交报告');
      expect(draft.repeat, Repeat.weekly);
      expect(draft.dueAt, DateTime(2026, 12, 9, 8));
    });

    test('3 天后', () {
      final QuickDraft draft = parseQuickAdd('3天后 交材料', now: now);
      expect(draft.title, '交材料');
      expect(draft.dueAt, DateTime(2026, 12, 9, 8));
    });

    test('月底', () {
      final QuickDraft draft = parseQuickAdd('月底 交房租', now: now);
      expect(draft.dueAt, DateTime(2026, 12, 31, 8));
    });

    test('下个月 5 号', () {
      final QuickDraft draft = parseQuickAdd('下个月5号 交表', now: now);
      expect(draft.dueAt, DateTime(2027, 1, 5, 8));
    });

    test('每周三 9 点：日期 + 时刻 + 重复都对', () {
      final QuickDraft draft = parseQuickAdd('每周三 9 点 开会', now: now);
      expect(draft.repeat, Repeat.weekly);
      expect(draft.dueAt, DateTime(2026, 12, 9, 9));
    });
  });

  group('中文数字与「几分钟后」', () {
    test('三分钟后', () {
      final QuickDraft draft = parseQuickAdd('三分钟后 喝水', now: now);
      expect(draft.title, '喝水');
      expect(draft.dueAt, DateTime(2026, 12, 6, 10, 3));
    });

    test('十五分钟后', () {
      final QuickDraft draft = parseQuickAdd('十五分钟后 开会', now: now);
      expect(draft.dueAt, DateTime(2026, 12, 6, 10, 15));
    });

    test('二十五分钟后', () {
      final QuickDraft draft = parseQuickAdd('二十五分钟后 看锅', now: now);
      expect(draft.dueAt, DateTime(2026, 12, 6, 10, 25));
    });

    test('两个小时后', () {
      final QuickDraft draft = parseQuickAdd('两个小时后 出门', now: now);
      expect(draft.dueAt, DateTime(2026, 12, 6, 12));
    });

    test('几分钟后按 5 分钟算', () {
      final QuickDraft draft = parseQuickAdd('几分钟后 看一眼', now: now);
      expect(draft.dueAt, DateTime(2026, 12, 6, 10, 5));
    });

    test('三天后（中文数字的天）', () {
      final QuickDraft draft = parseQuickAdd('三天后 交房租', now: now);
      expect(draft.title, '交房租');
      expect(draft.dueAt, DateTime(2026, 12, 9, 8));
    });

    test('一周后 / 两周后', () {
      expect(
        parseQuickAdd('一周后 复盘', now: now).dueAt,
        DateTime(2026, 12, 13, 8),
      );
      expect(
        parseQuickAdd('两周后 体检', now: now).dueAt,
        DateTime(2026, 12, 20, 8),
      );
    });

    test('半小时后仍是 30 分钟', () {
      final QuickDraft draft = parseQuickAdd('半小时后 看锅', now: now);
      expect(draft.dueAt, DateTime(2026, 12, 6, 10, 30));
    });
  });

  group('标签', () {
    test('23:59 只显示日期（旧数据）', () {
      expect(Task.formatDue(DateTime(2026, 12, 7, 23, 59), now: now), '明天');
      expect(Task.formatDue(DateTime(2026, 12, 6, 23, 59), now: now), '今天');
      expect(Task.formatDue(DateTime(2026, 12, 24, 23, 59), now: now), '12-24');
    });

    test('hasTime=false 时 08:00 也只显示日期', () {
      expect(
        Task.formatDue(DateTime(2026, 12, 7, 8), now: now, hasTime: false),
        '明天',
      );
      expect(
        Task.formatDue(DateTime(2026, 12, 7, 8), now: now, hasTime: true),
        '明天 08:00',
      );
    });

    test('有具体时刻就带上时刻', () {
      expect(Task.formatDue(DateTime(2026, 12, 7, 9), now: now), '明天 09:00');
      expect(Task.formatDue(DateTime(2026, 12, 24, 7, 45), now: now), '12-24 07:45');
      expect(Task.formatDue(DateTime(2026, 12, 5, 18), now: now), '昨天 18:00');
    });
  });
}
