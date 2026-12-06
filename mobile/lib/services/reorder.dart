import '../models/task.dart';

/// 当前视图内换位，隐藏的任务保持相对位置。
///
/// [visible] 是当前筛选下的顺序；把 `visible[from]` 挪到 `visible[to]` 的位置。
/// 纯函数，方便单元测试（拖动排序这类逻辑最容易写出越界 bug）。
List<Task> reorderVisible({
  required List<Task> all,
  required List<Task> visible,
  required int from,
  required int to,
}) {
  if (from < 0 || from >= visible.length || to < 0 || to >= visible.length || from == to) {
    return all;
  }

  final Task moved = visible[from];
  final Task anchor = visible[to];

  final List<Task> result = List<Task>.of(all)..remove(moved);
  final int index = result.indexOf(anchor);
  if (index < 0) {
    // 锚点找不到：原样返回，别把任务弄丢
    return all;
  }

  result.insert(from < to ? index + 1 : index, moved);
  return result;
}
