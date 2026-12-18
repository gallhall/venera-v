import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/widgets.dart' show ChangeNotifier, VoidCallback, visibleForTesting;
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/download.dart';
import 'package:venera/utils/io.dart';

/// The download queue: the tasks not yet completed, in order, kept across
/// restarts.
///
/// Comic tasks download one at a time, the first one first; a video task
/// starts as soon as it is added and runs alongside the others.
class DownloadQueue with ChangeNotifier {
  static DownloadQueue? _instance;

  /// The app's queue, saved in `downloading_tasks.json`; completed tasks go
  /// to the local library.
  factory DownloadQueue() => _instance ??= DownloadQueue.custom(
    read: () {
      var file = File(FilePath.join(App.dataPath, _fileName));
      return file.existsSync() ? file.readAsStringSync() : null;
    },
    write: (json) => writeStringAtomically(
        File(FilePath.join(App.dataPath, _fileName)), json),
    discard: () =>
        setAsideUnreadable(File(FilePath.join(App.dataPath, _fileName))),
    decode: DownloadTask.fromJson,
    completed: (task) => LocalManager().add(task.toLocalComic()),
  );

  /// Tests replace the app's queue before anything asks for it.
  @visibleForTesting
  static set instance(DownloadQueue value) => _instance = value;

  static const _fileName = 'downloading_tasks.json';

  /// A queue that reads and writes its tasks as JSON with [read] and
  /// [write], forgets them with [discard] if they cannot be read, and hands
  /// every completed task to [completed]. [parallel] tells the tasks that do
  /// not wait for the others; by default, video tasks.
  DownloadQueue.custom({
    required String? Function() read,
    required Future<void> Function(String json) write,
    required void Function() discard,
    required DownloadTask? Function(Map<String, dynamic> json) decode,
    required void Function(DownloadTask task) completed,
    bool Function(DownloadTask task)? parallel,
    Duration Function(int attempt)? autoRetryDelay,
    int maxAutoRetries = 3,
  }) : _read = read, _write = write, _discard = discard, _decode = decode,
       _onCompleted = completed,
       _parallel = parallel ?? ((t) => t is VideoDownloadTask),
       _autoRetryDelay = autoRetryDelay ?? ((attempt) => Duration(seconds: 3 << attempt)),
       _maxAutoRetries = maxAutoRetries;

  final String? Function() _read;
  final Future<void> Function(String json) _write;
  final void Function() _discard;
  final DownloadTask? Function(Map<String, dynamic> json) _decode;
  final void Function(DownloadTask task) _onCompleted;
  final bool Function(DownloadTask task) _parallel;
  final Duration Function(int attempt) _autoRetryDelay;
  final int _maxAutoRetries;

  final _tasks = <DownloadTask>[];
  final _queued = <DownloadTask>{};
  final _autoRetryAttempts = <DownloadTask, int>{};
  final _retryTimers = <DownloadTask, Timer>{};
  final _taskObservers = <DownloadTask, VoidCallback>{};
  bool _serialPaused = false;

  /// Saved tasks that could not be restored, as they were saved: the source
  /// of one is missing or failed to load, say. They are saved again as they
  /// are, and restored once they can be, rather than dropped by the next
  /// save with what they had downloaded left behind.
  final _unrestored = <Object?>[];

  /// The titles of the saved tasks that could not be restored, for the user
  /// to be told about them; null for one without a title.
  List<String?> get unrestored => [
    for (var saved in _unrestored)
      if (saved is Map)
        switch (saved['comic']) {
          {'title': String title} => title,
          _ => saved['comicTitle'] is String ? saved['comicTitle'] : null,
        }
      else
        null,
  ];

