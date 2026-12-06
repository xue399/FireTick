import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../models/repeat.dart';
import '../models/subtask.dart';
import '../models/task.dart';
import '../services/crash_log.dart';
import '../services/exit_diagnostics.dart';
import '../services/haptics.dart';
import '../services/notifications.dart';
import '../services/quick_add.dart';
import '../services/recurrence.dart';
import '../services/reorder.dart';
import '../services/store.dart';
import '../services/timer_controller.dart';
import '../theme/ft_theme.dart';
import '../theme/tokens.dart';
import '../theme/type.dart';
import '../widgets/carve_text.dart';
import '../widgets/clock_panel.dart';
import '../widgets/digit_roll.dart';
import '../widgets/flow_in.dart';
import '../widgets/focus_clock.dart';
import '../widgets/ft_button.dart';
import '../widgets/ft_cascade.dart';
import '../widgets/ft_checkbox.dart';
import '../widgets/ft_circle_reveal.dart';
import '../widgets/ft_collapse.dart';
import '../widgets/ft_confetti.dart';
import '../widgets/ft_field.dart';
import '../widgets/ft_header.dart';
import '../widgets/ft_hint_pulse.dart';
import '../widgets/ft_list_row.dart';
import '../widgets/ft_pill.dart';
import '../widgets/ft_progress.dart';
import '../widgets/ft_scroll_reveal.dart';
import '../widgets/ft_segmented.dart';
import '../widgets/ft_shake.dart';
import '../widgets/ft_sheet.dart';
import '../widgets/ft_toast.dart';
import '../widgets/ft_wobble.dart';
import '../widgets/grain_background.dart';
import '../widgets/mini_timer.dart';
import '../widgets/month_calendar.dart';
import '../widgets/skeleton.dart';
import '../widgets/stats_sheet.dart';
import '../widgets/swipe_row.dart';
import '../widgets/task_row.dart';

part 'home/sheets.dart';

enum Filter { all, active, done }

