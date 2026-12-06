import 'dart:convert';
import 'dart:io';

import 'package:firetick_mobile/models/repeat.dart';
import 'package:firetick_mobile/models/task.dart';
import 'package:firetick_mobile/services/store.dart';
import 'package:flutter_test/flutter_test.dart';

/// 两端共用的金标样本：桌面端 `tools/contract-check` 也读同一份。
File _golden() {
  final File file = File('../tests/golden/data-v2.json');
  expect(file.existsSync(), isTrue, reason: '找不到 ${file.absolute.path}');
  return file;
}

Map<String, dynamic> _goldenJson() =>
    jsonDecode(_golden().readAsStringSync()) as Map<String, dynamic>;

void main() {
  group('金标样本：字段不能少', () {
    test('读进来时 Note / Repeat / SubTasks / DoneAt 都在', () {
      final List<Task> tasks = Store.readTasksSync(_goldenJson());
      expect(tasks.length, 2);

      final Task full = tasks.firstWhere((Task t) => t.id == 'golden-full');
      expect(full.note, '先列三件事，再决定顺序');
      expect(full.repeat, Repeat.weekly);
      expect(full.doneAt, isNotNull);
      expect(full.subtasks.length, 2);
      expect(full.subtasks.first.done, isTrue);
      expect(full.important, isTrue);
      expect(full.dueAt, isNotNull);

      final Task min = tasks.firstWhere((Task t) => t.id == 'golden-min');
      expect(min.done, isTrue);
      expect(min.note, isEmpty);
      expect(min.repeat, Repeat.none);
      expect(min.subtasks, isEmpty);
    });

    test('写回去也一个字段都不少', () {
      final Task task = Task.fromJson(<String, dynamic>{
        'Id': 'a',
        'Title': '写周报',
        'CreatedAt': '2026-12-06T10:00:00+08:00',
        'DueAt': '2026-12-07T09:00:00+08:00',
        'DoneAt': '2026-12-06T11:00:00+08:00',
        'Note': '先列三件事',
        'Repeat': 'weekly',
        'SubTasks': <Map<String, dynamic>>[
          <String, dynamic>{'Id': 's1', 'Title': '提纲', 'Done': true},
        ],
      });

      final Map<String, dynamic> json = task.toJson();
      expect(json['Note'], '先列三件事');
      expect(json['Repeat'], 'weekly');
      expect(json['DoneAt'], isNotNull);
      expect((json['SubTasks'] as List<dynamic>).length, 1);
    });
  });

  group('保存时不能覆盖别人的字段', () {
    test('保留 Theme / Desktop / 未知顶层字段', () {
      final Map<String, dynamic> existing = _goldenJson();
      final Map<String, dynamic> merged = mergeDataPayload(
        existing,
        <Task>[
          Task(id: 'x', title: '新任务', createdAt: DateTime(2026, 12, 6)),
        ],
      );

      expect(merged['Theme'], 'dark', reason: '桌面端的窗口外观被改写了');
      expect(merged['Desktop'], isA<Map<dynamic, dynamic>>());
      expect(merged['Version'], 1);
      expect((merged['Tasks'] as List<dynamic>).length, 1);
    });

    test('没有旧文件时也能生成合法结构', () {
      final Map<String, dynamic> merged = mergeDataPayload(null, <Task>[]);
      expect(merged['Version'], 1);
      expect(merged['Tasks'], isEmpty);
      expect(merged.containsKey('Theme'), isFalse, reason: '不该凭空写 Theme');
    });
  });

  group('Id 冲突修复不能丢字段', () {
    test('撞 Id 的任务保留备注 / 重复 / 子任务 / 完成时间', () {
      final Directory tmp = Directory.systemTemp.createTempSync('firetick_store_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final File file = File('${tmp.path}${Platform.pathSeparator}dup.json');
      file.writeAsStringSync(jsonEncode(<String, dynamic>{
        'Version': 1,
        'Tasks': <Map<String, dynamic>>[
          <String, dynamic>{
            'Id': 'dup',
            'Title': '第一条',
            'CreatedAt': '2026-12-06T10:00:00+08:00',
          },
          <String, dynamic>{
            'Id': 'dup',
            'Title': '第二条',
            'CreatedAt': '2026-12-06T10:10:00+08:00',
            'Note': '这条有备注',
            'Repeat': 'daily',
            'DoneAt': '2026-12-06T11:00:00+08:00',
            'SubTasks': <Map<String, dynamic>>[
              <String, dynamic>{'Id': 's1', 'Title': '子任务', 'Done': true},
            ],
          },
        ],
      }));

      final List<Task> tasks = Store.readTasksSync(
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
      );

      expect(tasks.length, 2);
      expect(tasks[0].id, isNot(tasks[1].id), reason: 'Id 没被修成唯一');
      final Task second = tasks[1];
      expect(second.note, '这条有备注', reason: '撞 Id 时备注丢了');
      expect(second.repeat, Repeat.daily, reason: '撞 Id 时重复规则丢了');
      expect(second.doneAt, isNotNull, reason: '撞 Id 时完成时间丢了');
      expect(second.subtasks.length, 1, reason: '撞 Id 时子任务丢了');
    });
  });

  group('宽容解析', () {
    test('Done / Important 写成字符串或数字也能读，不会把整份文件判成损坏', () {
      final Task task = Task.fromJson(<String, dynamic>{
        'Id': 'loose',
        'Title': '宽容一点',
        'Done': 'true',
        'Important': 1,
        'SubTasks': <dynamic>[
          <String, dynamic>{'Id': 's1', 'Title': '子项', 'Done': '1'},
        ],
      });

      expect(task.done, isTrue);
      expect(task.important, isTrue);
      expect(task.subtasks.single.done, isTrue);
    });

    test('缺字段 / null 时用默认值', () {
      final Task task = Task.fromJson(<String, dynamic>{'Title': '只有标题'});
      expect(task.done, isFalse);
      expect(task.important, isFalse);
      expect(task.note, isEmpty);
      expect(task.subtasks, isEmpty);
    });

    test('金标样本的行为 hasTime，旧数据按 23:59 推断', () {
      final List<Task> tasks = Store.readTasksSync(_goldenJson());
      final Task full = tasks.firstWhere((Task t) => t.id == 'golden-full');
      expect(full.hasTime, isTrue);

      final Task legacy = Task.fromJson(<String, dynamic>{
        'Id': 'legacy',
        'Title': '旧数据',
        'DueAt': '2026-12-07T23:59:00+08:00',
      });
      expect(legacy.hasTime, isFalse, reason: '23:59 应被当作"只写了日期"');
    });
  });
}
