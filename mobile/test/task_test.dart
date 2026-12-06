import 'package:firetick_mobile/models/repeat.dart';
import 'package:firetick_mobile/models/task.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('桌面版的 7 位小数秒能解析', () {
    final Task task = Task.fromJson(<String, dynamic>{
      'Id': '1',
      'Title': '写周报',
      'CreatedAt': '2026-12-05T21:33:45.1234567+08:00',
    });
    // .1234567 秒 = 123456 微秒 = 123 毫秒 + 456 微秒。
    // microsecond 是「微秒分量」（0–999），不是小数秒的总微秒数。
    expect(task.createdAt.millisecond, 123);
    expect(task.createdAt.microsecond, 456);
    // 7 位被截到 6 位，秒级时间戳不受影响
    expect(task.createdAt.second, 45);
  });

  test('新增字段能完整往返', () {
    final Task task = Task(
      id: 'a',
      title: '写周报',
      createdAt: DateTime(2026, 1, 1, 8),
      dueAt: DateTime(2026, 1, 3, 18),
      done: true,
      doneAt: DateTime(2026, 1, 2, 9, 30),
      note: '先列三件事',
      repeat: Repeat.weekly,
    );

    final Task back = Task.fromJson(task.toJson());
    expect(back.id, 'a');
    expect(back.dueAt, task.dueAt);
    expect(back.doneAt, task.doneAt);
    expect(back.note, '先列三件事');
    expect(back.repeat, Repeat.weekly);
  });

  test('旧数据没有新字段也不炸', () {
    final Task task = Task.fromJson(<String, dynamic>{
      'Id': 'old',
      'Title': '老任务',
      'Done': true,
      'CreatedAt': '2025-06-01T10:00:00',
    });
    expect(task.done, isTrue);
    expect(task.doneAt, isNull);
    expect(task.note, '');
    expect(task.repeat, Repeat.none);
  });

  test('copy 可以清掉 doneAt（撤销完成时用）', () {
    final Task task = Task(
      id: 'a',
      title: 'x',
      createdAt: DateTime(2026, 1, 1),
      done: true,
      doneAt: DateTime(2026, 1, 2),
    );
    final Task copy = task.copy(newId: 'b', clearDoneAt: true);
    expect(copy.id, 'b');
    expect(copy.doneAt, isNull);
    expect(copy.done, isTrue);
  });
}
