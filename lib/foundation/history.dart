import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera/foundation/bangumi/bangumi.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/duration_records.dart';
import 'package:venera/foundation/watch_later.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/image_provider/image_favorites_provider.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/sync/local/sync_hooks.dart';
import 'package:venera/utils/database.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/translations.dart';

import 'app.dart';
import 'consts.dart';

part "image_favorites.dart";

typedef HistoryType = ComicType;

abstract mixin class HistoryMixin {
  String get title;

  String? get subTitle;

  String get cover;

  String get id;

  int? get maxPage => null;

  HistoryType get historyType;
}

class History implements Comic {
  HistoryType type;

  DateTime time;

  @override
  String title;

  @override
  String subtitle;

  @override
  String cover;

  /// index of chapters. 1-based.
  int ep;

  /// index of pages. 1-based.
  int page;

  /// index of chapter groups. 1-based.
  /// If [group] is not null, [ep] is the index of chapter in the group.
  int? group;

  @override
  String id;

  /// readEpisode is a set of episode numbers that have been read.
  /// For normal chapters, it is a set of chapter numbers.
  /// For grouped chapters, it is a set of strings in the format of "group_number-chapter_number".
  /// 1-based.
  Set<String> readEpisode;

  @override
  int? maxPage;

  History.fromModel(
      {required HistoryMixin model,
      required this.ep,
      required this.page,
      this.group,
      Set<String>? readChapters,
      DateTime? time})
      : type = model.historyType,
        title = model.title,
        subtitle = model.subTitle ?? '',
        cover = model.cover,
        id = model.id,
        readEpisode = readChapters ?? <String>{},
        time = time ?? DateTime.now();

  History.fromMap(Map<String, dynamic> map)
      : type = HistoryType(map["type"]),
        time = DateTime.fromMillisecondsSinceEpoch(map["time"]),
        title = map["title"],
        subtitle = map["subtitle"],
        cover = map["cover"],
        ep = map["ep"],
        page = map["page"],
        id = map["id"],
        readEpisode = Set<String>.from(
            (map["readEpisode"] as List<dynamic>?)?.toSet() ??
                const <String>{}),
        group = map["chapter_group"] ?? map["group"],
        maxPage = map["max_page"];

  @override
  String toString() {
    return 'History{type: $type, time: $time, title: $title, subtitle: $subtitle, cover: $cover, ep: $ep, page: $page, id: $id}';
  }

  History.fromRow(Row row)
      : type = HistoryType(row["type"]),
        time = DateTime.fromMillisecondsSinceEpoch(row["time"]),
        title = row["title"],
        subtitle = row["subtitle"],
        cover = row["cover"],
        ep = row["ep"],
        page = row["page"],
        id = row["id"],
        readEpisode = Set<String>.from((row["readEpisode"] as String)
            .split(',')
            .where((element) => element != "")),
        maxPage = row["max_page"],
        group = row["chapter_group"];

  @override
  bool operator ==(Object other) {
    return other is History && type == other.type && id == other.id;
  }

  @override
  int get hashCode => Object.hash(id, type);

  /// Video sources keep the playback position in [page] and the duration in
  /// [maxPage], both in seconds. So do imported local videos.
  bool get isVideo {
    if (type.isBangumi) return true;
    if (type == ComicType.local) return _isLocalVideo ??= _findLocalVideo();
    return type.comicSource?.isVideoSource ?? false;
  }

  bool? _isLocalVideo;

  bool _findLocalVideo() {
    try {
      var comic = LocalManager().find(id, ComicType.local);
      return comic != null && comic.isVideo;
    } catch (e) {
      return false;
    }
  }

  /// `m:ss`, or `h:mm:ss` from one hour.
  static String formatSeconds(int seconds) {
    var h = seconds ~/ 3600;
    var m = (seconds % 3600) ~/ 60;
    var s = (seconds % 60).toString().padLeft(2, '0');
    return h > 0 ? "$h:${m.toString().padLeft(2, '0')}:$s" : "$m:$s";
  }

  String get _videoDescription {
    var parts = <String>[
      if (group != null) "Group @group".tlParams({"group": group!}),
      if (ep >= 1) "Episode @ep".tlParams({"ep": ep}),
      if (page > 0) formatSeconds(page),
    ];
    return parts.join(" - ");
  }

