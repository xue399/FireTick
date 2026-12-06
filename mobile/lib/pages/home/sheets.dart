part of '../home_page.dart';

// 定时 / 编辑 / 子任务这几个抽屉：和页面共享同一个 library（part），
// 所以仍然是私有的，但 home_page.dart 能瘦下几百行。

/// 定时抽屉的返回值：`value == null` 表示「清除定时」。
class _DueResult {
  const _DueResult(this.value);

  final DateTime? value;
}

class _DuePreset {
  const _DuePreset({required this.icon, required this.title, required this.value});

  final IconData icon;
  final String title;
  final DateTime value;
}

/// 选定时：三个快捷项 + 自选日期时间 + （可选）清除。
class _DueSheet extends StatelessWidget {
  const _DueSheet({
    required this.tint,
    required this.onSelected,
    this.canClear = false,
  });

  final Tint tint;
  final ValueChanged<DateTime?> onSelected;
  final bool canClear;

  static DateTime _at(int dayOffset, int hour) {
    final DateTime now = DateTime.now();
    return DateTime(now.year, now.month, now.day + dayOffset, hour);
  }

  /// 今天还没到这个点就是今天，过了就是明天。
  static DateTime _nextAt(int hour) {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day, hour);
    return today.isAfter(now) ? today : today.add(const Duration(days: 1));
  }

  Future<DateTime?> _pickCustom(BuildContext context) async {
    final DateTime now = DateTime.now();
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (date == null || !context.mounted) {
      return null;
    }
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 18, minute: 0),
    );
    if (time == null) {
      return null;
    }
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  @override
  Widget build(BuildContext context) {
    final List<_DuePreset> presets = <_DuePreset>[
      _DuePreset(icon: Icons.wb_twilight, title: '下班前', value: _nextAt(18)),
      _DuePreset(icon: Icons.nightlight_outlined, title: '今晚', value: _nextAt(21)),
      _DuePreset(icon: Icons.wb_sunny_outlined, title: '明天上午', value: _at(1, 9)),
      _DuePreset(icon: Icons.event_outlined, title: '明天傍晚', value: _at(1, 18)),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final _DuePreset preset in presets)
          FtListRow(
            leading: Icon(preset.icon, size: 20, color: tint.accent),
            child: Text(preset.title, style: FtType.body(tint.ink)),
            trailing: Text(_formatDue(preset.value), style: FtType.caption(tint.inkFaint)),
            onTap: () => onSelected(preset.value),
          ),
        FtListRow(
          leading: Icon(Icons.edit_calendar_outlined, size: 20, color: tint.accent),
          child: Text('自己选日期和时间…', style: FtType.body(tint.ink)),
          onTap: () async {
            final DateTime? value = await _pickCustom(context);
            if (value != null) {
              onSelected(value);
            }
          },
        ),
        if (canClear)
          FtListRow(
            leading: Icon(Icons.alarm_off_outlined, size: 20, color: tint.inkSoft),
            child: Text('清除定时', style: FtType.body(tint.inkSoft)),
            onTap: () => onSelected(null),
          ),
      ],
    );
  }
}

/// 编辑结果：标题、备注、重复规则、定时。
class _TaskEdit {
  const _TaskEdit({
    required this.title,
    required this.note,
    required this.repeat,
    required this.dueAt,
    required this.dueChanged,
  });

  final String title;
  final String note;
  final Repeat repeat;
  final DateTime? dueAt;

  /// 用户在这次编辑里动过定时（含"清除定时"）才写回，避免把详情页里改过的定时覆盖掉。
  final bool dueChanged;
}

/// 编辑任务的抽屉：标题 / 备注 / 定时 / 重复规则。控制器归这个 State 管，随抽屉一起 dispose。
class _EditTaskSheet extends StatefulWidget {
  const _EditTaskSheet({
    required this.tint,
    required this.task,
    required this.onSubmit,
  });

  final Tint tint;
  final Task task;
  final ValueChanged<_TaskEdit> onSubmit;

  @override
  State<_EditTaskSheet> createState() => _EditTaskSheetState();
}