/// 顶部视图：清单（可拖动排序）/ 日程（按日期分组）。
enum TaskView { list, agenda }

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.themeMode,
    required this.onPickThemeMode,
  });

  /// 当前主题档位：跟系统 / 浅色 / 深色。
  final ThemeMode themeMode;

  /// 选档位时回调：(档位, 主题按钮的全局坐标)——坐标用于圆形扩散。
  final void Function(ThemeMode mode, Offset origin) onPickThemeMode;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final _store = Store();
  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  final GlobalKey _themeButtonKey = GlobalKey();

  /// 添加区「抖一下」的控制器（空着就想加任务时）。
  final GlobalKey<FtShakeState> _addBoxShake = GlobalKey<FtShakeState>();

  /// 首屏编排：日期 / 标题 / 输入框 / 列表共用这一条时间轴。
  final GlobalKey<FtTimelineScopeState> _introKey =
      GlobalKey<FtTimelineScopeState>();

  /// 「全部完成」的一次性纸屑。
  final GlobalKey<FtConfettiState> _confettiKey = GlobalKey<FtConfettiState>();
  final GlobalKey _fxKey = GlobalKey();
  final GlobalKey _progressKey = GlobalKey();

  /// 滚动位置：顶栏渐变、hero 收缩、列表可见度都读它。
  final ScrollController _scroll = ScrollController();
  final ValueNotifier<double> _scrollPx = ValueNotifier<double>(0);

  /// 切换筛选/视图时的「淡出 → 换数据 → 淡入」。
  late final AnimationController _swap = AnimationController(
    vsync: this,
    duration: FtMotion.exit,
    value: 1,
  );
  int _swapToken = 0;
  int _epoch = 0;

  /// 计时坞的圆形扩散（从点小窗的位置长出来）。
  late final AnimationController _dockReveal = AnimationController(
    vsync: this,
    duration: FtMotion.sheet,
    value: 1,
  );
  Offset? _dockOrigin;
  bool _dockClosing = false;

  /// 专注模式：列表让位，只留计时面板。关坞时自动退出。
  bool _focusMode = false;

  /// 专注页显示的任务：从"按任务计时"进入时记下来。
  /// 比只依赖 controller 里的弱关联稳，手拨表盘时由 deadline 判定不显示。
  Task? _clockTask;

  /// 专注的"完全全屏"：只有时钟，任务和按钮都收起来。点表盘切换。
  bool _immersive = false;

  /// 正在收起（但还没从数据里删掉）的行。
  final Set<String> _removing = <String>{};
  final Map<String, Timer> _removeTimers = <String, Timer>{};

  /// 重复任务完成时生成的"下一期"：原任务 id → 下一期 id。
  /// 取消勾选时用它把下一期一起撤掉，否则列表里会出现两条一样的任务。
  final Map<String, String> _repeatNextIds = <String, String>{};

  /// 页面静止不动时，任务也会到期：每 20 秒轻量重建一次，
  /// 让「已过期」「今天/明天」这些跟真实时间走的文案自己更新。
  Timer? _refreshTicker;

  /// 刚新增的那条：它自己单独落位，不跟着整组重演。
  String? _justAddedId;

  /// 正在被拖起的任务：让时钟落点提前亮起来。
  Task? _dragging;

  /// 拖拽过程中的最后位置与自动滚动节拍（长列表要能拖到屏幕外）。
  Offset? _dragPointer;
  Task? _dragTask;
  Timer? _dragAutoScroll;

  /// 拖动中的落点行（画一条 2px 橙线）。
  int? _dropIndex;

  List<Task> _tasks = <Task>[];
  Filter _filter = Filter.all;
  TaskView _view = TaskView.list;
  bool _newImportant = false;
  DateTime? _newDue;
  bool _loaded = false;
  final _timer = TimerController();
  bool _clockOpen = false;

  /// 到期提醒提前多久（0 = 到点才提醒）。
  Duration _remindLead = Duration.zero;

  /// 通知权限当前是否可用。
  bool _notifyGranted = true;

  /// 上次完成时顺带生成的下一个重复任务，撤销时要一起撤掉。
  Task? _generated;

  /// 输入框里识别到的快速添加结果（只在有额外信息时显示预览）。
  QuickDraft? _quickDraft;

  /// 用户按了「不用」/ 长按胶囊：这次识别出来的日期与重要都不采用（改文案后重新启用）。
  ///
  /// 没有这个开关时，长按「定时」胶囊只能清掉手动选的时间，
  /// 输入里解析出来的时间还会生效——用户会觉得"取消不掉"。
  bool _draftOff = false;

  /// 日程视图：当前显示的月份（null = 本月）和选中的那天（null = 不筛）。
  DateTime? _agendaMonth;
  DateTime? _agendaDay;

  /// 多选模式与已选任务（按 Id）。
  bool _selectingMode = false;
  final Set<String> _selected = <String>{};

  /// 用户手动收起小窗（只是隐藏，计时继续走）。
  bool _miniHidden = false;

  /// 搜索：在顶栏里就地替换标题，只过滤标题与备注，不动数据。
  bool _searching = false;
  String _query = '';
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  Tint get _tint => FtTheme.of(context);

  /// 底部计时坞的高度：给滚动内容和轻提示让位用。
  double get _dockHeight =>
      (MediaQuery.maybeOf(context)?.size.height ?? 800) * 0.58;

  /// 轻提示：坞开着时抬高，别压住面板上的按钮；专注态整屏没有坞，不抬。
  void _toast(String message, {FtToastAction? action}) {
    FtToast.show(
      context,
      message,
      action: action,
      bottomInset: _focusMode ? 0 : (_clockOpen ? _dockHeight : 0),
    );
  }

  @override
  void initState() {
    super.initState();
    _timer.onFinished = _onTimerFinished;
    _timer.addListener(_onTimerChanged);
    _scroll.addListener(_onScroll);
    _refreshTicker = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted) {
        return;
      }
      // 只有存在"未完成且有定时"的任务时才需要刷新，空清单不必每 20 秒重建
      final bool hasLiveDue =
          _tasks.any((Task task) => task.hasDue && !task.done);
      if (hasLiveDue) {
        setState(() {});
      }
    });
    _load();
    // 首帧之后初始化通知（要 Activity 才能弹权限框），也就绪后补一次排期
    WidgetsBinding.instance.addObserver(this);
  }

  void _onScroll() {
    if (!_scroll.hasClients) {
      return;
    }
    final double next = _scroll.offset;
    if (next == _scrollPx.value) {
      return;
    }
    _scrollPx.value = next;
  }

  /// 从系统设置回来时补查一次权限：用户可能刚在设置里放开了通知。
  ///
  /// 启动阶段完全不碰通知插件（不初始化、不申请权限），避免冷启动时和
  /// Activity 生命周期抢跑；第一次真正用到通知时再懒初始化。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      return;
    }
    unawaited(_refreshNotifyStatus());
  }

  Future<void> _refreshNotifyStatus() async {
    try {
      if (!AppNotifications.instance.ready) {
        return;
      }
      final bool allowed = await AppNotifications.instance.refreshPermission();
      if (!mounted) {
        return;
      }
      if (allowed != _notifyGranted) {
        setState(() => _notifyGranted = allowed);
      }
    } catch (error) {
      debugPrint('刷新通知状态失败：$error');
    }
  }

  /// 用户主动打开通知相关界面时，才初始化插件并刷新状态。
  Future<void> _ensureNotifyReady() async {
    try {
      await AppNotifications.instance.init();
      final bool allowed = await AppNotifications.instance.refreshPermission();
      if (!mounted) {
        return;
      }
      if (allowed != _notifyGranted) {
        setState(() => _notifyGranted = allowed);
      }
    } catch (error) {
      debugPrint('初始化通知失败：$error');
    }
  }

  /// 保存之后重排截止提醒（懒初始化：第一次保存时才碰通知插件）。
  Future<void> _syncNotifications() async {
    try {
      await AppNotifications.instance.init();
      await AppNotifications.instance.syncDue(_tasks, lead: _remindLead);
    } catch (error) {
      debugPrint('同步通知失败：$error');
    }
  }

  /// 重新申请通知权限，并把排期补上。
  Future<void> _askNotificationPermission() async {
    await AppNotifications.instance.init();
    final bool granted = await AppNotifications.instance.ensurePermission();
    if (!mounted) {
      return;
    }
    setState(() => _notifyGranted = granted);
    if (granted) {
      await AppNotifications.instance.syncDue(_tasks, lead: _remindLead);
      if (mounted) {
        _toast('提醒已开启');
      }
    } else {
      _toast('系统没有再弹授权框：到「设置 → 应用 → FireTick → 通知」里打开，回来会自动生效');
    }
  }

  /// 倒计时归零：震一下 + 提示（小窗会在归零瞬间消失，不能只靠它）。
  void _onTimerFinished() {
    if (!mounted) {
      return;
    }
    _liveEndAt = null;
    // 撤掉"进行中"那条，换成一条明确的结束通知：不倒计时、不出现负数
    AppNotifications.instance.cancelLiveCountdown();
    AppNotifications.instance.showTimerFinished(taskTitle: _timer.linkedTask?.title);
    FtHaptics.heavy();
    _toast('时间到了');
  }

  DateTime? _lastScheduledEnd;

  /// 通知栏那条"进行中"的倒计时当前对应的结束时刻（用来避免每 100ms 刷一次通知）。
  DateTime? _liveEndAt;

  /// 计时开始/停下时同步系统通知。
  ///
  /// 比的是「结束时刻」而不是 running：倒计时跑着的时候再拖一个任务到表盘，
  /// running 一直是 true，但结束时刻变了，通知得跟着改。
  void _onTimerChanged() {
    final DateTime? endAt = _timer.running ? _timer.endAt : null;
    if (endAt != null) {
      // 第一次计时时才初始化通知插件（懒初始化，启动阶段完全不碰）
      unawaited(AppNotifications.instance.init());
    }

    // 通知栏里的常驻倒计时：开始/继续时挂上，暂停/重置/结束就撤掉。
    // 秒数交给系统 chronometer，只在结束时刻变化时重发。
    if (endAt == null) {
      if (_liveEndAt != null) {
        _liveEndAt = null;
        AppNotifications.instance.cancelLiveCountdown();
      }
    } else if (endAt != _liveEndAt) {
      _liveEndAt = endAt;
      final Task? task = _timer.linkedTask;
      final bool hasDue = task?.hasDue ?? false;
      AppNotifications.instance.showLiveCountdown(
        endAt: endAt,
        remaining: _timer.remaining,
        title: task?.title,
        subtitle: hasDue ? '截止 ${task!.dueLabel}' : null,
      );
    }

    if (endAt == _lastScheduledEnd) {
      return;
    }

    if (endAt != null) {
      _lastScheduledEnd = endAt;
      AppNotifications.instance.scheduleTimer(
        endAt,
        taskTitle: _timer.linkedTask?.title,
      );
      return;
    }

    // 归零：通知已经发出去了，撤掉会把刚弹的那条从通知栏抹掉
    if (_timer.remaining <= Duration.zero) {
      _lastScheduledEnd = null;
      return;
    }

    // 暂停 / 重置：撤掉还没响的那条
    if (_lastScheduledEnd != null) {
      _lastScheduledEnd = null;
      AppNotifications.instance.cancelTimer();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dragAutoScroll?.cancel();
    _refreshTicker?.cancel();
    for (final Timer timer in _removeTimers.values) {
      timer.cancel();
    }
    _removeTimers.clear();
    _searchController.dispose();
    _searchFocus.dispose();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _scrollPx.dispose();
    _swap.dispose();
    _dockReveal.dispose();
    _input.dispose();
    _inputFocus.dispose();
    _timer.removeListener(_onTimerChanged);
    _timer.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final (List<Task> tasks, _) = await _store.load();
      final Map<String, dynamic> state = await _store.loadState();
      if (!mounted) {
        return;
      }
      final Object? lead = state['RemindLead'];
      setState(() {
        _tasks = tasks;
        _remindLead = Duration(minutes: lead is int ? lead : 0);
        _loaded = true;
      });
      AppNotifications.instance.syncDue(_tasks, lead: _remindLead);
      _reportOverdue();
    } catch (error) {
      // 读不出来也要放行界面，否则骨架屏会一直停在那里，什么都干不了
      if (!mounted) {
        return;
      }
      setState(() => _loaded = true);
      _toast('读取数据失败：$error');
    }
  }

  /// 打开 App 时把逾期的情况说一声，不用逐条去翻。
  void _reportOverdue() {
    final int overdue = _tasks.where((Task t) => t.isOverdue).length;
    if (overdue == 0) {
      return;
    }
    Future<void>.delayed(const Duration(milliseconds: 600), () {
      if (mounted) {
        _toast('有 $overdue 条已经逾期');
      }
    });
  }

  Future<void> _persist() async {
    try {
      await _store.save(_tasks);
      // 定时变了就重排一遍截止提醒（懒初始化，通知不可用时它自己会跳过）
      unawaited(_syncNotifications());
    } catch (error) {
      if (!mounted) {
        return;
      }
      _toast('保存失败：$error');
    }
  }

  List<Task> get _visible {
    final List<Task> base = switch (_filter) {
      Filter.active => _tasks.where((Task t) => !t.done).toList(),
      Filter.done => _tasks.where((Task t) => t.done).toList(),
      Filter.all => _tasks,
    };

    final String query = _query.trim().toLowerCase();
    if (query.isEmpty) {
      return base;
    }
    // 只搜标题与备注；不做模糊匹配、不联网
    return base
        .where((Task t) =>
            t.title.toLowerCase().contains(query) ||
            t.note.toLowerCase().contains(query))
        .toList();
  }

  void _toggleSearch() {
    setState(() {
      _searching = !_searching;
      if (!_searching) {
        _query = '';
        _searchController.clear();
      }
    });
    if (_searching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _searchFocus.requestFocus();
        }
      });
    }
  }

  void _clearSearch() {
    _searchController.clear();
    _searchFocus.unfocus();
    setState(() {
      _query = '';
      _searching = false;
    });
  }

  int get _doneCount => _tasks.where((Task t) => t.done).length;

  void _add() {
    // 首帧还在读盘：这时候加任务会被 _load 的 setState 覆盖掉
    if (!_loaded) {
      return;
    }

    final String text = _input.text.trim();
    if (text.isEmpty) {
      // 桌面版的做法：抖一下、把光标放回去，不弹提示
      _addBoxShake.currentState?.shake();
      FtHaptics.light();
      _inputFocus.requestFocus();
      return;
    }

    // 顺手就写清楚：`明天 9 点交周报 !重要`
    final QuickDraft draft = parseQuickAdd(text, now: DateTime.now());
    final String title = draft.title.trim().isEmpty ? text : draft.title.trim();
    final DateTime now = DateTime.now();
    final DateTime? parsedDue = _draftOff ? null : draft.dueAt;
    final bool parsedImportant = _draftOff ? false : draft.important;

    final Task task = Task(
      id: now.microsecondsSinceEpoch.toString(),
      title: title,
      important: _newImportant || parsedImportant,
      createdAt: now,
      dueAt: _newDue ?? parsedDue,
      // 手选的时间一定有具体时刻；自然语言只写日期时 hasTime 为 false
      hasTime: _newDue != null || (_draftOff ? true : draft.hasTime),
      repeat: _draftOff ? Repeat.none : (draft.repeat ?? Repeat.none),
    );

    setState(() {
      _tasks = <Task>[task, ..._tasks];
      _justAddedId = task.id;
      _input.clear();
      _quickDraft = null;
      _draftOff = false;
      _newImportant = false;
      _newDue = null;
      if (_filter == Filter.done) {
        _filter = Filter.all;
      }
    });

    FtHaptics.light();
    _persist();
    _inputFocus.requestFocus();

    // 落位播完就不用再标"刚新增"了：之后再重建就走整组时间轴
    Future<void>.delayed(const Duration(milliseconds: 600), () {
      if (mounted && _justAddedId == task.id) {
        _justAddedId = null;
      }
    });
  }

  void _toggleDone(Task task) {
    if (task.done) {
      // 重复任务完成时生成过"下一期"：取消勾选要把它一起撤掉，否则出现两条
      final String? nextId = _repeatNextIds.remove(task.id);
      setState(() {
        task.done = false;
        task.doneAt = null;
        if (nextId != null) {
          _tasks.removeWhere((Task item) => item.id == nextId);
        }
      });
      FtHaptics.light();
      _persist();
      return;
    }
    _markDone(task);
  }

  /// 标记完成：写完成时间；重复任务顺便生成下一次。
  void _markDone(Task task, {bool quiet = false}) {
    final DateTime now = DateTime.now();
    Task? next;
    if (task.repeats) {
      final DateTime? due = nextDueForTask(task, now: now);
      if (due != null) {
        next = task.copy(
          newId: '${now.microsecondsSinceEpoch}',
          dueAt: due,
          done: false,
          clearDoneAt: true,
          resetSubtasks: true,
        );
      }
    }

    setState(() {
      task.done = true;
      task.doneAt = now;
      if (next != null) {
        _repeatNextIds[task.id] = next.id;
        _tasks = <Task>[next, ..._tasks];
      }
    });
    _persist();

    if (quiet) {
      return;
    }

    FtHaptics.medium();
    if (_tasks.isNotEmpty &&
        _tasks.every((Task t) => t.done || t.repeats)) {
      // 等这一帧画完：纸屑要从进度条的位置喷出来，得先量到它的框
      WidgetsBinding.instance.addPostFrameCallback((_) => _celebrate());
    }

    _toast(
      next == null
          ? '已完成「${_shortTitle(task.title)}」'
          : '已完成，下次 ${next.dueLabel}',
      action: FtToastAction(
        label: '撤销',
        onTap: () {
          if (!mounted) {
            return;
          }
          setState(() {
            task.done = false;
            task.doneAt = null;
            if (next != null) {
              _tasks.remove(next);
              _repeatNextIds.remove(task.id);
            }
          });
          _persist();
        },
      ),
    );
  }

  void _toggleImportant(Task task) {
    setState(() => task.important = !task.important);
    _persist();
  }

  /// 「全部完成」：重触觉 + 一次纸屑（720ms，可被"减少动画"关掉）。
  void _celebrate() {
    if (!mounted) {
      return;
    }
    FtHaptics.heavy();

    // 默认从页面右上角那块（进度条附近）喷；量得到就用实际位置
    Offset origin = const Offset(320, 160);
    final RenderObject? layer = _fxKey.currentContext?.findRenderObject();
    if (layer is RenderBox) {
      origin = Offset(layer.size.width - 56, layer.size.height * 0.22);
    }
    final RenderObject? bar = _progressKey.currentContext?.findRenderObject();
    if (bar is RenderBox && layer is RenderBox) {
      final Offset barCenter = bar.localToGlobal(
        Offset(bar.size.width * 0.85, bar.size.height / 2),
      );
      origin = layer.globalToLocal(barCenter);
    }
    _confettiKey.currentState?.burst(origin);
  }

  void _delete(Task task) {
    final int index = _tasks.indexOf(task);
    if (index < 0) {
      return;
    }

    final String id = task.id;
    if (_removing.contains(id)) {
      return;
    }

    // 删的是"下一期"时，把"原任务 → 下一期"的映射也清掉
    _repeatNextIds.removeWhere((String _, String nextId) => nextId == id);
    // 正在倒计时的任务被删了，专注页不该再显示它
    if (identical(_clockTask, task)) {
      _clockTask = null;
    }

    // 先收起来（下方各行连续上移），收完再真删——避免瞬移消失
    setState(() => _removing.add(id));
    FtHaptics.light();
    _toast(
      '已删除「${_shortTitle(task.title)}」',
      action: FtToastAction(
        label: '撤销',
        onTap: () {
          if (!mounted) {
            return;
          }
          final Timer? timer = _removeTimers.remove(id);
          timer?.cancel();
          setState(() {
            _removing.remove(id);
            if (!_tasks.contains(task)) {
              _tasks.insert(index.clamp(0, _tasks.length).toInt(), task);
            }
          });
          _persist();
        },
      ),
    );

    final Duration wait =
        FtMotion.of(context, FtMotion.exit) + const Duration(milliseconds: 24);
    _removeTimers[id]?.cancel();
    _removeTimers[id] = Timer(wait, () {
      _removeTimers.remove(id);
      if (!mounted) {
        return;
      }
      setState(() {
        _tasks.remove(task);
        _removing.remove(id);
      });
      _persist();
    });
  }

  void _clearCompleted() {
    final List<Task> removed = _tasks.where((Task t) => t.done).toList();
    if (removed.isEmpty) {
      return;
    }

    // 记录原位置：撤销时按原索引插回，而不是整份覆盖——
    // 覆盖会把撤销窗口期内新加的任务一起抹掉
    final List<MapEntry<int, Task>> positions = <MapEntry<int, Task>>[
      for (int i = 0; i < _tasks.length; i++)
        if (_tasks[i].done) MapEntry<int, Task>(i, _tasks[i]),
    ];
    final Set<String> ids = removed.map((Task t) => t.id).toSet();
    if (_clockTask != null && ids.contains(_clockTask!.id)) {
      _clockTask = null;
    }
    bool undone = false;

    // 和单条删除走同一套：先一起收高度，收完再落盘
    setState(() => _removing.addAll(ids));
    FtHaptics.medium();
    _toast(
      '已清除 ${removed.length} 项',
      action: FtToastAction(
        label: '撤销',
        onTap: () {
          if (!mounted) {
            return;
          }
          undone = true;
          for (final String id in ids) {
            _removeTimers.remove(id)?.cancel();
          }
          setState(() {
            _removing.removeAll(ids);
            final List<Task> restored = List<Task>.from(_tasks);
            for (final MapEntry<int, Task> entry in positions) {
              if (!restored.contains(entry.value)) {
                restored.insert(entry.key.clamp(0, restored.length).toInt(), entry.value);
              }
            }
            _tasks = restored;
          });
          _persist();
        },
      ),
    );

    final Duration wait =
        FtMotion.of(context, FtMotion.exit) + const Duration(milliseconds: 24);
    Timer(wait, () {
      if (!mounted || undone) {
        return;
      }
      setState(() {
        _tasks = _tasks.where((Task t) => !t.done).toList();
        _removing.removeAll(ids);
        _repeatNextIds.removeWhere(
          (String originalId, String nextId) =>
              ids.contains(originalId) || ids.contains(nextId),
        );
      });
      _persist();
    });
  }

  static String _shortTitle(String title) =>
      title.length <= 10 ? title : '${title.substring(0, 10)}…';

  /// 新建任务时选定时：走同一个定时抽屉（快捷项 + 自选 + 清除）。
  Future<void> _pickDue() async {
    final _DueResult? result = await showFtSheet<_DueResult>(
      context: context,
      title: '新任务的定时',
      builder: (BuildContext sheetContext) => _DueSheet(
        tint: _tint,
        canClear: _effectiveDue != null,
        onSelected: (DateTime? value) => Navigator.pop(sheetContext, _DueResult(value)),
      ),
    );

    if (result == null || !mounted) {
      return;
    }
    setState(() {
      _newDue = result.value;
      // 选"清除定时"时，输入里识别出来的那个也别再冒出来
      _draftOff = result.value == null;
    });
    final DateTime? picked = result.value;
    if (picked != null && picked.isBefore(DateTime.now())) {
      _toast('这个时间已经过了，保存后会显示为已过期');
    }
  }

  /// 给**已经存在**的任务改定时（行里点定时小字 / 计时按钮 / ＋设置定时）。
  Future<void> _editDue(Task task) async {
    final _DueResult? result = await showFtSheet<_DueResult>(
      context: context,
      title: task.hasDue ? '调整定时' : '设置定时',
      builder: (BuildContext sheetContext) => _DueSheet(
        tint: _tint,
        canClear: task.hasDue,
        onSelected: (DateTime? value) => Navigator.pop(sheetContext, _DueResult(value)),
      ),
    );

    if (result == null || !mounted) {
      return;
    }

    setState(() {
      task.dueAt = result.value;
      if (result.value != null) {
        task.hasTime = true;
      }
    });
    await _persist();

    if (!mounted) {
      return;
    }
    final DateTime? picked = result.value;
    if (picked == null) {
      _toast('已清除定时');
    } else if (picked.isBefore(DateTime.now())) {
      _toast('已设为 ${task.dueLabel}（已过期）');
    } else {
      _toast('已设为 ${task.dueLabel}');
    }
  }

  /// 打开底部计时坞（不是模态路由：列表还看得见，才能把任务拖到表盘上）。
  ///
  /// [origin] 是"点小窗"那一下的全局坐标：给了就从那里圆形扩散把坞揭出来，
  /// 没给（顶栏按钮 / 拖任务到表盘）就还是原来"从下往上顶"。
  /// [task] 是这次倒计时关联的任务，专注模式里只显示它。
  void _openClock({DateTime? countdownTo, Offset? origin, Task? task}) {
    if (countdownTo != null) {
      _timer.startCountdownTo(countdownTo, task: task);
      if (task != null) {
        _clockTask = task;
      }
    }

    _dockClosing = false;
    if (origin != null && !FtMotion.reduced(context)) {
      _dockOrigin = origin;
      _dockReveal.value = 0;
      setState(() => _clockOpen = true);
      _dockReveal.forward();
      return;
    }

    _dockOrigin = null;
    _dockReveal.value = 1;
    setState(() => _clockOpen = true);
  }

  void _closeClock() {
    if (!_clockOpen) {
      return;
    }

    // 从扩散进来的，就反向收回去再卸载；不是的话直接滑下去
    if (_dockOrigin != null && !FtMotion.reduced(context)) {
      _dockClosing = true;
      _dockReveal.reverse().whenComplete(() {
        if (!mounted) {
          return;
        }
        setState(() {
          _clockOpen = false;
          _dockClosing = false;
          _dockOrigin = null;
          _focusMode = false;
          _immersive = false;
        });
      });
      return;
    }

    setState(() {
      _clockOpen = false;
      _dockOrigin = null;
      _focusMode = false;
      _immersive = false;
    });
  }

  /// 顶栏主题按钮：选档位（跟系统 / 浅色 / 深色），
  /// 明暗真的变了才由外层从按钮位置做圆形扩散。
  Future<void> _pickThemeMode() async {
    final Tint t = _tint;
    final Offset origin = _themeButtonOrigin();
    final ThemeMode current = widget.themeMode;

    final ThemeMode? picked = await showFtSheet<ThemeMode>(
      context: context,
      title: '主题',
      builder: (BuildContext sheetContext) => Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final _ThemeOption option in _themeOptions)
            FtListRow(
              leading: Icon(
                option.icon,
                size: 20,
                color: option.mode == current ? t.accent : t.inkSoft,
              ),
              child: Text(option.label, style: FtType.body(t.ink)),
              trailing: option.mode == current
                  ? Icon(Icons.check_rounded, size: 18, color: t.accent)
                  : null,
              onTap: () => Navigator.pop(sheetContext, option.mode),
            ),
        ],
      ),
    );

    if (picked == null || !mounted) {
      return;
    }

    // 等主题抽屉收干净再截屏：否则圆形扩散里的「旧画面」会带着半关闭的抽屉
    await Future<void>.delayed(FtMotion.enter);
    if (!mounted) {
      return;
    }
    widget.onPickThemeMode(picked, origin);
  }

  Offset _themeButtonOrigin() {
    final RenderObject? object = _themeButtonKey.currentContext?.findRenderObject();
    if (object is RenderBox) {
      return object.localToGlobal(object.size.center(Offset.zero));
    }
    return Offset(MediaQuery.sizeOf(context).width - 40, 40);
  }

  static const List<_ThemeOption> _themeOptions = <_ThemeOption>[
    _ThemeOption(mode: ThemeMode.system, label: '跟随系统', icon: Icons.brightness_auto_outlined),
    _ThemeOption(mode: ThemeMode.light, label: '浅色', icon: Icons.light_mode_outlined),
    _ThemeOption(mode: ThemeMode.dark, label: '深色', icon: Icons.dark_mode_outlined),
  ];

  IconData get _themeIcon => switch (widget.themeMode) {
        ThemeMode.system => Icons.brightness_auto_outlined,
        ThemeMode.light => Icons.light_mode_outlined,
        ThemeMode.dark => Icons.dark_mode_outlined,
      };

  String get _themeName => switch (widget.themeMode) {
        ThemeMode.system => '跟随系统',
        ThemeMode.light => '浅色',
        ThemeMode.dark => '深色',
      };

  /// 任务被拖到顶栏计时按钮 / 表盘上。
  void _dropTaskOnClock(Task task) {
    if (task.done) {
      _toast('「${_shortTitle(task.title)}」已完成，不用再计时');
      return;
    }
    final DateTime? due = task.dueAt;
    if (due == null) {
      _toast('先给它设个定时');
      return;
    }
    if (due.isBefore(DateTime.now())) {
      _toast('这条已过期：${task.dueLabel}');
      return;
    }
    _openClock(countdownTo: due, task: task);
  }

  /// 右滑标记完成（带撤销）。
  void _complete(Task task) {
    if (task.done) {
      return;
    }
    _markDone(task);
  }

  Future<void> _openMore() async {
    // 打开"更多"才初始化通知插件并刷新权限状态（启动阶段不碰）
    await _ensureNotifyReady();
    if (!mounted) {
      return;
    }
    final Tint t = _tint;
    final String? action = await showFtSheet<String>(
      context: context,
      title: '更多',
      builder: (BuildContext sheetContext) => Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          FtListRow(
            leading: Icon(Icons.insights_outlined, size: 20, color: t.accent),
            child: Text('完成情况', style: FtType.body(t.ink)),
            trailing: Text('近 12 周', style: FtType.caption(t.inkFaint)),
            onTap: () => Navigator.pop(sheetContext, 'stats'),
          ),
          FtListRow(
            leading: Icon(Icons.alarm_outlined, size: 20, color: t.inkSoft),
            child: Text('提醒档位', style: FtType.body(t.ink)),
            trailing: Text(_remindLeadLabel, style: FtType.caption(t.inkFaint)),
            onTap: () => Navigator.pop(sheetContext, 'lead'),
          ),
          FtListRow(
            leading: Icon(
              _notifyGranted
                  ? Icons.notifications_active_outlined
                  : Icons.notifications_off_outlined,
              size: 20,
              color: _notifyGranted ? t.accent : t.inkSoft,
            ),
            child: Text(
              _notifyGranted ? '系统通知：已开启' : '系统通知：未授权',
              style: FtType.body(t.ink),
            ),
            trailing: _notifyGranted
                ? null
                : Text('去开启', style: FtType.caption(t.accent)),
            onTap: () => Navigator.pop(sheetContext, 'notify'),
          ),
          FtListRow(
            leading: Icon(Icons.alarm_on_outlined, size: 20, color: t.inkSoft),
            child: Text('精确提醒', style: FtType.body(t.ink)),
            trailing: Text('系统设置', style: FtType.caption(t.inkFaint)),
            onTap: () => Navigator.pop(sheetContext, 'exact'),
          ),
          FtListRow(
            leading: Icon(Icons.bug_report_outlined, size: 20, color: t.inkSoft),
            child: Text('崩溃诊断', style: FtType.body(t.ink)),
            trailing: Text('上次退出 / 启动阶段', style: FtType.caption(t.inkFaint)),
            onTap: () => Navigator.pop(sheetContext, 'diagnostics'),
          ),
        ],
      ),
    );

    if (!mounted || action == null) {
      return;
    }

    switch (action) {
      case 'stats':
        await _showStats();
      case 'lead':
        await _pickRemindLead();
      case 'notify':
        await _askNotificationPermission();
      case 'exact':
        await _configureExactAlarms();
      case 'diagnostics':
        await _showDiagnostics();
    }
  }

  /// 按需查看崩溃记录：启动阶段完全不读，避免个别机型读 ApplicationExitInfo 时退出。
  Future<void> _showDiagnostics() async {
    final List<String> blocks = <String>[];

    try {
      final List<Map<String, dynamic>> reasons = await ExitDiagnostics.exitReasons();
      for (final Map<String, dynamic> item in reasons) {
        final Object? reason = item['reason'];
        final bool crashy = reason == 2 ||
            reason == 3 ||
            reason == 4 ||
            reason == 5 ||
            reason == 6 ||
            reason == 7 ||
            reason == 9 ||
            reason == 13;
        if (!crashy) {
          continue;
        }
        final int? stamp = (item['timestamp'] as num?)?.toInt();
        final String when = stamp == null
            ? '未知时间'
            : DateTime.fromMillisecondsSinceEpoch(stamp).toString();
        final String desc = item['description']?.toString() ?? '';
        final String descLine = desc.isEmpty ? '' : '\n描述：$desc';
        blocks.add(
          '时间：$when\n原因：${ExitDiagnostics.reasonName(reason)}（$reason）$descLine',
        );
      }
    } catch (_) {}

    try {
      final String? javaText = await ExitDiagnostics.javaCrash();
      if (javaText != null) {
        blocks.add('--- Java 异常 ---\n$javaText');
      }
    } catch (_) {}

    try {
      final String? startup = await ExitDiagnostics.startupLog();
      if (startup != null) {
        blocks.add('--- 启动阶段 ---\n$startup');
      }
    } catch (_) {}

    try {
      final String? dartText = await CrashLog.read();
      if (dartText != null) {
        blocks.add('--- Dart 异常 ---\n$dartText');
        await CrashLog.clear();
      }
    } catch (_) {}

    if (!mounted) {
      return;
    }
    final String text = blocks.isEmpty ? '没有发现崩溃记录。' : blocks.join('\n\n');
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('崩溃诊断'),
        content: SizedBox(
          width: double.maxFinite,
          height: 340,
          child: SingleChildScrollView(
            child: SelectableText(text, style: const TextStyle(fontSize: 12)),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: text));
              Navigator.pop(dialogContext);
            },
            child: const Text('复制'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  /// 去系统设置里打开"精确闹钟"（Android 12+）：点了才离开 App，不偷袭。
  Future<void> _configureExactAlarms() async {
    final bool ok = await AppNotifications.instance.requestExactAlarms();
    if (!mounted) {
      return;
    }
    _toast(ok ? '已允许精确提醒' : '还是不允许，提醒可能晚几分钟');
    if (ok) {
      await AppNotifications.instance.syncDue(_tasks, lead: _remindLead);
    }
  }

  String get _remindLeadLabel {
    if (_remindLead == Duration.zero) {
      return '到点提醒';
    }
    return '提前 ${_remindLead.inMinutes} 分钟';
  }

  Future<void> _showStats() async {
    final Tint t = _tint;
    await showFtSheet<void>(
      context: context,
      title: '完成情况',
      builder: (BuildContext sheetContext) => FtStatsSheet(tint: t, tasks: _tasks),
    );
  }

  Future<void> _pickRemindLead() async {
    final Tint t = _tint;
    const List<int> options = <int>[0, 5, 15, 60];
    final int? picked = await showFtSheet<int>(
      context: context,
      title: '提醒档位',
      builder: (BuildContext sheetContext) => Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final int minutes in options)
            FtListRow(
              leading: Icon(
                minutes == _remindLead.inMinutes ? Icons.check_circle : Icons.schedule,
                size: 20,
                color: minutes == _remindLead.inMinutes ? t.accent : t.inkSoft,
              ),
              child: Text(
                minutes == 0 ? '到点提醒' : '提前 $minutes 分钟',
                style: FtType.body(t.ink),
              ),
              onTap: () => Navigator.pop(sheetContext, minutes),
            ),
        ],
      ),
    );

    if (picked == null || !mounted) {
      return;
    }

    setState(() => _remindLead = Duration(minutes: picked));
    try {
      final Map<String, dynamic> state = await _store.loadState();
      state['RemindLead'] = picked;
      await _store.saveState(state);
    } catch (_) {}
    await AppNotifications.instance.syncDue(_tasks, lead: _remindLead);
    if (mounted) {
      _toast(picked == 0 ? '改成到点提醒' : '改成提前 $picked 分钟提醒');
    }
  }

  @override
  Widget build(BuildContext context) {
    final Tint t = _tint;

    return PopScope(
      // 计时坞 / 专注态开着时，返回键先退出它，而不是退出应用
      canPop: !_clockOpen,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) {
          return;
        }
        if (_focusMode && _immersive) {
          // 全屏时钟里先退回专注布局，再按一次才退专注
          setState(() => _immersive = false);
          return;
        }
        if (_focusMode) {
          // 专注态先退回计时坞，再按一次才收坞
          setState(() => _focusMode = false);
          return;
        }
        if (_clockOpen) {
          _closeClock();
        }
      },
      child: Scaffold(
        backgroundColor: t.bg,
        body: FtTimelineScope(
          key: _introKey,
          total: const Duration(milliseconds: 1100),
          child: FtGrainBackground(
            opacity: t.isDark ? 0.045 : 0.05,
            child: Stack(
              children: <Widget>[
                Positioned.fill(
                  // 专注模式：列表整块淡出并停止接收点击，滚动位置保留
                  child: IgnorePointer(
                    ignoring: _focusMode,
                    child: AnimatedOpacity(
                      opacity: _focusMode ? 0 : 1,
                      duration: FtMotion.of(context, FtMotion.enter),
                      curve: FtMotion.enterCurve,
                      child: SafeArea(
                        // 点空白处（非搜索框、非任务行）也退出搜索；
                        // translucent 让行内的点击/滑动照常优先命中
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onTap: _searching ? _clearSearch : null,
                          // 整页用 CustomScrollView：任务行交给 SliverReorderableList，
                          // 只建视口内的行；以前是 Column 套一个 shrinkWrap 的列表，
                          // 200 条任务会一次性全建出来。
                          child: CustomScrollView(
                          controller: _scroll,
                          slivers: <Widget>[
                            SliverPadding(
                              padding: EdgeInsets.fromLTRB(
                                FtSpace.xl,
                                FtHeader.height + FtSpace.md,
                                FtSpace.xl,
                                0,
                              ),
                              sliver: SliverToBoxAdapter(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: <Widget>[
                                    _buildHero(t),
                                    const SizedBox(height: FtSpace.lg),
                                    _buildComposer(t),
                                    const SizedBox(height: FtSpace.lg),
                                    _buildSegmented(),
                                    const SizedBox(height: FtSpace.xs),
                                  ],
                                ),
                              ),
                            ),
                            ..._buildListSlivers(t),
                            SliverPadding(
                              padding: EdgeInsets.fromLTRB(
                                FtSpace.xl,
                                FtSpace.lg,
                                FtSpace.xl,
                                _clockOpen
                                    ? _dockHeight + FtSpace.lg
                                    : (_selectingMode ? 96.0 : FtSpace.xxxl),
                              ),
                              sliver: SliverToBoxAdapter(child: _buildFooter(t)),
                            ),
                          ],
                        ),
                        ), // GestureDetector
                      ),
                    ),
                  ),
                ),
                // 顶栏底边的发丝线 + 渐变：滚起来才出现（滚到顶严格为 0）
                if (!_focusMode)
                  Positioned(
                    top: MediaQuery.paddingOf(context).top + FtHeader.height - 1,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: _HeaderScrim(tint: t, scroll: _scrollPx),
                    ),
                  ),
                // 专注模式：顶栏让位，整屏只留时钟和它连着的任务
                if (!_focusMode)
                  Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  bottom: false,
                  child: FtHeader(
                    title: 'FireTick',
                    subtitle: _searching ? null : '任务清单',
                    // 搜索时把标题整块换成输入框：就地过滤，不弹新页面
                    titleWidget: _searching
                        ? Padding(
                            padding: const EdgeInsets.only(right: FtSpace.sm),
                            child: TextField(
                              controller: _searchController,
                              focusNode: _searchFocus,
                              onChanged: (String value) =>
                                  setState(() => _query = value),
                              onSubmitted: (_) => _searchFocus.unfocus(),
                              textInputAction: TextInputAction.search,
                              style: FtType.body(t.ink),
                              cursorColor: t.accent,
                              decoration: InputDecoration(
                                isDense: true,
                                border: InputBorder.none,
                                hintText: '搜索标题或备注',
                                hintStyle: FtType.body(t.inkFaint),
                              ),
                            ),
                          )
                        : null,
                    // 长按标题重播整段入场（桌面版是 F5）
                    onTitleLongPress: _searching ? null : _replayIntro,
                    actions: _searching
                        ? <Widget>[
                            Text(
                              '${_visible.length} 条',
                              style: FtType.caption(t.inkSoft),
                            ),
                            FtIconButton(
                              icon: Icons.close,
                              tooltip: '退出搜索',
                              onTap: _clearSearch,
                            ),
                          ]
                        : <Widget>[
                            FtIconButton(
                              icon: Icons.search,
                              tooltip: '搜索',
                              onTap: _toggleSearch,
                            ),
                            FtWobble(
                              // 桌面版 ClockButton 的 strength
                              strength: 0.55,
                              child: _ClockDropTarget(
                                armed: _dragging != null,
                                onTap: () => _clockOpen ? _closeClock() : _openClock(),
                                onAccept: _dropTaskOnClock,
                              ),
                            ),
                            FtIconButton(
                              key: _themeButtonKey,
                              icon: _themeIcon,
                              tooltip: '主题：$_themeName',
                              onTap: _pickThemeMode,
                            ),
                            FtIconButton(
                              icon: Icons.more_horiz,
                              tooltip: '更多',
                              onTap: _openMore,
                            ),
                          ],
                  ),
                ),
              ),
              // 常驻挂载：开关面板不重建小窗，用户拖到的位置才不会被重置
              FtMiniTimer(
                controller: _timer,
                visible: !_clockOpen && !_miniHidden,
                onOpen: (Offset? origin) {
                  setState(() => _miniHidden = false);
                  _openClock(origin: origin);
                },
                onClose: () => setState(() => _miniHidden = true),
              ),
              // 纸屑：一次性、可被"减少动画"关掉
              Positioned.fill(
                key: _fxKey,
                child: FtConfetti(key: _confettiKey),
              ),
              // 专注：整屏只显示时钟 + 它关联的任务；平时是底部计时坞
              if (_focusMode)
                Positioned.fill(
                  child: FtFocusClock(
                    controller: _timer,
                    task: _clockTask,
                    immersive: _immersive,
                    onToggleImmersive: () =>
                        setState(() => _immersive = !_immersive),
                    onExit: () => setState(() {
                      _focusMode = false;
                      _immersive = false;
                    }),
                  ),
                )
              else
                // 底部计时坞：不是模态路由，列表还看得见，任务才能拖到表盘上
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _buildDock(t),
                ),
              // 多选操作条：固定在底部，不用滚到底
              if (_selectingMode)
                Positioned(
                  left: FtSpace.xl,
                  right: FtSpace.xl,
                  bottom: 0,
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: FtSpace.md),
                      child: _SelectionBar(
                        tint: t,
                        count: _selected.length,
                        onSelectAll: _selectAll,
                        onComplete: _selected.isEmpty ? null : _completeSelected,
                        onDelete: _selected.isEmpty ? null : _deleteSelected,
                        onCancel: _cancelSelecting,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          ),
        ),
      ),
    );
  }

  void _replayIntro() {
    _introKey.currentState?.replay();
  }

  /// 底部计时坞。
  ///
  /// 两条进场路径：
  /// - 顶栏按钮 / 拖任务到表盘：从下往上顶（`AnimatedSlide`）；
  /// - 点计时小窗：坞在终点位置不动，用圆心在点击处的圆形扩散把它揭出来，
  ///   读起来就是"那个小窗长成了这块面板"。
  Widget _buildDock(Tint t) {
    final Widget sheet = FtSheet(
      maxHeightFactor: 0.58,
      padding: const EdgeInsets.fromLTRB(
        FtSpace.xl,
        0,
        FtSpace.xl,
        FtSpace.xxl,
      ),
      child: FtClockPanel(
        controller: _timer,
        armed: _dragging != null,
        onToggleFocus: () => setState(() {
          _focusMode = true;
          _immersive = false;
        }),
        onClose: _closeClock,
        onDropTask: _dropTaskOnClock,
      ),
    );

    final bool fromMini = _dockOrigin != null;
    final Widget content = fromMini
        ? FtCircleReveal(
            progress: _dockReveal,
            origin: _dockOrigin,
            child: sheet,
          )
        : sheet;

    return IgnorePointer(
      ignoring: !_clockOpen || _dockClosing,
      child: AnimatedSlide(
        offset: fromMini
            ? Offset.zero
            : (_clockOpen ? Offset.zero : const Offset(0, 1.08)),
        duration: fromMini ? Duration.zero : FtMotion.of(context, FtMotion.sheet),
        curve: FtMotion.enterCurve,
        child: content,
      ),
    );
  }

  Widget _buildHero(Tint t) {
    final int total = _tasks.length;
    final int done = _doneCount;
    final double ratio = total == 0 ? 0.0 : done / total;
    final FtTimelineScopeState? intro = FtTimelineScope.maybeOf(context);

    final Widget column = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            FtCarveText(
              _todayLabel(),
              style: FtType.caption(t.inkSoft),
              charDuration: const Duration(milliseconds: 26),
              glowColor: t.accent,
              animation: intro?.slot(60, 320),
            ),
            const Spacer(),
            FtDigitRoll(
              text: '$done / $total',
              style: FtType.mono(t.ink, size: 16, letterSpacing: 0.3),
            ),
            const SizedBox(width: 6),
            Text('已完成', style: FtType.caption(t.inkFaint)),
          ],
        ),
        const SizedBox(height: FtSpace.sm),
        FtCarveText(
          '今天要做什么？',
          style: FtType.display(t.ink),
          delay: const Duration(milliseconds: 90),
          charDuration: const Duration(milliseconds: 55),
          glowColor: t.accent,
          animation: intro?.slot(140, 620),
        ),
        const SizedBox(height: FtSpace.md),
        Row(
          children: <Widget>[
            Expanded(
              child: FtProgressBar(
                key: _progressKey,
                ratio: ratio,
                color: t.accent,
                trackColor: t.line,
              ),
            ),
            const SizedBox(width: FtSpace.sm),
            FtDigitRoll(
              text: '${(ratio * 100).round()}%',
              style: FtType.mono(t.inkSoft, size: 12, weight: FontWeight.w500),
            ),
          ],
        ),
      ],
    );

    // 滚起来：整块轻微缩小并上移。只做视觉变换，不改字号——改字号会让中文
    // 每帧重新排版（大列表上直接掉帧）。
    return AnimatedBuilder(
      animation: _scrollPx,
      builder: (BuildContext context, Widget? child) {
        final double p = (_scrollPx.value / 120).clamp(0.0, 1.0);
        if (p <= 0) {
          return child!;
        }
        return Transform.translate(
          offset: Offset(0, -8 * p),
          child: Transform.scale(
            scale: 1 - 0.16 * p,
            alignment: Alignment.topLeft,
            child: child,
          ),
        );
      },
      child: column,
    );
  }

  /// 输入时顺手解析一次，有额外信息就在下面显示一行「识别到 …」。
  void _onInputChanged(String value) {
    final String text = value.trim();
    if (text.isEmpty) {
      if (_quickDraft != null || _draftOff) {
        setState(() {
          _quickDraft = null;
          _draftOff = false;
        });
      }
      return;
    }

    final QuickDraft draft = parseQuickAdd(text, now: DateTime.now());
    final QuickDraft? next = draft.hasMeta ? draft : null;
    final bool changed = next?.dueAt != _quickDraft?.dueAt ||
        next?.important != _quickDraft?.important ||
        (next == null) != (_quickDraft == null);
    // 只有"识别结果真的变了"才重新采用；只改标题（due / 重要没变）时
    // 用户按过的「不用」继续有效，不要又冒出来
    if (changed) {
      setState(() {
        _quickDraft = next;
        _draftOff = false;
      });
    }
  }

  /// 输入框里识别出来、且用户还没拒掉的定时。
  DateTime? get _draftDue => _draftOff ? null : _quickDraft?.dueAt;

  /// 新建任务最终会用的定时：手动选的优先。
  DateTime? get _effectiveDue => _newDue ?? _draftDue;

  /// 最终定时是否带具体时刻：手选的一定向好；否则沿用自然语言识别的结果。
  bool get _effectiveHasTime =>
      _newDue != null || (_draftOff ? true : (_quickDraft?.hasTime ?? true));

  /// 预览行要不要显示。
  bool get _showDraftPreview {
    final QuickDraft? draft = _quickDraft;
    if (draft == null || _draftOff) {
      return false;
    }
    return draft.dueAt != null || draft.important || draft.repeat != null;
  }

  String get _quickPreview {
    final QuickDraft? draft = _quickDraft;
    if (draft == null) {
      return '';
    }
    final List<String> parts = <String>[];
    final DateTime? due = _draftDue;
    if (due != null) {
      parts.add(Task.formatDue(due, hasTime: draft.hasTime));
    }
    if (draft.repeat != null && !_draftOff) {
      parts.add(draft.repeat!.label);
    }
    if (draft.important) {
      parts.add('重要');
    }
    return parts.isEmpty ? '' : '识别到 ${parts.join(' · ')}';
  }

  Widget _buildComposer(Tint t) {
    final Widget column = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        FtShake(
          key: _addBoxShake,
          child: FtWobble(
            // 桌面版 AddBoxBorder 的 strength
            strength: 0.45,
            child: FtField(
              controller: _input,
              focusNode: _inputFocus,
              hint: '添加一项任务…（试试「明天 9 点交周报 !重要」）',
              onSubmitted: (_) => _add(),
              onChanged: _onInputChanged,
              leading: Icon(Icons.add, size: 18, color: t.inkFaint),
              trailing: FtOrb(
                size: 44,
                onTap: _add,
                child: Icon(Icons.arrow_upward_rounded, size: 20, color: t.onAccent),
              ),
            ),
          ),
        ),
        if (_showDraftPreview) ...<Widget>[
          const SizedBox(height: FtSpace.sm),
          Row(
            children: <Widget>[
              Icon(Icons.auto_awesome, size: 12, color: t.accent),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  _quickPreview,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FtType.caption(t.accent),
                ),
              ),
              if (_draftDue != null)
                FtIconButton(
                  icon: Icons.close,
                  size: 24,
                  iconSize: 13,
                  tooltip: '不用这条识别',
                  color: t.accent,
                  onTap: () {
                    setState(() => _draftOff = true);
                    FtHaptics.light();
                  },
                ),
            ],
          ),
        ],
        const SizedBox(height: FtSpace.md),
        Row(
          children: <Widget>[
            // 空清单时每 6s 依次让两个胶囊亮一下，提示"这里还能加信息"
            FtHintPulse(
              count: 2,
              enabled: _loaded && _tasks.isEmpty,
              builder: (BuildContext context, int index, double glow) {
                final Widget pill = index == 0
                    ? FtPill(
                        label: '重要',
                        icon: Icons.star_outline_rounded,
                        dense: true,
                        active: _newImportant || ((_quickDraft?.important ?? false) && !_draftOff),
                        glow: glow,
                        onTap: () => setState(() => _newImportant = !_newImportant),
                        // 长按 = 连输入里识别出来的「重要」一起取消
                        onLongPress: () => setState(() {
                          _newImportant = false;
                          _draftOff = true;
                        }),
                      )
                    : FtPill(
                        // 显示"最终会用"的定时：手动选的优先，否则是输入里识别出来的
                        label: _effectiveDue == null
                            ? '定时'
                            : Task.formatDue(_effectiveDue!, hasTime: _effectiveHasTime),
                        icon: Icons.schedule,
                        dense: true,
                        active: _effectiveDue != null,
                        glow: glow,
                        onTap: _pickDue,
                        onLongPress: _effectiveDue == null
                            ? null
                            : () => setState(() {
                                  _newDue = null;
                                  // 长按也要能把"识别出来的"一起取消掉
                                  _draftOff = true;
                                }),
                      );
                return Padding(
                  padding: const EdgeInsets.only(right: FtSpace.sm),
                  child: pill,
                );
              },
            ),
            const Spacer(),
          ],
        ),
      ],
    );

    return FtTimelineAppear(
      beginMs: 320,
      endMs: 640,
      offset: 16,
      child: column,
    );
  }

  Widget _buildSegmented() {
    // 桌面版给三个 tab 都挂了 Wobble；这里是整条轨道一起歪（幅度调小，
    // 免得和胶囊滑动打架）
    return Row(
      children: <Widget>[
        Expanded(
          child: FtWobble(
            strength: 0.3,
            child: FtSegmented<Filter>(
              value: _filter,
              onChanged: _setFilter,
              items: <FtSegment<Filter>>[
                FtSegment<Filter>(value: Filter.all, label: '全部', count: _tasks.length),
                FtSegment<Filter>(
                  value: Filter.active,
                  label: '进行中',
                  count: _tasks.length - _doneCount,
                ),
                FtSegment<Filter>(value: Filter.done, label: '已完成', count: _doneCount),
              ],
            ),
          ),
        ),
        const SizedBox(width: FtSpace.sm),
        FtIconButton(
          icon: _view == TaskView.list ? Icons.calendar_view_day : Icons.checklist_rtl,
          iconSize: 18,
          tooltip: _view == TaskView.list ? '按日期看' : '按清单看',
          onTap: () => _setView(
            _view == TaskView.list ? TaskView.agenda : TaskView.list,
          ),
        ),
      ],
    );
  }

  /// 列表区的 sliver 版本：骨架 / 空状态 / 日程 / 任务行。
  ///
  /// 用 `SliverReorderableList` 而不是 `ReorderableListView`：后者自己就是一个
  /// ScrollView，套在页面里只能 `shrinkWrap + NeverScrollable`，等于把所有行
  /// 一次性建出来；200 条任务时首帧会明显卡。sliver 版只建视口内的行。
  List<Widget> _buildListSlivers(Tint t) {
    Widget sliver;

    if (!_loaded) {
      sliver = SliverPadding(
        padding: const EdgeInsets.fromLTRB(FtSpace.xl, FtSpace.sm, FtSpace.xl, 0),
        sliver: const SliverToBoxAdapter(child: FtSkeletonList(rows: 3)),
      );
    } else {
      // 空列表也要清理，否则删到只剩空清单时 key 会一直留着
      _pruneRowKeys();

      final List<Task> visible = _visible;
      if (visible.isEmpty) {
        final Widget body = _tasks.isEmpty
            ? _EmptyState(
                tint: t,
                onAdd: () {
                  _inputFocus.requestFocus();
                },
              )
            : _buildFilteredEmpty(t);
        sliver = SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: FtSpace.xl),
          sliver: SliverToBoxAdapter(child: body),
        );
      } else if (_view == TaskView.agenda) {
        sliver = SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: FtSpace.xl),
          sliver: SliverToBoxAdapter(child: _buildAgenda(visible, t)),
        );
      } else {
        sliver = _buildTaskSliver(visible);
      }
    }

    // 筛选 / 视图切换：整块先淡出，换完数据再淡入（sliver 版只做透明度，
    // 位移交给行自己的入场动画，避免两层变换叠在一起）
    return <Widget>[
      AnimatedBuilder(
        animation: _swap,
        builder: (BuildContext context, Widget? child) => SliverOpacity(
          opacity: _swap.value.clamp(0.0, 1.0),
          sliver: child!,
        ),
        child: sliver,
      ),
    ];
  }

  /// 有任务，但当前筛选 / 搜索下没有：分「搜索无结果」和「筛选为空」两种说法。
  Widget _buildFilteredEmpty(Tint t) {
    final bool searching = _query.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: <Widget>[
          _FloatingIcon(color: t.inkFaint, accent: t.accent),
          const SizedBox(height: FtSpace.md),
          FtCarveText(
            searching ? '没有匹配「${_query.trim()}」的任务' : '这个筛选下没有任务',
            style: FtType.caption(t.inkFaint),
            charDuration: const Duration(milliseconds: 34),
            glowColor: t.accent,
          ),
          if (searching) ...<Widget>[
            const SizedBox(height: FtSpace.md),
            FtPill(
              label: '清除搜索',
              dense: true,
              icon: Icons.close,
              onTap: _clearSearch,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTaskSliver(List<Task> visible) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: FtSpace.xl),
      sliver: FtCascadeScope(
        // 换筛选 / 换视图就换一把钥匙：整组重演一次
        key: ValueKey<String>('cascade-${_filter.name}-${_view.name}-$_epoch'),
        itemCount: visible.length,
        delay: const Duration(milliseconds: 80),
        child: SliverReorderableList(
          itemCount: visible.length,
          onReorder: _reorder,
          itemBuilder: (BuildContext context, int index) {
            final Task task = visible[index];
            final bool removing = _removing.contains(task.id);

            Widget row = KeyedSubtree(
              // 这个 GlobalKey 只用来量位置（拖动时算目标行）
              key: _rowKey(task),
              child: _taskRowFor(task, index),
            );

            // 刚新增的那条自己落位；其余跟着整组时间轴，不各养一个 Ticker
            if (task.id == _justAddedId && !removing) {
              row = FtDropIn(offset: -14, child: row);
            } else {
              row = FtFlowIn(index: index, child: row);
            }

            // 前几行挂「进入视口」的可见度；再往后行数多，每帧量位置不值
            if (index < 10) {
              row = FtScrollReveal(listen: _scrollPx, child: row);
            }

            // 删除：先收高度（下方各行连续上移），收完才真删
            row = FtCollapse(collapsed: removing, child: row);

            return KeyedSubtree(
              // 列表项 key 用 ValueKey：拖动中实时换序时，GlobalKey 在 sliver 里
              // 原地搬槽位是已知的边界情况，没必要冒这个险。
              key: ValueKey<String>(task.id.isEmpty ? '${task.hashCode}' : task.id),
              child: row,
            );
          },
        ),
      ),
    );
  }

  /// 列表和日程共用的行：多选、长按拖、左右滑都从这里统一挂。
  Widget _taskRowFor(Task task, int index, {bool agenda = false}) {
    final bool selecting = _selectingMode;
    return FtSwipeRow(
      onDelete: selecting ? null : () => _delete(task),
      onComplete: (selecting || task.done) ? null : () => _complete(task),
      child: FtTaskRow(
        task: task,
        index: index,
        showHandle: !agenda,
        draggable: !selecting,
        showDropBefore: !agenda && _dragging != null && _dropIndex == index,
        selected: selecting ? _selected.contains(task.id) : null,
        onSelect: selecting ? () => _toggleSelected(task) : null,
        onToggleDone: () => _toggleDone(task),
        onToggleImportant: () => _toggleImportant(task),
        onEditDue: () => _editDue(task),
        onEditSubtasks: () => _editSubtasks(task),
        onEditTitle: () => _editTaskTitle(task),
        onTimer: () => task.hasDue ? _startFromTask(task) : _editDue(task),
        onDragStart: selecting ? null : () => _startTaskDrag(task),
        onDragMove: (agenda || selecting)
            ? null
            : (Offset position) => _onTaskDragMove(task, position),
        onDragEnd: _endTaskDrag,
      ),
    );
  }

  void _startFromTask(Task task) => _dropTaskOnClock(task);

  // ---- 筛选 / 视图切换：淡出 → 换数据 → 淡入 ----

  void _setFilter(Filter next) {
    if (next == _filter) {
      return;
    }
    _swapTo(() => _filter = next);
  }

  void _setView(TaskView next) {
    if (next == _view) {
      return;
    }
    _swapTo(() => _view = next);
  }

  /// 旧内容先淡出并上移 6px → 换数据 → 新内容淡入。
  ///
  /// 不用 `AnimatedSwitcher` 是因为要跨新旧两份数据同时挂载：行上挂着
  /// `GlobalKey`，两份会撞 key 直接崩。这里始终只有一份列表。
  void _swapTo(VoidCallback apply) {
    if (!_loaded || FtMotion.reduced(context)) {
      setState(() {
        apply();
        _epoch++;
      });
      return;
    }

    final int token = ++_swapToken;
    _swap.duration = FtMotion.of(context, FtMotion.exit);
    _swap.reverse().whenComplete(() {
      if (!mounted || token != _swapToken) {
        return;
      }
      setState(() {
        apply();
        _epoch++;
      });
      _swap.duration = FtMotion.of(context, FtMotion.enter);
      _swap.forward();
    });
  }

  // ---- 拖动排序：长按拖起时实时交换，行与行之间会让位 ----

  /// 按任务对象身份存 key：Id 万一重复（导入的手工数据）也不会撞 GlobalKey。
  final Map<Task, GlobalKey> _rowKeys = <Task, GlobalKey>{};

  GlobalKey _rowKey(Task task) => _rowKeys.putIfAbsent(task, () => GlobalKey());

  /// 删掉已经不存在的任务留下的 key。
  void _pruneRowKeys() {
    _rowKeys.removeWhere((Task task, GlobalKey _) => !_tasks.contains(task));
  }

  /// 拖动中：按手指纵向位置找目标行，实时换位（上下任务会自动让行）。
  ///
  /// 手指在顶栏或底部计时坞上时不重排，交给 DragTarget 处理「拖到时钟」。
  void _onTaskDragMove(Task task, Offset globalPosition) {
    _dragTask = task;
    _dragPointer = globalPosition;
    _updateDropTarget(globalPosition);
  }

  /// 拖拽到视口上下边缘时自动滚动：长列表才拖得到远处。
  double _edgeScrollStep(double dy) {
    final MediaQueryData media = MediaQuery.of(context);
    final double topGuard = media.padding.top + FtHeader.height + 4;
    final double bottomGuard =
        _clockOpen ? media.size.height - _dockHeight + 4 : media.size.height;
    const double band = 72;
    // 指针在顶栏/坞上时不滚动（悬在时钟上是要"投放"，不是要翻列表）
    if (dy < topGuard || dy > bottomGuard) {
      return 0;
    }
    if (dy < topGuard + band) {
      final double t = ((topGuard + band - dy) / band).clamp(0.0, 1.0);
      return -10 * t;
    }
    if (dy > bottomGuard - band) {
      final double t = ((dy - (bottomGuard - band)) / band).clamp(0.0, 1.0);
      return 10 * t;
    }
    return 0;
  }

  void _tickDragAutoScroll() {
    // 拖拽已经结束却没收到 onDragEnd（例如被系统手势打断）：自己收掉
    if (_dragging == null) {
      _dragAutoScroll?.cancel();
      _dragAutoScroll = null;
      _dragPointer = null;
      _dragTask = null;
      return;
    }
    final Offset? pointer = _dragPointer;
    final Task? task = _dragTask;
    if (pointer == null || task == null || !_scroll.hasClients) {
      return;
    }
    final double step = _edgeScrollStep(pointer.dy);
    if (step == 0) {
      return;
    }
    final ScrollPosition position = _scroll.position;
    final double next =
        (position.pixels + step).clamp(position.minScrollExtent, position.maxScrollExtent);
    if (next == position.pixels) {
      return;
    }
    _scroll.jumpTo(next);
    _updateDropTarget(pointer);
  }

  void _updateDropTarget(Offset globalPosition) {
    final List<Task> visible = _visible;
    if (visible.length < 2) {
      return;
    }

    final MediaQueryData media = MediaQuery.of(context);
    final double dy = globalPosition.dy;
    final double topGuard = media.padding.top + FtHeader.height + 4;
    final double bottomGuard =
        _clockOpen ? media.size.height - _dockHeight + 4 : media.size.height;

    if (dy < topGuard || dy > bottomGuard) {
      return;
    }

    double? firstTop;
    double? lastBottom;
    int firstBuilt = -1;
    int lastBuilt = -1;
    int target = -1;

    for (int i = 0; i < visible.length; i++) {
      final GlobalKey? key = _rowKeys[visible[i]];
      final RenderObject? object = key?.currentContext?.findRenderObject();
      if (object is! RenderBox) {
        continue;
      }
      final Offset topLeft = object.localToGlobal(Offset.zero);
      final double top = topLeft.dy;
      final double bottom = top + object.size.height;
      if (firstBuilt < 0) {
        firstTop = top;
        firstBuilt = i;
      }
      lastBottom = bottom;
      lastBuilt = i;
      if (dy >= top && dy <= bottom) {
        target = i;
      }
    }

    if (firstTop == null || lastBottom == null || firstBuilt < 0 || lastBuilt < 0) {
      return;
    }
    if (dy < firstTop - 8 || dy > lastBottom + 8) {
      return;
    }

    if (target < 0) {
      // 落在已构建行的上方/下方：就近取那一行的真实索引（不是硬编码 0）
      target = dy < firstTop ? firstBuilt : lastBuilt;
    }

    final Task? dragged = _dragTask;
    if (dragged == null) {
      return;
    }
    _moveTaskTo(dragged, target);
    if (_dropIndex != target) {
      setState(() => _dropIndex = target);
    }
  }

  void _startTaskDrag(Task task) {
    setState(() => _dragging = task);
    _dragTask = task;
    _dragPointer = null;
    _dragAutoScroll?.cancel();
    _dragAutoScroll = Timer.periodic(
      const Duration(milliseconds: 16),
      (_) => _tickDragAutoScroll(),
    );
  }

  void _endTaskDrag() {
    _dragAutoScroll?.cancel();
    _dragAutoScroll = null;
    _dragPointer = null;
    _dragTask = null;
    if (_dragging != null || _dropIndex != null) {
      setState(() {
        _dragging = null;
        _dropIndex = null;
      });
    }
    _persist();
  }

  void _moveTaskTo(Task task, int targetVisible) {    final List<Task> visible = _visible;
    final int from = visible.indexOf(task);
    if (from < 0 || targetVisible < 0 || targetVisible >= visible.length || from == targetVisible) {
      return;
    }

    final List<Task> next =
        reorderVisible(all: _tasks, visible: visible, from: from, to: targetVisible);
    if (identical(next, _tasks)) {
      return;
    }
    setState(() => _tasks = next);
  }

  /// 双击整行：编辑标题 / 备注 / 重复规则。
  Future<void> _editTaskTitle(Task task) async {
    final _TaskEdit? edit = await showFtSheet<_TaskEdit>(
      context: context,
      title: '编辑任务',
      builder: (BuildContext sheetContext) => _EditTaskSheet(
        tint: _tint,
        task: task,
        onSubmit: (_TaskEdit value) => Navigator.pop(sheetContext, value),
      ),
    );

    if (edit == null || !mounted) {
      return;
    }

    final String title = edit.title.trim();
    if (title.isEmpty) {
      _toast('标题不能空着');
      return;
    }

    final bool dueChanged = edit.dueChanged && edit.dueAt != task.dueAt;
    final bool changed = title != task.title ||
        edit.note.trim() != task.note ||
        edit.repeat != task.repeat ||
        dueChanged;
    if (!changed) {
      return;
    }

    setState(() {
      task.title = title;
      task.note = edit.note.trim();
      task.repeat = edit.repeat;
      if (dueChanged) {
        task.dueAt = edit.dueAt;
        if (edit.dueAt != null) {
          task.hasTime = true;
        }
      }
    });
    await _persist();
    if (!mounted) {
      return;
    }
    if (task.repeats && task.dueAt == null) {
      _toast('已保存；没定时的话不会自动生成下一次');
    } else {
      _toast('已更新');
    }
  }

  /// 在当前筛选下移动，保持被隐藏任务的相对位置。
  void _reorder(int oldIndex, int newIndex) {
    final List<Task> visible = _visible;
    if (oldIndex < 0 || oldIndex >= visible.length) {
      return;
    }

    // ReorderableListView 给的是「移除前」的下标，往下拖要减 1 才是最终位置
    int target = newIndex > oldIndex ? newIndex - 1 : newIndex;
    if (target < 0 || target >= visible.length || target == oldIndex) {
      return;
    }

    final List<Task> next =
        reorderVisible(all: _tasks, visible: visible, from: oldIndex, to: target);
    if (identical(next, _tasks)) {
      return;
    }
    setState(() => _tasks = next);
    _persist();
  }

  /// 日程视图：月历 + 按「已逾期 / 今天 / 明天 / 本周 / 更远 / 没定时」分组。
  ///
  /// 点日历上的某天就只看那天，再点一次取消。分组视图里不排序，
  /// 但长按仍然可以拖到时钟上。
  Widget _buildAgenda(List<Task> visible, Tint t) {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime tomorrow = today.add(const Duration(days: 1));
    final DateTime weekEnd = today.add(Duration(days: 7 - today.weekday));
    final DateTime month = _agendaMonth ?? DateTime(today.year, today.month);
    final DateTime? picked = _agendaDay;

    // 月历上的小点：哪天有任务（用全量，不受当前筛选影响）
    final Map<DateTime, int> counts = <DateTime, int>{};
    for (final Task task in _tasks) {
      final DateTime? due = task.dueAt;
      if (due == null) {
        continue;
      }
      final DateTime day = DateTime(due.year, due.month, due.day);
      counts[day] = (counts[day] ?? 0) + 1;
    }

    final List<Task> overdue = <Task>[];
    final List<Task> todayList = <Task>[];
    final List<Task> tomorrowList = <Task>[];
    final List<Task> thisWeek = <Task>[];
    final List<Task> later = <Task>[];
    final List<Task> noDue = <Task>[];
    final List<Task> pickedDay = <Task>[];

    for (final Task task in visible) {
      final DateTime? due = task.dueAt;
      if (picked != null) {
        if (due != null &&
            DateTime(due.year, due.month, due.day) ==
                DateTime(picked.year, picked.month, picked.day)) {
          pickedDay.add(task);
        }
        continue;
      }
      if (due == null) {
        noDue.add(task);
        continue;
      }
      final DateTime day = DateTime(due.year, due.month, due.day);
      if (!task.done && due.isBefore(now)) {
        overdue.add(task);
      } else if (day == today) {
        todayList.add(task);
      } else if (day == tomorrow) {
        tomorrowList.add(task);
      } else if (!day.isAfter(weekEnd)) {
        thisWeek.add(task);
      } else {
        later.add(task);
      }
    }

    final List<Widget> children = <Widget>[
      FtMonthCalendar(
        month: month,
        selected: picked,
        counts: counts,
        onPick: (DateTime day) {
          setState(() {
            _agendaDay =
                picked != null && FtMonthCalendar.dayOf(picked) == day ? null : day;
            _agendaMonth = DateTime(day.year, day.month);
          });
        },
        onMonth: (int delta) {
          setState(() {
            _agendaMonth = DateTime(month.year, month.month + delta);
          });
        },
      ),
    ];

    if (picked != null) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: FtSpace.sm, bottom: FtSpace.xs),
          child: Row(
            children: <Widget>[
              Text(
                '只看 ${_agendaDayLabel(picked)}',
                style: FtType.caption(t.inkSoft),
              ),
              const SizedBox(width: FtSpace.sm),
              Text(
                '${pickedDay.length} 条',
                style: FtType.mono(t.inkFaint, size: 11, weight: FontWeight.w500),
              ),
              const Spacer(),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _agendaDay = null),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: FtSpace.xs),
                  child: Text('清除', style: FtType.caption(t.accent)),
                ),
              ),
            ],
          ),
        ),
      );
    }

    void section(String label, List<Task> items) {
      if (items.isEmpty) {
        return;
      }
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: FtSpace.md, bottom: FtSpace.xs),
          child: Row(
            children: <Widget>[
              Text(label, style: FtType.caption(t.inkSoft)),
              const SizedBox(width: 6),
              Text(
                '${items.length}',
                style: FtType.mono(t.inkFaint, size: 11, weight: FontWeight.w500),
              ),
              const SizedBox(width: FtSpace.sm),
              Expanded(child: Divider(color: t.divider, height: 1)),
            ],
          ),
        ),
      );
      for (final Task task in items) {
        children.add(
          FtCollapse(
            collapsed: _removing.contains(task.id),
            child: _taskRowFor(task, 0, agenda: true),
          ),
        );
      }
    }

    if (picked != null) {
      if (pickedDay.isEmpty) {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: FtSpace.xl),
            child: Center(
              child: Text('这天没有任务', style: FtType.caption(t.inkFaint)),
            ),
          ),
        );
      } else {
        section(_agendaDayLabel(picked), pickedDay);
      }
    } else {
      section('已逾期', overdue);
      section('今天', todayList);
      section('明天', tomorrowList);
      section('本周', thisWeek);
      section('更远', later);
      section('没定时', noDue);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }

  String _agendaDayLabel(DateTime day) {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final int diff = DateTime(day.year, day.month, day.day).difference(today).inDays;
    switch (diff) {
      case 0:
        return '今天';
      case 1:
        return '明天';
      case -1:
        return '昨天';
    }
    return '${day.month} 月 ${day.day} 日';
  }

  Widget _buildFooter(Tint t) {
    // 多选时底部固定条接管操作，这里留白
    if (_selectingMode) {
      return const SizedBox.shrink();
    }

    final int left = _tasks.length - _doneCount;
    return Row(
      children: <Widget>[
        Text(
          '剩余 $left 项 · 共 ${_tasks.length} 项',
          style: FtType.caption(t.inkFaint),
        ),
        const Spacer(),
        if (_tasks.isNotEmpty)
          FtButton(
            label: '多选',
            tone: FtButtonTone.ghost,
            dense: true,
            onPressed: _startSelecting,
          ),
        if (_doneCount > 0) ...<Widget>[
          const SizedBox(width: FtSpace.sm),
          FtButton(
            label: '清除完成项',
            tone: FtButtonTone.ghost,
            dense: true,
            onPressed: _clearCompleted,
          ),
        ],
      ],
    );
  }

  // ---- 多选 ----

  void _startSelecting() {
    setState(() {
      _selectingMode = true;
      _selected.clear();
      // 多选时把计时坞收起来，底部让给多选操作条
      _clockOpen = false;
    });
  }

  void _cancelSelecting() {
    setState(() {
      _selectingMode = false;
      _selected.clear();
    });
  }

  void _toggleSelected(Task task) {
    setState(() {
      if (!_selected.add(task.id)) {
        _selected.remove(task.id);
      }
    });
  }

  void _selectAll() {
    final List<Task> visible = _visible;
    setState(() {
      if (_selected.length == visible.length) {
        _selected.clear();
      } else {
        _selected
          ..clear()
          ..addAll(visible.map((Task task) => task.id));
      }
    });
  }

  void _completeSelected() {
    final List<Task> picked =
        _visible.where((Task task) => _selected.contains(task.id) && !task.done).toList();
    if (picked.isEmpty) {
      _toast('选中的都已经完成了');
      return;
    }

    final List<Task> snapshot = List<Task>.of(_tasks);
    for (final Task task in picked) {
      // 批量完成不逐条弹提示，最后给一条带撤销的
      _markDone(task, quiet: true);
    }
    _cancelSelecting();

    _toast(
      '已完成 ${picked.length} 条',
      action: FtToastAction(
        label: '撤销',
        onTap: () {
          if (!mounted) {
            return;
          }
          setState(() => _tasks = snapshot);
          _persist();
        },
      ),
    );
  }

  void _deleteSelected() {
    final List<Task> picked =
        _visible.where((Task task) => _selected.contains(task.id)).toList();
    if (picked.isEmpty) {
      return;
    }

    final List<Task> snapshot = List<Task>.of(_tasks);
    setState(() {
      _tasks = _tasks.where((Task task) => !_selected.contains(task.id)).toList();
      _selectingMode = false;
      _selected.clear();
    });
    _persist();

    _toast(
      '已删除 ${picked.length} 条',
      action: FtToastAction(
        label: '撤销',
        onTap: () {
          if (!mounted) {
            return;
          }
          setState(() => _tasks = snapshot);
          _persist();
        },
      ),
    );
  }

  // ---- 子任务 ----

  Future<void> _editSubtasks(Task task) async {
    final List<SubTask>? next = await showFtSheet<List<SubTask>>(
      context: context,
      title: '子任务',
      builder: (BuildContext sheetContext) => _SubtasksSheet(
        tint: _tint,
        initial: task.subtasks,
        onSubmit: (List<SubTask> value) => Navigator.pop(sheetContext, value),
      ),
    );

    if (next == null || !mounted) {
      return;
    }

    setState(() => task.subtasks = next);
    await _persist();
    if (!mounted) {
      return;
    }
    if (task.subtasksAllDone && !task.done) {
      _toast('子任务都完成了，可以勾掉这条了');
    }
  }

  static String _todayLabel() {
    final DateTime now = DateTime.now();
    const List<String> weekdays = <String>[
      '星期一',
      '星期二',
      '星期三',
      '星期四',
      '星期五',
      '星期六',
      '星期日',
    ];
    return '${now.month} 月 ${now.day} 日 · ${weekdays[now.weekday - 1]}';
  }
}