  /// Tries again to restore the tasks that could not be: the source of one
  /// may have been added since. They come back paused. Returns how many did.
  int retryUnrestored() {
    var restored = 0;
    for (var saved in _unrestored.toList()) {
      DownloadTask? task;
      try {
        task = saved is Map<String, dynamic> ? _decode(saved) : null;
      } catch (_) {
        // Still not readable.
      }
      if (task != null) {
        _unrestored.remove(saved);
        _tasks.add(task);
        restored++;
      }
    }
    if (restored > 0) {
      _changed();
    }
    return restored;
  }

  /// Gives up the tasks that could not be restored. What they had
  /// downloaded stays where it is: finished episodes are in the same
  /// directory.
  void forgetUnrestored() {
    if (_unrestored.isEmpty) {
      return;
    }
    _unrestored.clear();
    _changed();
  }

  /// Serial tasks waiting their turn are paused internally, but still queued.
  bool get hasActiveDownloads => _retryTimers.isNotEmpty || _tasks.any((task) =>
      !task.isError && (!task.isPaused || _queued.contains(task)));

  bool isQueued(DownloadTask task) => _queued.contains(task);
  bool hasPendingRetry(DownloadTask task) => _retryTimers.containsKey(task);
  int autoRetryAttempt(DownloadTask task) => _autoRetryAttempts[task] ?? 0;
  bool get serialActive => serialTasks.any((t) => !t.isPaused || isQueued(t));

  void _cancelRetryTimer(DownloadTask task, {bool resetAttempts = false}) {
    _retryTimers.remove(task)?.cancel();
    if (resetAttempts) _autoRetryAttempts.remove(task);
  }

  void _syncTaskObservers() {
    final active = _tasks.toSet();
    for (final gone in _taskObservers.keys.where((t) => !active.contains(t)).toList()) {
      gone.removeListener(_taskObservers.remove(gone)!);
      _cancelRetryTimer(gone, resetAttempts: true);
    }
    for (final task in _tasks) {
      if (_taskObservers.containsKey(task)) continue;
      void listener() => _onTaskStateChanged(task);
      _taskObservers[task] = listener;
      task.addListener(listener);
    }
  }

  void _onTaskStateChanged(DownloadTask task) {
    if (!_tasks.contains(task)) return;
    if (!task.isError) {
      _cancelRetryTimer(task);
      return;
    }
    if (appdata.settings['downloadAutoRetry'] == false ||
        _maxAutoRetries <= 0 ||
        _retryTimers.containsKey(task) ||
        (!_parallel(task) && _serialPaused)) {
      return;
    }
    final attempt = _autoRetryAttempts[task] ?? 0;
    if (attempt >= _maxAutoRetries) return;
    _retryTimers[task] = Timer(_autoRetryDelay(attempt), () {
      _retryTimers.remove(task);
      if (appdata.settings['downloadAutoRetry'] == false) {
        notifyListeners();
        return;
      }
      if (!_tasks.contains(task) || !task.isError) return;
      if (!_parallel(task) && _serialPaused) return;
      _autoRetryAttempts[task] = attempt + 1;
      if (task is VideoDownloadTask) {
        task.retryFailedEpisodes();
      } else if (_parallel(task)) {
        task.resume();
      } else {
        _queued.add(task);
        _startWaiting();
      }
      notifyListeners();
    });
    notifyListeners();
  }

  void pauseTask(DownloadTask task) {
    if (!_tasks.contains(task) || _parallel(task)) return;
    _cancelRetryTimer(task, resetAttempts: true);
    _queued.remove(task);
    if (!task.isPaused) task.pause();
    _startWaiting();
  }

  void resumeTask(DownloadTask task) {
    if (!_tasks.contains(task) || _parallel(task) || !task.isPaused) return;
    _cancelRetryTimer(task, resetAttempts: true);
    _serialPaused = false;
    _queued.add(task);
    _startWaiting();
  }

  void retryFailedComics() {
    _serialPaused = false;
    for (final task in serialTasks.where((t) => t.isError)) {
      _cancelRetryTimer(task, resetAttempts: true);
      _queued.add(task);
    }
    _startWaiting();
  }

