import 'json_coerce.dart';
import 'repeat.dart';
import 'subtask.dart';

/// 任务模型。
///
/// JSON 字段名与桌面版 data.json 完全一致（PascalCase），
/// 两边数据文件可以直接互相导入导出。
///
/// 手机版多出来的三个字段（`DoneAt` / `Note` / `Repeat`）桌面版不认识，
/// System.Text.Json 默认会忽略多余字段，所以共用一份文件是安全的；
/// 但桌面版改完之后再存回去，这三个字段会丢——单向兼容，心里有数即可。
class Task {
  Task({
    required this.id,
    required this.title,
    this.done = false,
    this.important = false,
    required this.createdAt,
    this.dueAt,
    this.doneAt,
    this.note = '',
    this.repeat = Repeat.none,
    this.hasTime = true,
    List<SubTask>? subtasks,
  }) : subtasks = subtasks ?? <SubTask>[];

  final String id;
  String title;
  bool done;
  bool important;
  final DateTime createdAt;
  DateTime? dueAt;

  /// 截止时间是否带"具体时刻"。
  ///
  /// 只写日期（「明天」）的任务默认落在当天 08:00，但标签只显示「明天」，
  /// 不显示 08:00——`HasTime=false` 就是用来区分"默认 8 点"和"真的写了 8 点"。
  bool hasTime;

  /// 完成时间（撤销完成时清空）。用来做完成热力图 / 连续天数。
  DateTime? doneAt;

  /// 备注，长文本，行内不显示。
  String note;

  /// 重复规则。
  Repeat repeat;

  /// 子任务（勾选项）。
  List<SubTask> subtasks;

  /// 桌面版写出的时间戳带 7 位小数秒（FILETIME 精度），Dart 只认到微秒，
  /// 这里先裁到 6 位再解析，解析不了就退回当前时间。
  static DateTime? _parseDate(Object? value) {
    if (value is! String || value.isEmpty) {
      return null;
    }

    var text = value;
    final dot = text.indexOf('.');
    if (dot >= 0) {
      final end = text.indexOf(RegExp(r'[Z+-]'), dot);
      final stop = end < 0 ? text.length : end;
      final frac = stop - dot - 1;
      if (frac > 6) {
        text = text.substring(0, dot + 7) + text.substring(stop);
      }
    }

    return DateTime.tryParse(text);
  }

  /// 原始时间串里的墙上时间是不是 23:59（旧版"只写了日期"的记号）。
  ///
  /// 只看字符串里的时分，不受时区偏移影响。
  static bool _looksAllDay(Object? value) {
    if (value is! String) {
      return false;
    }
    final RegExpMatch? match = RegExp(r'[T ](\d{2}):(\d{2})').firstMatch(value);
    return match != null && match.group(1) == '23' && match.group(2) == '59';
  }

  factory Task.fromJson(Map<String, dynamic> json) {
    final Object? rawDue = json['DueAt'] ?? json['dueAt'];
    final DateTime? dueAt = _parseDate(rawDue);
    // 旧数据没有 HasTime：23:59 是当年"只给日期"的记号，仍然按"没有具体时刻"处理。
    //
    // 注意必须看**原始字符串**而不是解析后的 DateTime：带 +08:00 的时间戳
    // 一旦被 DateTime.parse 转成设备本地时间，在 UTC 机器上 23:59 会变成 15:59，
    // 判断就失效了（CI 就是这么抓到的）。
    final bool legacyAllDay = _looksAllDay(rawDue);
    final bool hasTime = json.containsKey('HasTime')
        ? coerceBool(json['HasTime'], fallback: true)
        : !legacyAllDay;

    return Task(
      id: coerceString(json['Id'] ?? json['id']),
      title: coerceString(json['Title'] ?? json['title']),
      done: coerceBool(json['Done'] ?? json['done']),
      important: coerceBool(json['Important'] ?? json['important']),
      createdAt: _parseDate(json['CreatedAt'] ?? json['createdAt']) ?? DateTime.now(),
      dueAt: dueAt,
      doneAt: _parseDate(json['DoneAt'] ?? json['doneAt']),
      note: coerceString(json['Note'] ?? json['note']),
      repeat: Repeat.fromName(json['Repeat'] ?? json['repeat']),
      hasTime: hasTime,
      subtasks: _parseSubtasks(json['SubTasks'] ?? json['subtasks']),
    );
  }