  @override
  String get description {
    if (isVideo) return _videoDescription;
    var res = "";
    if (group != null){
      res += "${"Group @group".tlParams({
        "group": group!,
      })} - ";
    }
    if (ep >= 1) {
      res += "Chapter @ep".tlParams({
        "ep": ep,
      });
    }
    if (page >= 1) {
      if (ep >= 1) {
        res += " - ";
      }
      res += "Page @page".tlParams({
        "page": page,
      });
    }
    return res;
  }

  @override
  String? get favoriteId => null;

  @override
  String? get language => null;

  @override
  String get sourceKey => type.sourceKey;

  @override
  double? get stars => null;

  @override
  List<String>? get tags => null;

  @override
  Map<String, dynamic> toJson() {
    throw UnimplementedError();
  }
}

class HistoryManager with ChangeNotifier {
  static HistoryManager? cache;

  HistoryManager.create();

  factory HistoryManager() =>
      cache == null ? (cache = HistoryManager.create()) : cache!;

  late Database _db;

  int get length => _db.select("select count(*) from history;").first[0] as int;

  /// Cache of history ids. Improve the performance of find operation.
  Map<String, bool>? _cachedHistoryIds;

  /// Cache records recently modified by the app. Improve the performance of listeners.
  final cachedHistories = <String, History>{};

  bool isInitialized = false;

  Future<void> init() async {
    if (isInitialized) {
      return;
    }
    _db = sqlite3.open(_dbPath);
    waitForLocks(_db);

    _db.execute("""
        create table if not exists history  (
          id text primary key,
          title text,
          subtitle text,
          cover text,
          time int,
          type int,
          ep int,
          page int,
          readEpisode text,
          max_page int,
          chapter_group int
        );
      """);

    var columns = _db.select("PRAGMA table_info(history);");
    if (!columns.any((element) => element["name"] == "chapter_group")) {
      _db.execute("alter table history add column chapter_group int;");
    }
    DurationRecords().open(_db, _dbPath);
    WatchLater().attach(_db);

    notifyListeners();
    ImageFavoriteManager().init();
    isInitialized = true;
    repairInvalidTitles();
  }

  /// Optional test hook overriding Bangumi title lookup without initializing
  /// global app settings.
  @visibleForTesting
  static String? Function(History item)? titleResolverForTest;

  Iterable<String?> _localTitleIds(History item) {
    final subjectId = bangumiSubjectIdFromHistory(item.id);
    return [
      item.id,
      if (subjectId != null) '$subjectId',
    ];
  }

  String? _existingDbTitle(String id, int typeValue) {
    if (!isInitialized) return null;
    try {
      final rows = _db.select(
        'SELECT title FROM history WHERE id = ? AND type = ? LIMIT 1',
        [id, typeValue],
      );
      if (rows.isEmpty) return null;
      return rows.first['title'] as String?;
    } catch (_) {
      return null;
    }
  }

  String? _lookupBangumiTitle(History item) {
    final hook = titleResolverForTest;
    if (hook != null) return hook(item);
    try {
      final manager = BangumiManager();
      final bgmId = bangumiSubjectIdFromHistory(item.id);
      if (bgmId != null) {
        return manager.metaCache.peekSubject(bgmId)?.value.displayName;
      }
      final binding = manager.bindingOf(item.sourceKey, item.id);
      if (binding != null) {
        final subjectId = binding.subjectId;
        return resolveDisplayTitle(
          candidates: [
            manager.metaCache.peekSubject(subjectId)?.value.displayName,
            manager.manualSourceChoice(subjectId, item.sourceKey)?.title,
            binding.displayName,
            _existingDbTitle(bangumiHistoryId(subjectId), ComicType.bangumi.value),
          ],
          ids: [item.id, '$subjectId', bangumiHistoryId(subjectId)],
        );
      }
    } catch (_) {
      // Uninitialized settings/cache in tests.
    }
    return null;
  }

