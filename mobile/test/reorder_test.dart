import 'package:firetick_mobile/models/task.dart';
import 'package:firetick_mobile/services/reorder.dart';
import 'package:flutter_test/flutter_test.dart';

Task _task(String id) => Task(id: id, title: id, createdAt: DateTime(2026, 1, 1));

void main() {
  test('往下拖：插到锚点后面', () {
    final Task a = _task('a');
    final Task x = _task('x');
    final Task b = _task('b');
    final Task c = _task('c');
    final List<Task> all = <Task>[a, x, b, c];
    final List<Task> visible = <Task>[a, b, c];

    final List<Task> result = reorderVisible(all: all, visible: visible, from: 0, to: 2);
    expect(result.map((Task t) => t.id).toList(), <String>['x', 'b', 'c', 'a']);
  });

  test('往上拖：插到锚点前面', () {
    final Task a = _task('a');
    final Task x = _task('x');
    final Task b = _task('b');
    final Task c = _task('c');
    final List<Task> all = <Task>[a, x, b, c];
    final List<Task> visible = <Task>[a, b, c];

    final List<Task> result = reorderVisible(all: all, visible: visible, from: 2, to: 0);
    expect(result.map((Task t) => t.id).toList(), <String>['c', 'a', 'x', 'b']);
  });

  test('原地放下不动', () {
    final List<Task> all = <Task>[_task('a'), _task('b')];
    expect(reorderVisible(all: all, visible: all, from: 1, to: 1), same(all));
  });

  test('越界不动', () {
    final List<Task> all = <Task>[_task('a'), _task('b')];
    expect(reorderVisible(all: all, visible: all, from: -1, to: 5), same(all));
  });
}