/// 定时的短标签：今天 18:00 / 明天 09:00 / 12-24 07:45。
///
/// 统一走 [Task.formatDue]，避免预览、胶囊、行内三处各写一套格式。
String _formatDue(DateTime due) => Task.formatDue(due);

/// 顶栏底边的发丝线 + 24px 渐变：滚到 64px 才完全出现，滚回顶部严格为 0。
class _HeaderScrim extends StatelessWidget {
  const _HeaderScrim({required this.tint, required this.scroll});

  final Tint tint;
  final ValueListenable<double> scroll;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: scroll,
      builder: (BuildContext context, _) {
        final double p = (scroll.value / 64).clamp(0.0, 1.0);
        if (p <= 0) {
          return const SizedBox(height: 25);
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Opacity(opacity: p, child: Container(height: 1, color: tint.divider)),
            Container(
              height: 24,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    tint.bg.withValues(alpha: 0.72 * p),
                    tint.bg.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 空状态图标：缓慢上下漂浮，避免静止画面显得“死”。减少动画时完全静止。
class _FloatingIcon extends StatefulWidget {
  const _FloatingIcon({required this.color, required this.accent});

  final Color color;
  final Color accent;

  @override
  State<_FloatingIcon> createState() => _FloatingIconState();
}

class _FloatingIconState extends State<_FloatingIcon> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      return;
    }
    _started = true;
    if (!FtMotion.reduced(context)) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Widget icon = Icon(
      Icons.check_circle_outline,
      size: 42,
      color: widget.color,
    );
    if (FtMotion.reduced(context)) {
      return icon;
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        final double t = Curves.easeInOut.transform(_controller.value);
        return Transform.translate(
          offset: Offset(0, -5 + t * 10),
          child: Icon(
            Icons.check_circle_outline,
            size: 42,
            color: Color.lerp(widget.color, widget.accent, t * 0.35),
          ),
        );
      },
    );
  }
}
/// 顶栏的计时按钮：同时是 DragTarget。
///
/// - [armed]：有任务被拖起（还没到它头上）——先放大、变橙、亮一圈，告诉用户「丢这儿」；
/// - 悬停：再放大一档、光圈更亮。
class _ClockDropTarget extends StatelessWidget {
  const _ClockDropTarget({
    required this.armed,
    required this.onTap,
    required this.onAccept,
  });