class _EditTaskSheetState extends State<_EditTaskSheet> {
  late final TextEditingController _title =
      TextEditingController(text: widget.task.title);
  late final TextEditingController _note =
      TextEditingController(text: widget.task.note);
  late Repeat _repeat = widget.task.repeat;
  late DateTime? _due = widget.task.dueAt;
  bool _dueTouched = false;

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  void _submit() => widget.onSubmit(
        _TaskEdit(
          title: _title.text,
          note: _note.text,
          repeat: _repeat,
          dueAt: _due,
          dueChanged: _dueTouched,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final Tint t = widget.tint;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          decoration: BoxDecoration(
            color: t.bg,
            borderRadius: BorderRadius.circular(FtRadius.md),
            border: Border.all(color: t.line),
          ),
          padding: const EdgeInsets.symmetric(horizontal: FtSpace.md, vertical: FtSpace.sm),
          child: TextField(
            controller: _title,
            autofocus: true,
            maxLines: 4,
            minLines: 1,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            cursorColor: t.accent,
            style: FtType.body(t.ink),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              hintText: '任务内容',
              hintStyle: FtType.body(t.inkFaint),
            ),
          ),
        ),
        const SizedBox(height: FtSpace.md),
        Container(
          decoration: BoxDecoration(
            color: t.bg,
            borderRadius: BorderRadius.circular(FtRadius.md),
            border: Border.all(color: t.line),
          ),
          padding: const EdgeInsets.symmetric(horizontal: FtSpace.md, vertical: FtSpace.sm),
          child: TextField(
            controller: _note,
            maxLines: 4,
            minLines: 1,
            cursorColor: t.accent,
            style: FtType.caption(t.ink),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              hintText: '备注（可选）',
              hintStyle: FtType.caption(t.inkFaint),
            ),
          ),
        ),
        const SizedBox(height: FtSpace.md),
        FtListRow(
          leading: Icon(Icons.schedule, size: 20, color: t.accent),
          child: Text('定时', style: FtType.body(t.ink)),
          trailing: Text(
            _due == null
                ? '未设置'
                : Task.formatDue(_due!, hasTime: _dueTouched ? true : widget.task.hasTime),
            style: FtType.caption(_due == null ? t.inkFaint : t.inkSoft),
          ),
          onTap: () async {
            final _DueResult? result = await showFtSheet<_DueResult>(
              context: context,
              title: '定时',
              builder: (BuildContext sheetContext) => _DueSheet(
                tint: widget.tint,
                canClear: _due != null,
                onSelected: (DateTime? value) =>
                    Navigator.pop(sheetContext, _DueResult(value)),
              ),
            );
            if (result == null || !mounted) {
              return;
            }
            setState(() {
              _due = result.value;
              _dueTouched = true;
            });
          },
        ),
        const SizedBox(height: FtSpace.md),
        Wrap(
          spacing: FtSpace.sm,
          runSpacing: FtSpace.sm,
          children: <Widget>[
            for (final Repeat option in Repeat.values)
              FtPill(
                label: option.label,
                dense: true,
                active: _repeat == option,
                onTap: () => setState(() => _repeat = option),
              ),
          ],
        ),
        if (_repeat != Repeat.none && _due == null) ...<Widget>[
          const SizedBox(height: FtSpace.sm),
          Text(
            '没定时的重复没有「下一次」可算，建议先给它设个定时。',
            style: FtType.caption(t.inkFaint),
          ),
        ],
        const SizedBox(height: FtSpace.lg),
        Row(
          children: <Widget>[
            Expanded(
              child: FtButton(
                label: '取消',
                tone: FtButtonTone.ghost,
                expand: true,
                onPressed: () => Navigator.pop(context),
              ),
            ),
            const SizedBox(width: FtSpace.sm),
            Expanded(
              child: FtButton(
                label: '保存',
                expand: true,
                onPressed: _submit,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 子任务编辑抽屉：勾选、删除、新增。
class _SubtasksSheet extends StatefulWidget {
  const _SubtasksSheet({
    required this.tint,
    required this.initial,
    required this.onSubmit,
  });

  final Tint tint;
  final List<SubTask> initial;
  final ValueChanged<List<SubTask>> onSubmit;

  @override
  State<_SubtasksSheet> createState() => _SubtasksSheetState();
}

class _SubtasksSheetState extends State<_SubtasksSheet> {
  late final List<SubTask> _items =
      widget.initial.map((SubTask item) => item.copy()).toList();
  final TextEditingController _input = TextEditingController();
  int _counter = 0;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _add() {
    final String text = _input.text.trim();
    if (text.isEmpty) {
      return;
    }
    setState(() {
      _items.add(
        SubTask(
          id: 'st-${DateTime.now().microsecondsSinceEpoch}-${_counter++}',
          title: text,
        ),
      );
      _input.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final Tint t = widget.tint;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: FtSpace.md),
            child: Text('还没有子任务，下面加一条', style: FtType.caption(t.inkFaint)),
          )
        else
          for (int i = 0; i < _items.length; i++)
            Row(
              children: <Widget>[
                FtCheckbox(
                  value: _items[i].done,
                  onChanged: (_) => setState(() => _items[i].done = !_items[i].done),
                ),
                Expanded(
                  child: Text(
                    _items[i].title,
                    style: FtType.body(
                      _items[i].done ? t.inkFaint : t.ink,
                    ),
                  ),
                ),
                FtIconButton(
                  icon: Icons.close,
                  size: 28,
                  iconSize: 14,
                  color: t.inkFaint,
                  onTap: () => setState(() => _items.removeAt(i)),
                ),
              ],
            ),
        const SizedBox(height: FtSpace.md),
        Row(
          children: <Widget>[
            Expanded(
              child: FtField(
                controller: _input,
                hint: '加一条子任务…',
                onSubmitted: (_) => _add(),
                textInputAction: TextInputAction.done,
              ),
            ),
            const SizedBox(width: FtSpace.sm),
            FtOrb(
              size: 40,
              onTap: _add,
              child: Icon(Icons.add, size: 20, color: t.onAccent),
            ),
          ],
        ),
        const SizedBox(height: FtSpace.lg),
        Row(
          children: <Widget>[
            Expanded(
              child: FtButton(
                label: '取消',
                tone: FtButtonTone.ghost,
                expand: true,
                onPressed: () => Navigator.pop(context),
              ),
            ),
            const SizedBox(width: FtSpace.sm),
            Expanded(
              child: FtButton(
                label: '保存',
                expand: true,
                onPressed: () => widget.onSubmit(_items),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
