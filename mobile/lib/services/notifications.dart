import 'dart:async';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../models/task.dart';

/// 系统通知：倒计时到点 + 任务截止提醒。
///
/// 依赖 `flutter_local_notifications`。初始化失败（权限被拒、平台实现缺失、
/// 老系统不支持）时整个类静默降级：`ready == false`，界面上的提醒继续由
/// 应用内的轻提示 + 震动完成，不会因为通知不可用而崩。
///
/// 初始化放在首帧之后做（需要 Activity 才能弹权限框）；`init()` 幂等，
/// 失败后可重试。早于它调用的 `syncDue` 会等它，等不到就跳过。
class AppNotifications {
  AppNotifications._();

  static final AppNotifications instance = AppNotifications._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();

  Future<void>? _initFuture;
  bool _ready = false;
  bool _enabled = true;
  bool _granted = false;

  /// 排期串行化：两次快速改动别让「清空」和「排新的」交错。
  Future<void> _queue = Future<void>.value();

  /// 上一次成功排期的「截止指纹」和是否排过。
  String _lastSignature = '';
  bool _synced = false;

  bool get ready => _ready;
  bool get enabled => _enabled;

  /// 系统通知权限是否拿到了（Android 13+ 需要用户点同意）。
  bool get granted => _granted;

  /// 倒计时通知固定用一个 id。
  static const int _timerId = 1;

  /// 进行中的倒计时（通知栏里的常驻条目）用另一个 id。
  static const int _liveTimerId = 2;

  /// 截止提醒从 1000 开始编号。
  static const int _dueBase = 1000;

  /// 截止提醒最多排这么多条（按到期时间最近优先，不是按清单顺序）。
  static const int _dueMax = 120;

  /// 精确闹钟被系统拒绝过一次后就不再尝试，直接用不精确排期。
  bool _exactDenied = false;

  Future<void> init() {
    return _initFuture ??= _doInit();
  }

  /// 初始化图标资源：优先用单色小图标；万一构建时没注入 drawable（本地直接 flutter run），
  /// 退回启动器图标。否则 `initialize` 会抛 InvalidIconException，权限申请也一起失效。
  static const List<String> _initIcons = <String>[
    '@drawable/ic_stat_firetick',
    '@mipmap/ic_launcher',
  ];

  Future<void> _doInit() async {
    try {
      tzdata.initializeTimeZones();
      bool ready = false;
      for (final String icon in _initIcons) {
        try {
          final bool? ok = await _plugin.initialize(
            InitializationSettings(android: AndroidInitializationSettings(icon)),
          );
          if (ok ?? true) {
            ready = true;
            break;
          }
        } catch (error) {
          debugPrint('通知初始化失败（$icon）：$error');
        }
      }
      _ready = ready;
      if (!_ready) {
        // 允许下一次（例如屏幕亮起/回到前台）再试
        _initFuture = null;
        return;
      }
      // 权限由首页在就绪后主动申请：这里只初始化，避免"查询"跑到"授权"前面
      unawaited(cancelLiveCountdown());
    } catch (error, stack) {
      debugPrint('通知初始化失败：$error\n$stack');
      _ready = false;
      _initFuture = null;
    }
  }

  /// Android 13+ 需要运行时权限；低版本直接返回 true。
  Future<bool> requestPermission() async {
    try {
      final bool? granted = await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      _granted = granted ?? true;
      return _granted;
    } catch (error) {
      debugPrint('申请通知权限失败：$error');
      return _granted;
    }
  }

  /// 先申请、再查一次真实状态。
  ///
  /// 不能先查：Android 13 权限框还开着时 `areNotificationsEnabled()` 一定是 false，
  /// 会误报"权限没开"，用户点了允许也不会再刷新。
  Future<bool> ensurePermission() async {
    await requestPermission();
    return refreshPermission();
  }

  /// 查一下现在到底能不能发（用户可能在系统设置里关掉了，或者当初拒绝了）。
  ///
  /// 不弹任何框：用来在界面上说清楚"提醒为什么不响"。
  Future<bool> refreshPermission() async {
    try {
      final bool? enabled = await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.areNotificationsEnabled();
      _granted = enabled ?? _granted;
      return _granted;
    } catch (error) {
      debugPrint('查询通知权限失败：$error');
      return _granted;
    }
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    if (!value) {
      await cancelDue();
      await cancelTimer();
      await cancelLiveCountdown();
    }
  }

  /// 用户主动点「精确提醒」时才离开 App 去系统设置页。
  Future<bool> requestExactAlarms() async {
    try {
      final bool? allowed = await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestExactAlarmsPermission();
      _exactDenied = allowed != true;
      return allowed == true;
    } catch (error) {
      debugPrint('申请精确闹钟失败：$error');
      _exactDenied = true;
      return false;
    }
  }