  /// 有任务正在被拖动。
  final bool armed;

  final VoidCallback onTap;
  final ValueChanged<Task> onAccept;

  @override
  Widget build(BuildContext context) {
    final Tint t = FtTheme.of(context);

    return DragTarget<Task>(
      onWillAcceptWithDetails: (DragTargetDetails<Task> details) => true,
      onAcceptWithDetails: (DragTargetDetails<Task> details) => onAccept(details.data),
      builder: (
        BuildContext context,
        List<Task?> candidateData,
        List<dynamic> rejectedData,
      ) {
        final bool hovering = candidateData.isNotEmpty;
        final bool lit = hovering || armed;

        return AnimatedScale(
          // 拖起就长大一档；真悬停在上面再长一档。
          // 34 → 38 → 41.5，都在顶栏 52 的高度里，不会被玻璃层的 ClipRect 切掉。
          scale: hovering ? 1.22 : (armed ? 1.12 : 1),
          duration: FtMotion.of(context, FtMotion.quick),
          curve: FtMotion.releaseCurve,
          child: FtOrb(
            size: 34,
            filled: lit,
            elevated: lit,
            onTap: onTap,
            child: Icon(
              hovering ? Icons.alarm_on : Icons.alarm_outlined,
              size: 18,
              color: lit ? t.onAccent : t.inkSoft,
            ),
          ),
        );
      },
    );
  }
}