  /// Resolves the best valid title for [item] without ever letting an invalid
  /// title (empty or bare ID) overwrite a valid existing title.
  String _resolveTitleForPersistence(History item, {String? incomingTitle}) {
    final candidate = incomingTitle ?? item.title;
    final ids = _localTitleIds(item);
    if (!isInvalidWorkTitle(candidate, ids: ids)) {
      return candidate;
    }
    final existing = _existingDbTitle(item.id, item.type.value);
    final resolved = resolveDisplayTitle(
      candidates: [
        existing,
        _lookupBangumiTitle(item),
        candidate,
      ],
      ids: ids,
    );
    return resolved.isNotEmpty ? resolved : candidate;
  }

  /// Repairs an invalid persisted title on [item] in place, touching ONLY the
  /// `title` column so id, time, ep, group, page, max_page, and sort order are
  /// preserved verbatim.
  bool repairTitleForItem(History item) {
    if (!isInitialized) return false;
    final ids = _localTitleIds(item);
    if (!isInvalidWorkTitle(item.title, ids: ids)) return false;
    final candidate = _lookupBangumiTitle(item);
    if (isInvalidWorkTitle(candidate, ids: ids)) return false;
    final fixed = candidate!.trim();
    if (fixed == item.title) return false;
    _db.execute(
      'UPDATE history SET title = ? WHERE id = ? AND type = ?',
      [fixed, item.id, item.type.value],
    );
    if (_db.updatedRows == 0) return false;
    item.title = fixed;
    final cached = cachedHistories[item.id];
    if (cached != null && cached.type == item.type) {
      cached.title = fixed;
    }
    return true;
  }

  /// Scans persisted history rows for invalid titles (empty or bare numeric
  /// IDs) and repairs them when a reliable local Bangumi title is available.
  int repairInvalidTitles() {
    if (!isInitialized) return 0;
    var repaired = 0;
    try {
      final rows = _db.select('SELECT * FROM history');
      for (final row in rows) {
        final item = History.fromRow(row);
        if (repairTitleForItem(item)) repaired++;
      }
      if (repaired > 0) {
        notifyListeners();
      }
    } catch (e) {
      Log.warning('History', 'Failed to repair history titles: $e');
    }
    return repaired;
  }

  static const _insertHistorySql = """
        insert or replace into history (id, title, subtitle, cover, time, type, ep, page, readEpisode, max_page, chapter_group)
        values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
      """;

  static const _upsertHistoryIfNewerSql = """
        insert into history (id, title, subtitle, cover, time, type, ep, page, readEpisode, max_page, chapter_group)
        values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        on conflict(id) do update set
          title = excluded.title,
          subtitle = excluded.subtitle,
          cover = excluded.cover,
          time = excluded.time,
          type = excluded.type,
          ep = excluded.ep,
          page = excluded.page,
          readEpisode = excluded.readEpisode,
          max_page = excluded.max_page,
          chapter_group = excluded.chapter_group
        where excluded.time > history.time;
      """;

  /// Opened again by the isolate writing it, see [openForIsolate].
  String get _dbPath => "${App.dataPath}/history.db";

  static History _copyHistory(History item) {
    final copy = History.fromMap({
      'type': item.type.value,
      'time': item.time.millisecondsSinceEpoch,
      'title': item.title,
      'subtitle': item.subtitle,
      'cover': item.cover,
      'ep': item.ep,
      'page': item.page,
      'id': item.id,
      'readEpisode': item.readEpisode.toList(),
      'max_page': item.maxPage,
      'chapter_group': item.group,
    });
    return copy;
  }

  static Future<void> _addHistoryAsync(String dbPath, History newItem) {
    return Isolate.run(() {
      var db = openForIsolate(dbPath, readOnly: false);
      try {
        db.execute(_upsertHistoryIfNewerSql, [
          newItem.id,
          newItem.title,
          newItem.subtitle,
          newItem.cover,
          newItem.time.millisecondsSinceEpoch,
          newItem.type.value,
          newItem.ep,
          newItem.page,
          newItem.readEpisode.join(','),
          newItem.maxPage,
          newItem.group
        ]);
      } finally {
        db.dispose();
      }
    });
  }

  @visibleForTesting
  static Future<void> Function(String dbPath, History newItem)?
      asyncWriterForTest;

  Future<void> _asyncQueue = Future.value();
  final _writeSeq = <String, int>{};
  final _lastWriteTimeMs = <String, int>{};