  static List<SubTask>? _parseSubtasks(Object? value) {
    if (value is! List) {
      return null;
    }
    return value
        .whereType<Map>()
        .map((Map item) => SubTask.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Map<String, dynamic> toJson() => {
        'Id': id,
        'Title': title,
        'Done': done,
        'Important': important,
        'CreatedAt': createdAt.toIso8601String(),
        'DueAt': dueAt?.toIso8601String(),
        'DoneAt': doneAt?.toIso8601String(),
        'Note': note,
        'Repeat': repeat.name,
        'HasTime': hasTime,
        'SubTasks': subtasks.map((SubTask item) => item.toJson()).toList(),
      };

  /// 复制一份（重复任务生成下一次时用），[newId] 不传就沿用原 id。
  ///
  /// [resetSubtasks] 为真时把子任务的勾选状态清掉——重复任务的下一次应该从头来。
  Task copy({
    String? newId,
    String? title,
    DateTime? dueAt,
    bool? done,
    DateTime? doneAt,
    bool clearDoneAt = false,
    String? note,
    Repeat? repeat,
    bool? hasTime,
    bool resetSubtasks = false,
  }) {
    return Task(
      id: newId ?? id,
      title: title ?? this.title,
      done: done ?? this.done,
      important: important,
      createdAt: createdAt,
      dueAt: dueAt ?? this.dueAt,
      doneAt: clearDoneAt ? null : (doneAt ?? this.doneAt),
      note: note ?? this.note,
      repeat: repeat ?? this.repeat,
      hasTime: hasTime ?? this.hasTime,
      subtasks: subtasks
          .map((SubTask item) => item.copy(resetDone: resetSubtasks))
          .toList(),
    );
  }

  bool get hasDue => dueAt != null;

  bool get hasNote => note.trim().isNotEmpty;

  bool get repeats => repeat != Repeat.none;

  bool get hasSubtasks => subtasks.isNotEmpty;

  int get subtaskDone => subtasks.where((SubTask item) => item.done).length;

  /// 勾满子任务（没有子任务时永远是 false）。
  bool get subtasksAllDone => hasSubtasks && subtaskDone == subtasks.length;

  bool get isOverdue {
    final due = dueAt;
    return due != null && !done && due.isBefore(DateTime.now());
  }

  /// 定时短标签：今天 18:00 / 明天 09:30 / 12-24 07:45。
  ///
  /// `HasTime=false`（自然语言只给了日期）时只显示日期；旧数据显示为 23:59 的
  /// 「当天结束前」也按同一规则处理，避免出现「明天 23:59」这种看着像精确时间的说法。
  String get dueLabel {
    final due = dueAt;
    return due == null ? '' : formatDue(due, hasTime: hasTime);
  }

  /// 同一套标签规则，给"还没创建成任务"的输入预览用。
  static String formatDue(DateTime due, {DateTime? now, bool hasTime = true}) {
    final DateTime base = now ?? DateTime.now();
    final DateTime today = DateTime(base.year, base.month, base.day);
    final DateTime that = DateTime(due.year, due.month, due.day);
    final int days = that.difference(today).inDays;
    // 旧数据里的"当天结束前"记号
    final bool legacyAllDay = due.hour == 23 && due.minute == 59;
    final bool dateOnly = !hasTime || legacyAllDay;
    final String hm =
        '${due.hour.toString().padLeft(2, '0')}:${due.minute.toString().padLeft(2, '0')}';

    final String day;
    switch (days) {
      case -1:
        day = '昨天';
        break;
      case 0:
        day = '今天';
        break;
      case 1:
        day = '明天';
        break;
      case 2:
        day = '后天';
        break;
      default:
        day = '${due.month.toString().padLeft(2, '0')}-${due.day.toString().padLeft(2, '0')}';
    }
    return dateOnly ? day : '$day $hm';
  }
}