/// 空状态：插画 + 引导文案 + 橙色按钮。
class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.tint, required this.onAdd});

  final Tint tint;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: FtSpace.xl),
      child: Column(
        children: <Widget>[
          SizedBox(
            width: 140,
            height: 116,
            child: _Breathing(child: CustomPaint(painter: _EmptyIllustration(tint: tint))),
          ),
          const SizedBox(height: FtSpace.lg),
          Text('写下第一件要做的事', style: FtType.title(tint.ink)),
          const SizedBox(height: FtSpace.xs),
          Text('今天只做三件也行', style: FtType.caption(tint.inkFaint)),
          const SizedBox(height: FtSpace.lg),
          FtButton(
            label: '添加第一件事',
            icon: Icons.add,
            onPressed: onAdd,
          ),
        ],
      ),
    );
  }
}

class _EmptyIllustration extends CustomPainter {
  _EmptyIllustration({required this.tint});

  final Tint tint;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect card = Rect.fromLTWH(
      size.width * 0.10,
      size.height * 0.08,
      size.width * 0.72,
      size.height * 0.72,
    );
    final RRect rrect = RRect.fromRectAndRadius(card, const Radius.circular(14));

    canvas.drawRRect(rrect.shift(const Offset(0, 6)), Paint()..color = tint.shadow);
    canvas.drawRRect(rrect, Paint()..color = tint.surface);
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = tint.line,
    );

    final Paint line = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = tint.line;
    for (int i = 0; i < 3; i++) {
      final double y = card.top + 20 + i * 14;
      final double right = i == 2 ? card.left + 60 : card.left + 96;
      canvas.drawLine(Offset(card.left + 16, y), Offset(right, y), line);
    }

    final Offset badge = Offset(card.right - 10, card.bottom - 6);
    canvas.drawCircle(badge, 17, Paint()..color = tint.accent);
    final Path check = Path()
      ..moveTo(badge.dx - 7, badge.dy)
      ..lineTo(badge.dx - 2, badge.dy + 5)
      ..lineTo(badge.dx + 8, badge.dy - 6);
    canvas.drawPath(
      check,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = tint.onAccent,
    );

    final Paint spark = Paint()..color = tint.accent.withValues(alpha: 0.35);
    canvas.drawCircle(Offset(size.width * 0.88, size.height * 0.18), 3, spark);
    canvas.drawCircle(Offset(size.width * 0.08, size.height * 0.78), 2, spark);
  }

  @override
  bool shouldRepaint(_EmptyIllustration oldDelegate) => oldDelegate.tint != tint;
}