  int _nextWriteTimeMs(History item) {
    final nowMs = item.time.millisecondsSinceEpoch;
    final prevMs = _lastWriteTimeMs[item.id];
    final nextMs = prevMs != null && nowMs <= prevMs ? prevMs + 1 : nowMs;
    _lastWriteTimeMs[item.id] = nextMs;
    item.time = DateTime.fromMillisecondsSinceEpoch(nextMs);
    return nextMs;
  }

  void _recordDeleted(Iterable<String> ids) {
    for (final id in ids) {
      _writeSeq[id] = (_writeSeq[id] ?? 0) + 1;
      _lastWriteTimeMs.remove(id);
    }
  }

  /// Create an isolate to add history to prevent blocking the UI thread.
  /// Writes are queued FIFO with monotonic timestamps so a slow async write
  /// can never overwrite a newer sync or async write.
  Future<void> addHistoryAsync(History newItem) {
    final resolvedTitle = _resolveTitleForPersistence(newItem);
    if (resolvedTitle != newItem.title) {
      newItem.title = resolvedTitle;
    }
    final snapshot = _copyHistory(newItem);
    _nextWriteTimeMs(snapshot);
    newItem.time = snapshot.time;
    final seq = (_writeSeq[snapshot.id] ?? 0) + 1;
    _writeSeq[snapshot.id] = seq;

    final task = _asyncQueue.catchError((Object _) {}).then((_) async {
      // Skip obsolete queued snapshots before spawning another isolate.
      if ((_writeSeq[snapshot.id] ?? 0) != seq) return;
      final writer = asyncWriterForTest ?? _addHistoryAsync;
      await writer(_dbPath, snapshot);
      if ((_writeSeq[snapshot.id] ?? 0) != seq) return;
      if (_cachedHistoryIds == null) {
        updateCache();
      } else {
        _cachedHistoryIds![snapshot.id] = true;
      }
      cachedHistories[snapshot.id] = snapshot;
      if (cachedHistories.length > 10) {
        cachedHistories.remove(cachedHistories.keys.first);
      }
      notifyListeners();
    });
    _asyncQueue = task.catchError((Object _) {});
    return task;
  }

  /// add history. if exists, update time.
  ///
  /// This function would be called when user start reading.
  ///
  /// With [notifyLater], listeners are notified after the current task:
  /// for callers during which widgets cannot rebuild, e.g. a State's
  /// dispose. The history is saved at once either way.
  void addHistory(History newItem, {bool notifyLater = false}) {
    final resolvedTitle = _resolveTitleForPersistence(newItem);
    if (resolvedTitle != newItem.title) {
      newItem.title = resolvedTitle;
    }
    final timeMs = _nextWriteTimeMs(newItem);
    _writeSeq[newItem.id] = (_writeSeq[newItem.id] ?? 0) + 1;
    _db.execute(_insertHistorySql, [
      newItem.id,
      newItem.title,
      newItem.subtitle,
      newItem.cover,
      timeMs,
      newItem.type.value,
      newItem.ep,
      newItem.page,
      newItem.readEpisode.join(','),
      newItem.maxPage,
      newItem.group
    ]);
    if (_cachedHistoryIds == null) {
      updateCache();
    } else {
      _cachedHistoryIds![newItem.id] = true;
    }
    cachedHistories[newItem.id] = newItem;
    if (cachedHistories.length > 10) {
      cachedHistories.remove(cachedHistories.keys.first);
    }
    if (notifyLater) {
      scheduleMicrotask(notifyListeners);
    } else {
      notifyListeners();
    }
  }

  void clearHistory() {
    var rows = [
      for (var r in _db.select('select id, type from history;'))
        (r['id'] as String, r['type'] as int),
    ];
    _db.execute("delete from history;");
    _recordDeleted(rows.map((r) => r.$1));
    // Only after the rows are gone: a failed clear issues no tombstone.
    SyncHooks.historyDeleted(rows);
    updateCache();
    notifyListeners();
  }

void clearUnfavoritedHistory() {
  var deleted = <(String, int)>[];
  _db.execute('BEGIN TRANSACTION;');
  try {
    final idAndTypes = _db.select("""
      select id, type from history;
    """);
    for (var element in idAndTypes) {
      final id = element["id"] as String;
      final type = ComicType(element["type"] as int);
      if (!LocalFavoritesManager().isExist(id, type)) {
        _db.execute("""
          delete from history
          where id == ? and type == ?;
        """, [id, type.value]);
        deleted.add((id, type.value));
      }
    }
    _db.execute('COMMIT;');
  } catch (e) {
    _db.execute('ROLLBACK;');
    rethrow;
  }
  SyncHooks.historyDeleted(deleted);
  _recordDeleted(deleted.map((r) => r.$1));
  updateCache();
  notifyListeners();
}