  // A failed or explicitly paused comic must not block unrelated downloads.
  // Keep the active task first for the notification and the serial observers.
  void _startWaiting() {
    final head = firstInLine;
    if (head == null || !head.isPaused) {
      notifyListeners();
      return;
    }
    final next = serialTasks.where(_queued.contains).firstOrNull;
    if (next == null) {
      notifyListeners();
      return;
    }
    _queued.remove(next);
    if (!identical(next, head)) {
      _tasks.remove(next);
      _tasks.insert(_tasks.indexOf(head), next);
      _changed();
    }
    next.resume();
    notifyListeners();
  }

  void _onHeadChanged() {
    final head = firstInLine;
    if (head == null || !head.isError || _queued.isEmpty) return;
    scheduleMicrotask(() {
      if (identical(firstInLine, head) && head.isError && _queued.isNotEmpty) {
        _startWaiting();
      }
    });
  }

  DownloadTask? _observedHead;

  void _observeHead() {
    final head = firstInLine;
    if (identical(head, _observedHead)) return;
    _observedHead?.removeListener(_onHeadChanged);
    _observedHead = head;
    head?.addListener(_onHeadChanged);
  }

  void pauseSerial() {
    _serialPaused = true;
    for (final task in serialTasks) {
      _cancelRetryTimer(task, resetAttempts: true);
    }
    _queued.clear();
    firstInLine?.pause();
    notifyListeners();
  }

  void resumeSerial() {
    _serialPaused = false;
    for (final task in serialTasks) {
      _cancelRetryTimer(task, resetAttempts: true);
    }
    _queued.addAll(serialTasks.skip(1));
    firstInLine?.resume();
    notifyListeners();
  }

  void pauseAll() {
    _serialPaused = true;
    _queued.clear();
    for (final task in tasks) {
      _cancelRetryTimer(task, resetAttempts: true);
      task.pause();
    }
    notifyListeners();
  }

  void resumeAll() {
    _serialPaused = false;
    for (final task in tasks) {
      _cancelRetryTimer(task, resetAttempts: true);
      if (_parallel(task) || identical(task, firstInLine)) {
        _queued.remove(task);
        task.resume();
      } else {
        _queued.add(task);
      }
    }
    notifyListeners();
  }

  /// The tasks, in order.
  List<DownloadTask> get tasks => UnmodifiableListView(_tasks);

  /// The comic task downloading now, or next.
  DownloadTask? get firstInLine => serialTasks.firstOrNull;

  Iterable<DownloadTask> get serialTasks => _tasks.where((t) => !_parallel(t));

  DownloadTask? get notificationTask =>
      _tasks.where((task) => !task.isPaused).firstOrNull ?? _tasks.firstOrNull;

  /// Observe membership and task progress. Serial views only need progress
  /// from the head of the line. Call the returned function to detach both.
  VoidCallback watchTasks(VoidCallback changed, {bool serialOnly = false}) {
    var observed = <DownloadTask>{};
    void refresh() {
      final current = serialOnly ? serialTasks.take(1).toSet() : _tasks.toSet();
      for (final task in observed.difference(current)) {
        task.removeListener(changed);
      }
      for (final task in current.difference(observed)) {
        task.addListener(changed);
      }
      observed = current;
    }

    void membershipChanged() {
      refresh();
      changed();
    }

    refresh();
    addListener(membershipChanged);
    return () {
      removeListener(membershipChanged);
      for (final task in observed) {
        task.removeListener(changed);
      }
      observed.clear();
    };
  }

  bool isDownloading(String id, ComicType type) =>
      _tasks.any((t) => t.id == id && t.comicType == type);

  final _completed = StreamController<DownloadTask>.broadcast(sync: true);

  /// Tasks that have completed, before they leave [tasks].
  Stream<DownloadTask> get completed => _completed.stream;