/// 主题档位的一项（跟系统 / 浅色 / 深色）。
class _ThemeOption {
  const _ThemeOption({required this.mode, required this.label, required this.icon});

  final ThemeMode mode;
  final String label;
  final IconData icon;
}

/// 缓慢呼吸：空状态插画用，2.4s 一个来回。
class _Breathing extends StatefulWidget {
  const _Breathing({required this.child, this.min = 0.985, this.max = 1.02});

  final Widget child;
  final double min;
  final double max;

  @override
  State<_Breathing> createState() => _BreathingState();
}

class _BreathingState extends State<_Breathing> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: FtMotion.breath,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      return;
    }
    _started = true;
    if (!FtMotion.reduced(context)) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (FtMotion.reduced(context)) {
      return widget.child;
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        final double t = Curves.easeInOut.transform(_controller.value);
        return Transform.scale(
          scale: widget.min + (widget.max - widget.min) * t,
          child: child,
        );
      },
      child: widget.child,
    );
  }
}
/// 多选时固定在底部的操作条。
class _SelectionBar extends StatelessWidget {
  const _SelectionBar({
    required this.tint,
    required this.count,
    required this.onSelectAll,
    required this.onCancel,
    this.onComplete,
    this.onDelete,
  });

  final Tint tint;
  final int count;
  final VoidCallback onSelectAll;
  final VoidCallback onCancel;
  final VoidCallback? onComplete;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final Tint t = tint;