  void remove(String id, ComicType type) async {
    _db.execute("""
      delete from history
      where id == ? and type == ?;
    """, [id, type.value]);
    if (_db.updatedRows > 0) SyncHooks.historyDeleted([(id, type.value)]);
    _recordDeleted([id]);
    updateCache();
    notifyListeners();
  }

  void updateCache() {
    _cachedHistoryIds = {};
    var res = _db.select("""
        select id from history;
      """);
    for (var element in res) {
      _cachedHistoryIds![element["id"] as String] = true;
    }
    for (var key in cachedHistories.keys.toList()) {
      if (!_cachedHistoryIds!.containsKey(key)) {
        cachedHistories.remove(key);
      }
    }
  }

  History? find(String id, ComicType type) {
    if (_cachedHistoryIds == null) {
      updateCache();
    }
    if (!_cachedHistoryIds!.containsKey(id)) {
      return null;
    }
    if (cachedHistories.containsKey(id)) {
      final hit = cachedHistories[id]!;
      repairTitleForItem(hit);
      return hit;
    }

    var res = _db.select("""
      select * from history
      where id == ? and type == ?;
    """, [id, type.value]);
    if (res.isEmpty) {
      return null;
    }
    final item = History.fromRow(res.first);
    repairTitleForItem(item);
    return item;
  }

  List<History> getAll() {
    var res = _db.select("""
      select * from history
      order by time DESC;
    """);
    final items = res.map((element) => History.fromRow(element)).toList();
    for (final item in items) {
      repairTitleForItem(item);
    }
    return items;
  }

  /// 获取最近阅读的漫画
  List<History> getRecent() {
    var res = _db.select("""
      select * from history
      order by time DESC
      limit 20;
    """);
    final items = res.map((element) => History.fromRow(element)).toList();
    for (final item in items) {
      repairTitleForItem(item);
    }
    return items;
  }

  /// 获取历史记录的数量
  int count() {
    var res = _db.select("""
      select count(*) from history;
    """);
    return res.first[0] as int;
  }

  void close() {
    isInitialized = false;
    cachedHistories.clear();
    _db.dispose();
  }

  /// The connection of `history.db`, for the sync's scan.
  Database get database => _db;

  /// The file changed under the manager (a sync wrote it): drop what is
  /// cached and tell the listeners.
  void reload() {
    cachedHistories.clear();
    updateCache();
    notifyListeners();
  }

  void batchDeleteHistories(List<ComicID> histories) {
    if (histories.isEmpty) return;
    var deleted = <(String, int)>[];
    _db.execute('BEGIN TRANSACTION;');
    try {
      for (var history in histories) {
        _db.execute("""
          delete from history
          where id == ? and type == ?;
        """, [history.id, history.type.value]);
        if (_db.updatedRows > 0) deleted.add((history.id, history.type.value));
      }
      _db.execute('COMMIT;');
    } catch (e) {
      _db.execute('ROLLBACK;');
      rethrow;
    }
    SyncHooks.historyDeleted(deleted);
    _recordDeleted(deleted.map((r) => r.$1));
    updateCache();
    notifyListeners();
  }

  /// A thumbnail may finish after another read, a manual refresh or deletion.
  /// Never replace the row with the snapshot held by the image provider.
  void replaceExpiredCover(History history, String expired, String replacement) {
    if (!isInitialized || replacement.isEmpty || expired == replacement) return;
    _db.execute(
      'UPDATE history SET cover = ? WHERE id = ? AND type = ? AND cover = ?',
      [replacement, history.id, history.type.value, expired],
    );
    if (_db.updatedRows == 0) return;
    final cached = cachedHistories[history.id];
    if (cached != null && cached.type == history.type && cached.cover == expired) {
      cached.cover = replacement;
    }
    if (history.cover == expired) history.cover = replacement;
    notifyListeners();
  }

  void refreshBlockedItems() => notifyListeners();