  /// A new task must not implicitly resume a paused serial queue.
  void add(DownloadTask task) {
    final head = firstInLine;
    _tasks.add(task);
    if (!_parallel(task) && head != null && !_serialPaused) {
      _queued.add(task);
    }
    _changed();
    if (_parallel(task) || head == null) {
      if (!_parallel(task)) _serialPaused = false;
      task.resume();
    } else if (head.isPaused && !_serialPaused) {
      _startWaiting();
    }
  }

  /// [task] has downloaded everything: it leaves the queue for the library,
  /// and the next comic task starts.
  void complete(DownloadTask task) {
    _onCompleted(task);
    _completed.add(task);
    _leave(task);
  }

  /// [task] was cancelled. If it was the comic task in line, the next one
  /// starts.
  void remove(DownloadTask task) => _leave(task);

  void _leave(DownloadTask task) {
    _cancelRetryTimer(task, resetAttempts: true);
    var wasFirst = identical(firstInLine, task);
    _tasks.remove(task);
    _queued.remove(task);
    _changed();
    if (wasFirst) _startWaiting();
  }

  /// Puts [task] first. A comic task takes the place of the one in line,
  /// running if it was.
  void moveToFirst(DownloadTask task) {
    if (_tasks.isEmpty || identical(_tasks.first, task)) {
      return;
    }
    var first = firstInLine;
    var serial = !_parallel(task);
    var shouldResume = serial && first?.isPaused == false;
    if (serial && !identical(first, task)) {
      first?.pause();
      _queued.remove(task);
      if (shouldResume && first != null) {
        _queued.add(first);
      }
    }
    _tasks.remove(task);
    _tasks.insert(0, task);
    _changed();
    if (shouldResume) {
      task.resume();
    }
  }

  void _changed() {
    _syncTaskObservers();
    _observeHead();
    notifyListeners();
    save();
  }

  Future<void> _saving = Future.value();

  /// Writes the tasks. Tasks also call this as they progress; writes are
  /// serialized so that one file never mixes two.
  Future<void> save() {
    return _saving = _saving.catchError((Object e) {
      Log.error('DownloadQueue', 'Failed to save downloads: $e');
    }).then((_) => _write(jsonEncode([
      for (var t in _tasks) t.toJson(),
      ..._unrestored,
    ])));
  }

  /// The local library moved from [from] to [to] with what the tasks have
  /// downloaded: they go on there rather than in the directory left
  /// behind. Pause them first; they stay paused.
  Future<void> relocate(String from, String to) {
    for (var task in _tasks) {
      task.relocate(from, to);
    }
    // Those that could not be restored moved with the library all the same:
    // restored later, they would go on in the directory left behind.
    for (var saved in _unrestored) {
      if (saved is! Map) continue;
      for (var field in const ['path', 'cover']) {
        var value = saved[field];
        if (value is String) {
          saved[field] = DownloadTask.relocatedPath(value, from, to);
        }
      }
    }
    notifyListeners();
    return save();
  }

  /// Reads the tasks saved before, without starting them.
  void restore() {
    var json = _read();
    if (json == null) {
      return;
    }
    List saved;
    try {
      saved = jsonDecode(json) as List;
    } catch (e) {
      _discard();
      Log.error('DownloadQueue', 'Failed to restore downloading tasks: $e');
      return;
    }
    for (var e in saved) {
      DownloadTask? task;
      try {
        task = _decode(e);
      } catch (error) {
        // One task that cannot be read does not cost the others.
        Log.error('DownloadQueue', 'Failed to restore a task: $error');
      }
      if (task != null) {
        _tasks.add(task);
      } else {
        _unrestored.add(e);
      }
    }
    _serialPaused = serialTasks.isNotEmpty;
    _syncTaskObservers();
    _observeHead();
    if (_unrestored.isNotEmpty) {
      Log.warning('DownloadQueue',
          '${_unrestored.length} tasks are kept until they can be restored');
    }
  }
}