  /// 统一的排期入口：先精确、失败再退不精确。
  Future<void> _schedule({
    required int id,
    required String title,
    required String body,
    required DateTime when,
    required NotificationDetails details,
    String? payload,
  }) async {
    final List<AndroidScheduleMode> modes = _exactDenied
        ? <AndroidScheduleMode>[AndroidScheduleMode.inexactAllowWhileIdle]
        : <AndroidScheduleMode>[
            AndroidScheduleMode.exactAllowWhileIdle,
            AndroidScheduleMode.inexactAllowWhileIdle,
          ];

    Object? lastError;
    for (final AndroidScheduleMode mode in modes) {
      try {
        await _plugin.zonedSchedule(
          id,
          title,
          body,
          tz.TZDateTime.from(when, tz.local),
          details,
          androidScheduleMode: mode,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          payload: payload,
        );
        _exactDenied = mode != AndroidScheduleMode.exactAllowWhileIdle;
        return;
      } catch (error) {
        lastError = error;
        if (mode == AndroidScheduleMode.exactAllowWhileIdle) {
          // 精确闹钟不让用：后面都走不精确，别再每条都撞一次
          _exactDenied = true;
        }
      }
    }
    debugPrint('通知排期失败：$lastError');
  }

  /// 在通知栏挂一条"进行中"的倒计时。
  ///
  /// - 剩余时间交给系统 chronometer（`when` + `usesChronometer`）自己走秒；
  /// - 重要度压到 low、静音，只是安静地挂在通知栏里；
  /// - 标题就是任务名，正文是截止时间。
  Future<void> showLiveCountdown({
    required DateTime endAt,
    required Duration remaining,
    String? title,
    String? subtitle,
  }) async {
    final Future<void>? pending = _initFuture;
    if (pending != null) {
      await pending;
    }
    if (!_ready || !_enabled) {
      return;
    }
    final String heading =
        (title == null || title.trim().isEmpty) ? '倒计时' : title.trim();
    final String body =
        (subtitle == null || subtitle.trim().isEmpty) ? '专注中' : subtitle.trim();

    try {
      await _plugin.show(
        _liveTimerId,
        heading,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            'firetick_timer_live',
            '进行中的倒计时',
            channelDescription: '倒计时在通知栏里实时显示剩余时间',
            importance: Importance.low,
            priority: Priority.low,
            ongoing: true,
            autoCancel: false,
            onlyAlertOnce: true,
            showWhen: true,
            when: endAt.millisecondsSinceEpoch,
            usesChronometer: true,
            chronometerCountDown: true,
            // 进程被杀时也别让这条常驻通知一直挂着：到点后自动消失
            timeoutAfter: remaining.inMilliseconds + 5000,
            color: const Color(0xFFD97757),
            silent: true,
            category: AndroidNotificationCategory.stopwatch,
            visibility: NotificationVisibility.public,
          ),
        ),
        payload: 'timer',
      );
    } catch (error) {
      debugPrint('显示倒计时通知失败：$error');
    }
  }

  /// 倒计时归零后的最终通知：替换"进行中"那条，不再出现负数计时。
  Future<void> showTimerFinished({String? taskTitle}) async {
    final Future<void>? pending = _initFuture;
    if (pending != null) {
      await pending;
    }
    if (!_ready || !_enabled) {
      return;
    }
    final String body = (taskTitle == null || taskTitle.trim().isEmpty)
        ? '倒计时结束'
        : taskTitle.trim();
    try {
      await _plugin.show(
        _timerId,
        '任务时间到了',
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'firetick_timer',
            '倒计时',
            channelDescription: '倒计时结束时提醒',
            importance: Importance.max,
            priority: Priority.high,
            autoCancel: true,
            category: AndroidNotificationCategory.alarm,
          ),
        ),
        payload: 'timer',
      );
    } catch (error) {
      debugPrint('显示"时间到了"通知失败：$error');
    }
  }

  Future<void> cancelLiveCountdown() async {
    if (!_ready) {
      return;
    }
    try {
      await _plugin.cancel(_liveTimerId);
    } catch (_) {}
  }

  static const NotificationDetails _dueDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'firetick_due',
      '任务定时',
      channelDescription: '任务到点时提醒',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  static const NotificationDetails _timerDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'firetick_timer',
      '倒计时',
      channelDescription: '倒计时结束时提醒',
      importance: Importance.max,
      priority: Priority.high,
    ),
  );

  /// 按当前清单重排「截止提醒」。已经排过同样的内容就直接跳过。
  ///
  /// [lead] 是提前多久提醒（0 = 到点才提醒）。
  Future<void> syncDue(List<Task> tasks, {Duration lead = Duration.zero}) {
    final List<Task> snapshot = List<Task>.of(tasks);
    final int leadMinutes = lead.inMinutes;
    final Future<void> next = _queue
        .catchError((Object _) {})
        .then((_) => _syncDue(snapshot, leadMinutes));
    _queue = next.catchError((Object _) {});
    return next;
  }

  Future<void> _syncDue(List<Task> tasks, int leadMinutes) async {
    final Future<void>? pending = _initFuture;
    if (pending != null) {
      await pending;
    }
    if (!_ready || !_enabled) {
      return;
    }

    final String signature = '${_signatureOf(tasks)}#$leadMinutes';
    if (_synced && signature == _lastSignature) {
      return;
    }

    try {
      await cancelDue();
      final DateTime now = DateTime.now();

      // 先算出所有要排的，按「到期时间最近」排序再截断：
      // 按清单顺序截断会让排在后面的任务永远收不到提醒。
      final List<MapEntry<DateTime, Task>> planned = <MapEntry<DateTime, Task>>[];
      for (final Task task in tasks) {
        final DateTime? due = task.dueAt;
        if (due == null || task.done) {
          continue;
        }
        final DateTime when = due.subtract(Duration(minutes: leadMinutes));
        if (!when.isAfter(now)) {
          continue;
        }
        planned.add(MapEntry<DateTime, Task>(when, task));
      }
      planned.sort((MapEntry<DateTime, Task> a, MapEntry<DateTime, Task> b) =>
          a.key.compareTo(b.key));

      int index = 0;
      for (final MapEntry<DateTime, Task> entry in planned.take(_dueMax)) {
        final Task task = entry.value;
        final DateTime when = entry.key;
        final DateTime due = task.dueAt!;
        try {
          await _schedule(
            id: _dueBase + index,
            title: '该做「${task.title}」了',
            body: _whenLabel(due),
            when: when,
            details: _dueDetails,
            payload: task.id,
          );
          index++;
        } catch (error) {
          // 单条失败不连累后面的
          debugPrint('单条截止提醒排期失败：$error');
        }
      }
      _lastSignature = signature;
      _synced = true;
    } catch (error) {
      debugPrint('排定截止提醒失败：$error');
    }
  }

  /// 倒计时开始：在结束时刻提醒（带上任务名，到点时说清楚是哪件事）。
  Future<void> scheduleTimer(DateTime endAt, {String? taskTitle}) async {
    final Future<void>? pending = _initFuture;
    if (pending != null) {
      await pending;
    }
    if (!_ready || !_enabled) {
      return;
    }
    final String body = (taskTitle == null || taskTitle.trim().isEmpty)
        ? '倒计时结束'
        : taskTitle.trim();
    try {
      await _plugin.cancel(_timerId);
      await _schedule(
        id: _timerId,
        title: '任务时间到了',
        body: body,
        when: endAt,
        details: _timerDetails,
      );
    } catch (error) {
      debugPrint('排定倒计时提醒失败：$error');
    }
  }

  Future<void> cancelTimer() async {
    final Future<void>? pending = _initFuture;
    if (pending != null) {
      await pending;
    }
    if (!_ready) {
      return;
    }
    try {
      await _plugin.cancel(_timerId);
    } catch (_) {}
  }

  Future<void> cancelDue() async {
    if (!_ready) {
      return;
    }
    try {
      for (int i = 0; i < _dueMax; i++) {
        await _plugin.cancel(_dueBase + i);
      }
    } catch (_) {}
  }

  /// 「谁的截止时间是什么」的指纹：拖排序、切筛选这些不算变化，不重排通知。
  static String _signatureOf(List<Task> tasks) {
    final List<String> parts = <String>[];
    for (final Task task in tasks) {
      final DateTime? due = task.dueAt;
      if (due == null || task.done) {
        continue;
      }
      parts.add('${task.id}@${due.millisecondsSinceEpoch}@${task.title}');
    }
    parts.sort();
    return parts.join('|');
  }

  /// 通知正文用绝对时间：排期那一刻就算好，隔天响也不会变成「明天」。
  static String _whenLabel(DateTime due) {
    final String mm = due.month.toString().padLeft(2, '0');
    final String dd = due.day.toString().padLeft(2, '0');
    final String hm =
        '${due.hour.toString().padLeft(2, '0')}:${due.minute.toString().padLeft(2, '0')}';
    return '$mm-$dd $hm';
  }
}