  /// Refresh history info from comic source.
  /// Fetches the latest cover, title and subtitle from the source.
  /// Keeps the reading progress (ep, page, etc.).
  Future<bool> refreshHistoryInfo(History history) async {
    if (history.sourceKey == 'local') {
      // Local comics don't need refresh
      return false;
    }

    return await _refreshSingleHistory(history);
  }

  Future<bool> _refreshSingleHistory(History history, {bool Function()? cancelled}) async {
    if (cancelled?.call() == true) return false;
    if (history.type.isBangumi) {
      return refreshBangumiHistory(history, BangumiManager().api.subject, cancelled: cancelled);
    }
    final load = ComicSource.find(history.sourceKey)?.loadComicInfo;
    if (load == null) return false;
    for (var attempt = 0; attempt < 3; attempt++) {
      if (cancelled?.call() == true) return false;
      try {
        final result = await load(history.id);
        if (cancelled?.call() == true) return false;
        if (result.success) {
          final info = result.data;
          return _saveMetadata(history, info.title, info.subTitle ?? '', info.cover);
        }
      } catch (e, s) {
        Log.error('History', 'Exception while refreshing history info: $e\n$s');
      }
      if (cancelled?.call() == true) return false;
      if (attempt < 2) await Future.delayed(const Duration(seconds: 2));
    }
    return false;
  }

  Future<bool> refreshBangumiHistory(
    History history,
    Future<BangumiSubject> Function(int) load, {
    bool Function()? cancelled,
  }) async {
    final id = bangumiSubjectIdFromHistory(history.id);
    if (!history.type.isBangumi || id == null) return false;
    try {
      final subject = await load(id);
      if (cancelled?.call() == true) return false;
      if (subject.id != id || subject.displayName.trim().isEmpty) return false;
      return _saveMetadata(history, subject.displayName, history.subtitle, subject.image);
    } catch (e, s) {
      Log.error('History', 'Bangumi refresh failed: $e\n$s');
      return false;
    }
  }

  // Playback may have advanced or the user may have deleted the item while
  // the request was pending. Only change metadata on a still-existing row.
  bool _saveMetadata(History history, String title, String subtitle, String cover) {
    if (!isInitialized) return false;
    final resolvedTitle = _resolveTitleForPersistence(
      history,
      incomingTitle: title,
    );
    _db.execute(
      "UPDATE history SET title = ?, subtitle = ?, cover = coalesce(nullif(?, ''), cover) "
      "WHERE id = ? AND type = ?",
      [resolvedTitle, subtitle, cover, history.id, history.type.value],
    );
    if (_db.updatedRows == 0) return false;
    cachedHistories.remove(history.id);
    notifyListeners();
    return true;
  }

  /// Stop scheduling and discard outstanding responses when the dialog closes.
  Stream<RefreshProgress> refreshAllHistoriesStream({bool Function()? cancelled}) {
    late final StreamController<RefreshProgress> controller;
    bool stopped() => !controller.hasListener || cancelled?.call() == true;

    Future<void> run() async {
      try {
        final histories = getAll();
        final total = histories.length;
        histories.removeWhere((h) => h.sourceKey == 'local');
        final skipped = total - histories.length;
        int current = skipped, success = 0, failed = 0;
        void report() => controller.add(
          RefreshProgress(total, current, success, failed, skipped),
        );
        report();
        for (var start = 0; start < histories.length && !stopped(); start += 5) {
          final batch = histories.skip(start).take(5);
          await Future.wait(batch.map((history) async {
            final ok = await _refreshSingleHistory(history, cancelled: stopped);
            if (stopped()) return;
            current++;
            if (ok) {
              success++;
            } else {
              failed++;
            }
            report();
          }));
          if (!stopped() && start + 5 < histories.length) {
            final delay = min((start + 5) % 100 + 1, 10);
            await Future<void>.delayed(Duration(seconds: delay));
          }
        }
      } finally {
        await controller.close();
      }
    }

    controller = StreamController<RefreshProgress>(onListen: run);
    return controller.stream;
  }
}

class RefreshProgress {
  final int total;
  final int current;
  final int success;
  final int failed;
  final int skipped;

  RefreshProgress(
    this.total,
    this.current,
    this.success,
    this.failed,
    this.skipped,
  );
}
