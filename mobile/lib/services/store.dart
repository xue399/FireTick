import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/task.dart';

/// 本地存储：应用文档目录下的 FireTick/data.json。
///
/// 与桌面版同一套 JSON 结构（Version / Tasks / Theme），字段契约见
/// `docs/data-contract.md`。
///
/// 同一个目录里还有：
/// - `state.json`：移动端自己的小状态（比如“启动揭示已经播过了”），
///   不动 data.json，避免破坏和桌面版的数据兼容；
/// - `backups/`：每次覆盖前的自动备份，只留最近 7 份（后台轮转，界面上没有入口）。
class Store {
  static const _fileName = 'data.json';
  static const _stateFileName = 'state.json';
  static const _backupFolder = 'backups';
  static const int _keepBackups = 7;

  /// 写盘串行化：连续勾选/删除时，后一次保存要等前一次写完，
  /// 否则两个临时文件会互相踩（rename 到一半再被删）。
  ///
  /// 静态的：`Store` 在 main 和页面里各有一个实例，队列要共用一条。
  static Future<void> _pending = Future<void>.value();

  Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}FireTick');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  Future<File> _dataFile() async {
    final dir = await _dir();
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  Future<File> dataFile() => _dataFile();

  /// 只读 `data.json` 里的 `Theme`（老版本把主题存在这，后来搬到 state.json）。
  ///
  /// 用于升级迁移：`state.json` 里还没有 `ThemeMode` 时，沿用桌面端选的外观。
  /// 解析失败不隔离文件、不抛异常，只是返回 null。
  Future<String?> readThemeHint() async {
    try {
      final file = await _dataFile();
      if (!file.existsSync()) {
        return null;
      }
      final Object? raw = jsonDecode(await file.readAsString());
      if (raw is Map) {
        final Object? theme = raw['Theme'];
        return theme?.toString();
      }
    } catch (_) {}
    return null;
  }

  Future<(List<Task>, String)> load() async {
    final file = await _dataFile();
    if (!file.existsSync()) {
      return (<Task>[], 'light');
    }

    try {
      final raw = jsonDecode(await file.readAsString());
      final list = _uniqueIds((raw['Tasks'] as List? ?? const [])
          .map((e) => Task.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList());
      final theme = (raw['Theme'] ?? 'light').toString();
      return (list, theme);
    } catch (_) {
      // 文件损坏：原样留档，按空清单启动，不静默丢数据
      try {
        final stamp = DateTime.now().millisecondsSinceEpoch;
        await file.rename('${file.path}.corrupt-$stamp.json');
      } catch (_) {}
      return (<Task>[], 'light');
    }
  }

  /// 保证 Id 唯一：桌面版手工改过、或者同一份数据导两次，都可能撞 Id。
  /// 撞了会让列表的 key 重复（渲染层直接报错），所以在这里一次性修掉。
  ///
  /// 只换 Id，**不重建对象**：以前这里手写 `Task(...)` 只搬六个字段，
  /// 撞 Id 的那条会把备注、重复规则、子任务、完成时间全丢掉。
  static List<Task> _uniqueIds(List<Task> tasks) {
    final Set<String> seen = <String>{};
    int counter = 0;

    return tasks.map((Task task) {
      final bool fresh = task.id.isEmpty || !seen.add(task.id);
      if (!fresh) {
        return task;
      }
      final String id = 'fix-${DateTime.now().microsecondsSinceEpoch}-${counter++}';
      seen.add(id);
      return task.copy(newId: id);
    }).toList();
  }

  /// 保存任务清单。
  ///
  /// 不再接收 theme：移动端的明暗档位存在 `state.json` 的 `ThemeMode` 里，
  /// `data.json` 的 `Theme` 是**桌面端**的窗口外观，移动端只读不写。
  /// 写之前会把现有文件读回来合并，`Theme`、`Desktop` 以及以后新增的顶层字段
  /// 原样保留——否则手机存一次就把桌面选的皮肤抹了。
  Future<void> save(List<Task> tasks) {
    // 队列里上一次的失败不能挡住这一次，所以先吞掉再排
    final Future<void> next = _pending
        .catchError((Object _) {})
        .then((_) async => _writeData(await _buildPayload(tasks)));
    // 队列本身也不带错误往下传，否则后面所有保存都会被跳过
    _pending = next.catchError((Object _) {});
    return next;
  }

  /// 在现有 `data.json` 的基础上只替换 `Tasks`，其余顶层字段保留。
  Future<String> _buildPayload(List<Task> tasks) async {
    Map<String, dynamic>? existing;
    final file = await _dataFile();
    if (file.existsSync()) {
      try {
        final Object? raw = jsonDecode(await file.readAsString());
        if (raw is Map) {
          existing = Map<String, dynamic>.from(raw);
        }
      } catch (_) {
        // 文件坏了就当没有：随后 _writeData 会把它轮转进 backups/
      }
    }
    return const JsonEncoder.withIndent('  ').convert(
      mergeDataPayload(existing, tasks),
    );
  }

  Future<void> _writeData(String text) async {
    final file = await _dataFile();
    // 每次覆盖前把上一份留档：手滑删错、导入砸了都还能捞回来
    try {
      await _rotateBackup(file);
    } catch (_) {}
    await _writeAtomically(file, text);
  }

  /// 把当前 data.json 复制进 backups/，只留最近 [_keepBackups] 份。
  Future<void> _rotateBackup(File file) async {
    if (!file.existsSync()) {
      return;
    }
    final dir = Directory('${file.parent.path}${Platform.pathSeparator}$_backupFolder');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }

    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '')
        .replaceAll('.', '')
        .substring(0, 17)
        .replaceAll('T', '-');
    final copy = File('${dir.path}${Platform.pathSeparator}data-$stamp.json');
    if (!copy.existsSync()) {
      await copy.writeAsString(await file.readAsString(), flush: true);
    }

    final List<File> backups = dir
        .listSync()
        .whereType<File>()
        .where((File item) => item.path.endsWith('.json'))
        .toList()
      ..sort((File a, File b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    for (final File old in backups.skip(_keepBackups)) {
      try {
        old.deleteSync();
      } catch (_) {}
    }
  }

  /// 从已经解码好的 JSON 里取出任务（纯函数，方便直接测）。
  ///
  /// 空标题的行会被丢掉；Id 冲突会被修成唯一的，且**不改动其它字段**。
  static List<Task> readTasksSync(Map<String, dynamic> json) {
    final List<Task> list = (json['Tasks'] as List? ?? const <dynamic>[])
        .map((dynamic e) => Task.fromJson(Map<String, dynamic>.from(e as Map)))
        .where((Task t) => t.title.isNotEmpty)
        .toList();
    return _uniqueIds(list);
  }

  Future<void> _writeAtomically(File file, String text) async {
    final tmp = File('${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
    await tmp.writeAsString(text, flush: true);
    try {
      // Android/Linux 上 rename 直接覆盖旧文件，是原子的；
      // 先删再改名会留下「文件不存在」的窗口，掉电就是整份数据没了。
      await tmp.rename(file.path);
    } on FileSystemException {
      // Windows 这类不允许覆盖的平台再退回删+改
      if (file.existsSync()) {
        await file.delete();
      }
      await tmp.rename(file.path);
    }
  }

  // ---- 移动端自己的小状态（state.json）----

  Future<File> _stateFile() async {
    final dir = await _dir();
    return File('${dir.path}${Platform.pathSeparator}$_stateFileName');
  }

  Future<Map<String, dynamic>> loadState() async {
    final file = await _stateFile();
    if (!file.existsSync()) {
      return <String, dynamic>{};
    }
    try {
      final raw = jsonDecode(await file.readAsString());
      return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<void> saveState(Map<String, dynamic> state) {
    final text = const JsonEncoder.withIndent('  ').convert(state);
    // 和 data.json 共用同一条写盘队列，避免两个 state 写并发互相踩
    final Future<void> next = _pending.catchError((Object _) {}).then((_) async {
      await _writeAtomically(await _stateFile(), text);
    });
    _pending = next.catchError((Object _) {});
    return next;
  }

  /// 启动揭示是否已经播过（只播一次）。
  Future<bool> launchSeen() async {
    final Map<String, dynamic> state = await loadState();
    return state['LaunchSeen'] == true;
  }

  Future<void> markLaunchSeen() async {
    final Map<String, dynamic> state = await loadState();
    state['LaunchSeen'] = true;
    await saveState(state);
  }
}

/// 把 [tasks] 合进已有的 `data.json` 结构：**只替换 `Tasks`**。
///
/// `Theme`（桌面端窗口外观）、`Desktop` 以及以后新增的顶层字段都原样保留——
/// 以前移动端每次保存都重写整份文件并把 `Theme` 设成自己的明暗，结果手机开一次
/// 夜间模式，桌面下次启动就变黑。
///
/// 抽成顶层纯函数是为了能直接测，不必依赖 path_provider。
Map<String, dynamic> mergeDataPayload(
  Map<String, dynamic>? existing,
  List<Task> tasks,
) {
  final Map<String, dynamic> payload = existing == null
      ? <String, dynamic>{}
      : Map<String, dynamic>.from(existing);
  payload['Version'] = payload['Version'] ?? 1;
  payload['Tasks'] = tasks.map((Task task) => task.toJson()).toList();
  return payload;
}