    return Container(
      padding: const EdgeInsets.fromLTRB(FtSpace.md, FtSpace.xs, FtSpace.xs, FtSpace.xs),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(FtRadius.full),
        border: Border.all(color: t.line),
        boxShadow: <BoxShadow>[
          BoxShadow(color: t.shadow, blurRadius: 24, offset: const Offset(0, 10)),
        ],
      ),
      child: Row(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: FtSpace.xs),
            child: Text(
              count == 0 ? '点任务来选' : '已选 $count 条',
              style: FtType.caption(t.inkSoft),
            ),
          ),
          const Spacer(),
          FtButton(
            label: '全选',
            tone: FtButtonTone.ghost,
            dense: true,
            onPressed: onSelectAll,
          ),
          const SizedBox(width: FtSpace.xs),
          FtButton(
            label: '完成',
            tone: FtButtonTone.soft,
            dense: true,
            onPressed: onComplete,
          ),
          const SizedBox(width: FtSpace.xs),
          FtButton(
            label: '删除',
            tone: FtButtonTone.ghost,
            dense: true,
            onPressed: onDelete,
          ),
          const SizedBox(width: FtSpace.xs),
          FtIconButton(
            icon: Icons.close,
            size: 30,
            iconSize: 16,
            tooltip: '取消多选',
            onTap: onCancel,
          ),
        ],
      ),
    );
  }
}