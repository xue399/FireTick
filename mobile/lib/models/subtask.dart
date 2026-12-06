import 'json_coerce.dart';

/// 任务里的一个勾选项。
///
/// 桌面版不认识 `SubTasks` 字段（会忽略），所以手机上加子任务不影响共用 data.json。
class SubTask {
  SubTask({required this.id, required this.title, this.done = false});

  final String id;
  String title;
  bool done;

  factory SubTask.fromJson(Map<String, dynamic> json) {
    return SubTask(
      id: coerceString(json['Id'] ?? json['id']),
      title: coerceString(json['Title'] ?? json['title']),
      done: coerceBool(json['Done'] ?? json['done']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'Id': id,
        'Title': title,
        'Done': done,
      };

  SubTask copy({bool resetDone = false}) => SubTask(
        id: id,
        title: title,
        done: resetDone ? false : done,
      );
}
