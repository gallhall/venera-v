import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/image_provider/local_favorite_image.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/watch_later.dart';
import 'package:venera/pages/follow_updates_page.dart';
import 'package:venera/utils/database.dart';
import 'package:venera/utils/tags_translation.dart';


import 'app.dart';
import 'comic_source/comic_source.dart';
import 'comic_type.dart';
import 'favorite_tables.dart';
import 'sync/local/favorites_adapter.dart';
import 'sync/local/favorites_hooks.dart';

String _getTimeString(DateTime time) {
  return time.toIso8601String().replaceFirst("T", " ").substring(0, 19);
}

class FavoriteItem implements Comic {
  String name;
  String author;
  ComicType type;
  @override
  List<String> tags;
  @override
  String id;
  String coverPath;
  late String time;

  FavoriteItem(
      {required this.id,
      required this.name,
      required this.coverPath,
      required this.author,
      required this.type,
      required this.tags,
      DateTime? favoriteTime}) {
    var t = favoriteTime ?? DateTime.now();
    time = _getTimeString(t);
  }

  FavoriteItem.fromRow(Row row)
      : name = row["name"],
        author = row["author"],
        type = ComicType(row["type"]),
        tags = (row["tags"] as String).split(","),
        id = row["id"],
        coverPath = row["cover_path"],
        time = row["time"] {
    tags.remove("");
  }

  @override
  bool operator ==(Object other) {
    return other is FavoriteItem && other.id == id && other.type == type;
  }

  @override
  int get hashCode => id.hashCode ^ type.hashCode;

  @override
  String toString() {
    var s = "FavoriteItem: $name $author $coverPath $hashCode $tags";
    if (s.length > 100) {
      return s.substring(0, 100);
    }
    return s;
  }

  @override
  String get cover => coverPath;

  @override
  String get description {
    var time = this.time.substring(0, 10);
    return appdata.settings['comicDisplayMode'] == 'detailed'
        ? "$time | ${type == ComicType.local ? 'local' : type.sourceName ?? "Unknown"}"
        : "${type.sourceName ?? "Unknown"} | $time";
  }

  @override
  String? get favoriteId => null;

  @override
  String? get language => null;

  @override
  int? get maxPage => null;

  @override
  String get sourceKey => type.sourceKey;

  @override
  double? get stars => null;

  @override
  String? get subtitle => author;

  @override
  String get title => name;

  @override
  Map<String, dynamic> toJson() {
    return {
      "name": name,
      "author": author,
      "type": type.value,
      "tags": tags,
      "id": id,
      "coverPath": coverPath,
    };
  }

  static FavoriteItem fromJson(Map<String, dynamic> json) {
    var type = json["type"] as int;
    if (type == 0 && json['coverPath'].toString().startsWith('http')) {
      type = 'picacg'.hashCode;
    } else if (type == 1) {
      type = 'ehentai'.hashCode;
    } else if (type == 2) {
      type = 'jm'.hashCode;
    } else if (type == 3) {
      type = 'hitomi'.hashCode;
    } else if (type == 4) {
      type = 'wnacg'.hashCode;
    } else if (type == 6) {
      type = 'nhentai'.hashCode;
    }
    return FavoriteItem(
      id: json["id"] ?? json['target'],
      name: json["name"],
      author: json["author"],
      coverPath: json["coverPath"],
      type: ComicType(type),
      tags: List<String>.from(json["tags"] ?? []),
    );
  }
}

class FavoriteItemWithFolderInfo extends FavoriteItem {
  String folder;

  FavoriteItemWithFolderInfo(FavoriteItem item, this.folder)
      : super(
          id: item.id,
          name: item.name,
          coverPath: item.coverPath,
          author: item.author,
          type: item.type,
          tags: item.tags,
        );
}

class FavoriteItemWithUpdateInfo extends FavoriteItem {
  String? updateTime;

  DateTime? lastCheckTime;

  bool hasNewUpdate;

  FavoriteItemWithUpdateInfo(
    FavoriteItem item,
    this.updateTime,
    this.hasNewUpdate,
    int? lastCheckTime,
  )   : lastCheckTime = lastCheckTime == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(lastCheckTime),
        super(
          id: item.id,
          name: item.name,
          coverPath: item.coverPath,
          author: item.author,
          type: item.type,
          tags: item.tags,
        );

  @override
  String get description {
    var updateTime = this.updateTime ?? "Unknown";
    var sourceName = type.sourceName ?? "Unknown";
    return "$updateTime | $sourceName";
  }

  @override
  operator ==(Object other) {
    return other is FavoriteItemWithUpdateInfo &&
        other.updateTime == updateTime &&
        other.hasNewUpdate == hasNewUpdate &&
        super == other;
  }

  @override
  int get hashCode =>
      super.hashCode ^ updateTime.hashCode ^ hasNewUpdate.hashCode;
}

class LocalFavoritesManager with ChangeNotifier {
  factory LocalFavoritesManager() =>
      cache ?? (cache = LocalFavoritesManager._create());

  LocalFavoritesManager._create();

  static LocalFavoritesManager? cache;

  final _backupRevision = ValueNotifier(0);

  Listenable get backupChanges => _backupRevision;

  void _notifyDataChanged() {
    notifyListeners();
    _backupRevision.value++;
  }

  late Database _db;

  Database get database => _db;
  bool isInitialized = false;

  void reload() {
    counts.clear();
    unawaited(initCounts());
    notifyListeners();
  }

  late Map<String, int> counts;

  var _hashedIds = <int, int>{};

  int get totalComics {
    return _hashedIds.length;
  }

  int folderComics(String folder) {
    return counts[folder] ?? 0;
  }

  /// Opened again by the isolates reading it, see [openForIsolate].
  String get _dbPath => "${App.dataPath}/local_favorite.db";

  Future<void> init() async {
    counts = {};
    _db = sqlite3.open(_dbPath);
    waitForLocks(_db);
    _db.execute("""
      create table if not exists folder_order (
        folder_name text primary key,
        order_value int
      );
    """);
    _db.execute("""
      create table if not exists folder_sync (
        folder_name text primary key,
        source_key text,
        source_folder text
      );
    """);
    _moveWatchLaterOut();
    var folderNames = _getFolderNamesWithDB();
    for (var folder in folderNames) {
      var columns = _db.select("""
        pragma table_info("$folder");
      """);
      if (!columns.any((element) => element["name"] == "translated_tags")) {
        _db.execute("""
          alter table "$folder"
          add column translated_tags TEXT;
        """);
        var comics = getFolderComics(folder);
        for (var comic in comics) {
          var translatedTags = translateTags(comic.tags);
          _db.execute("""
            update "$folder"
            set translated_tags = ?
            where id == ? and type == ?;
          """, [translatedTags, comic.id, comic.type.value]);
        }
      }
    }
    await appdata.ensureInit();
    // Make sure the follow updates folder is ready
    var followUpdateFolder = appdata.settings['followUpdatesFolder'];
    if (followUpdateFolder is String &&
        folderNames.contains(followUpdateFolder)) {
      prepareTableForFollowUpdates(followUpdateFolder, false);
    } else {
      appdata.settings['followUpdatesFolder'] = null;
    }
    await initCounts();
    isInitialized = true;
  }

  Future<void> initCounts() {
    for (var folder in folderNames) {
      counts[folder] = count(folder);
    }
    return refreshHashedIds();
  }

  Future<void> refreshHashedIds() async {
    final folders = folderNames;
    _hashedIds = folders.isEmpty ? {} : await _initHashedIds(folders, _dbPath);
    notifyListeners();
  }

  void _addHashedId(String id, int type) {
    final hash = id.hashCode ^ type;
    _hashedIds[hash] = (_hashedIds[hash] ?? 0) + 1;
  }

  void reduceHashedId(String id, int type) {
    var hash = id.hashCode ^ type;
    if (_hashedIds.containsKey(hash)) {
      if (_hashedIds[hash]! > 1) {
        _hashedIds[hash] = _hashedIds[hash]! - 1;
      } else {
        _hashedIds.remove(hash);
      }
    }
  }

  static Future<Map<int, int>> _initHashedIds(
      List<String> folders, String dbPath) {
    return Isolate.run(() {
      var db = openForIsolate(dbPath);
      try {
        db.execute('BEGIN');
        final existing = favoriteTableNames(db).toSet();
        var hashedIds = <int, int>{};
        for (var folder in folders.where(existing.contains)) {
          var rows = db.select("""
            select id, type from "$folder";
          """);
          for (var row in rows) {
            var id = row["id"] as String;
            var type = row["type"] as int;
            var hash = id.hashCode ^ type;
            hashedIds[hash] = (hashedIds[hash] ?? 0) + 1;
          }
        }
        return hashedIds;
      } finally {
        db.dispose();
      }
    });
  }

  List<String> find(String id, ComicType type) {
    var res = <String>[];
    for (var folder in folderNames) {
      var rows = _db.select("""
        select * from "$folder"
        where id == ? and type == ?;
      """, [id, type.value]);
      if (rows.isNotEmpty) {
        res.add(folder);
      }
    }
    return res;
  }

  Future<List<String>> findWithModel(FavoriteItem item) async {
    var res = <String>[];
    for (var folder in folderNames) {
      var rows = _db.select("""
        select * from "$folder"
        where id == ? and type == ?;
      """, [item.id, item.type.value]);
      if (rows.isNotEmpty) {
        res.add(folder);
      }
    }
    return res;
  }

  List<String> _getTablesWithDB() {
    final tables = _db
        .select("SELECT name FROM sqlite_master WHERE type='table';")
        .map((element) => element["name"] as String)
        .toList();
    return tables;
  }

  /// 稍后看 was first kept here, where older versions take every table for
  /// a folder and fail on it: its rows go to the history's file.
  void _moveWatchLaterOut() {
    var exists = _db.select(
      "select 1 from sqlite_master where type = 'table' and name = ?;",
      [WatchLater.table],
    ).isNotEmpty;
    if (!exists) return;
    var rows = _db
        .select('select * from "${WatchLater.table}";')
        .map(WatchLaterItem.fromRow)
        .toList();
    // Written to the history's file before the table goes: a second
    // connection to it is safe, sqlite locks the file.
    var history = sqlite3.open("${App.dataPath}/history.db");
    try {
      waitForLocks(history);
      WatchLater.adoptLegacy(history, rows);
    } finally {
      history.dispose();
    }
    _db.execute('drop table "${WatchLater.table}";');
    WatchLater().reload();
  }

  List<String> _getFolderNamesWithDB() {
    final folders = _getTablesWithDB();
    folders.remove('folder_sync');
    folders.remove('folder_order');
    var folderToOrder = <String, int>{};
    for (var folder in folders) {
      var res = _db.select("""
        select * from folder_order
        where folder_name == ?;
      """, [folder]);
      if (res.isNotEmpty) {
        folderToOrder[folder] = res.first["order_value"];
      } else {
        folderToOrder[folder] = 0;
      }
    }
    folders.sort((a, b) {
      return folderToOrder[a]! - folderToOrder[b]!;
    });
    return folders;
  }

  void updateOrder(List<String> folders) {
    _transaction(() {
      for (int i = 0; i < folders.length; i++) {
        _db.execute("""
          insert or replace into folder_order (folder_name, order_value)
          values (?, ?);
        """, [folders[i], i]);
      }
    });
    FavoritesHooks.foldersOrdered(_db, folders);
    _notifyDataChanged();
  }

  int count(String folderName) {
    return _db.select("""
      select count(*) as c
      from "$folderName"
    """).first["c"];
  }

  List<String> get folderNames => _getFolderNamesWithDB();

  int maxValue(String folder) {
    return _db.select("""
        SELECT MAX(display_order) AS max_value
        FROM "$folder";
      """).firstOrNull?["max_value"] ?? 0;
  }

  int minValue(String folder) {
    return _db.select("""
        SELECT MIN(display_order) AS min_value
        FROM "$folder";
      """).firstOrNull?["min_value"] ?? 0;
  }

  List<FavoriteItem> getFolderComics(String folder) {
    var rows = _db.select("""
        select * from "$folder"
        ORDER BY display_order;
      """);
    return rows.map((element) => FavoriteItem.fromRow(element)).toList();
  }

  static Future<List<FavoriteItem>> _getFolderComicsAsync(
      String folder, String dbPath) {
    return Isolate.run(() {
      var db = openForIsolate(dbPath);
      try {
        db.execute('BEGIN');
        if (!favoriteTableNames(db).contains(folder)) return [];
        var rows = db.select("""
          select * from "$folder"
          ORDER BY display_order;
        """);
        return rows.map((element) => FavoriteItem.fromRow(element)).toList();
      } finally {
        db.dispose();
      }
    });
  }

  /// Start a new isolate to get the comics in the folder
  Future<List<FavoriteItem>> getFolderComicsAsync(String folder) {
    return _getFolderComicsAsync(folder, _dbPath);
  }

  List<FavoriteItem> getAllComics() {
    var res = <FavoriteItem>{};
    for (final folder in folderNames) {
      var comics = _db.select("""
        select * from "$folder";
      """);
      res.addAll(comics.map((element) => FavoriteItem.fromRow(element)));
    }
    return res.toList();
  }

  static Future<List<FavoriteItem>> _getAllComicsAsync(
      List<String> folders, String dbPath) {
    return Isolate.run(() {
      var db = openForIsolate(dbPath);
      try {
        db.execute('BEGIN');
        final existing = favoriteTableNames(db).toSet();
        var res = <FavoriteItem>{};
        for (final folder in folders.where(existing.contains)) {
          var comics = db.select("""
            select * from "$folder";
          """);
          res.addAll(comics.map((element) => FavoriteItem.fromRow(element)));
        }
        return res.toList();
      } finally {
        db.dispose();
      }
    });
  }

  /// Start a new isolate to get all the comics
  Future<List<FavoriteItem>> getAllComicsAsync() {
    return _getAllComicsAsync(folderNames, _dbPath);
  }

  void addTagTo(String folder, String id, String tag) {
    _db.execute("""
      update "$folder"
      set tags = ? || tags
      where id == ?
    """, ['$tag,', id]);
    _recordTagEdit(folder, id);
    _notifyDataChanged();
  }

  List<FavoriteItemWithFolderInfo> allComics() {
    var res = <FavoriteItemWithFolderInfo>[];
    for (final folder in folderNames) {
      var comics = _db.select("""
        select * from "$folder";
      """);
      res.addAll(comics.map((element) =>
          FavoriteItemWithFolderInfo(FavoriteItem.fromRow(element), folder)));
    }
    return res;
  }

  bool existsFolder(String name) {
    return folderNames.contains(name);
  }

  /// create a folder
  String createFolder(String name, [bool renameWhenInvalidName = false]) {
    if (name.isEmpty) {
      if (renameWhenInvalidName) {
        int i = 0;
        while (existsFolder(i.toString())) {
          i++;
        }
        name = i.toString();
      } else {
        throw "name is empty!";
      }
    }
    if (existsFolder(name)) {
      if (renameWhenInvalidName) {
        var prevName = name;
        int i = 0;
        while (existsFolder(i.toString())) {
          i++;
        }
        name = prevName + i.toString();
      } else {
        throw Exception("Folder is existing");
      }
    }
    if (name.contains('"')) throw ArgumentError('Invalid folder name');
    createFavoriteTable(_db, name);
    counts[name] = 0;
    FavoritesHooks.folderCreated(_db, name);
    _notifyDataChanged();
    return name;
  }

  void linkFolderToNetwork(String folder, String source, String networkFolder) {
    _db.execute("""
      insert or replace into folder_sync (folder_name, source_key, source_folder)
      values (?, ?, ?);
    """, [folder, source, networkFolder]);
    FavoritesHooks.folderLinked(_db, folder);
  }

  bool isLinkedToNetworkFolder(
      String folder, String source, String networkFolder) {
    var res = _db.select("""
      select * from folder_sync
      where folder_name == ? and source_key == ? and source_folder == ?;
    """, [folder, source, networkFolder]);
    return res.isNotEmpty;
  }

  (String?, String?) findLinked(String folder) {
    var res = _db.select("""
      select * from folder_sync
      where folder_name == ?;
    """, [folder]);
    if (res.isEmpty) {
      return (null, null);
    }
    return (res.first["source_key"], res.first["source_folder"]);
  }

  bool comicExists(String folder, String id, ComicType type) {
    var res = _db.select("""
      select * from "$folder"
      where id == ? and type == ?;
    """, [id, type.value]);
    return res.isNotEmpty;
  }

  FavoriteItem getComic(String folder, String id, ComicType type) {
    var res = _db.select("""
      select * from "$folder"
      where id == ? and type == ?;
    """, [id, type.value]);
    if (res.isEmpty) {
      throw Exception("Comic not found");
    }
    return FavoriteItem.fromRow(res.first);
  }

  static String translateTags(List<String> tags) =>
      translateFavoriteTags(tags, (tag) => tag.translateTagsToCN);

  /// add comic to a folder.
  /// return true if success, false if already exists
  bool addComic(String folder, FavoriteItem comic,
      [int? order, String? updateTime]) {
    if (!existsFolder(folder)) {
      throw Exception("Folder does not exists");
    }
    var res = _db.select("""
      select * from "$folder"
      where id == ? and type == ?;
    """, [comic.id, comic.type.value]);
    if (res.isNotEmpty) {
      return false;
    }
    var translatedTags = translateTags(comic.tags);
    final params = [
      comic.id,
      comic.name,
      comic.author,
      comic.type.value,
      comic.tags.join(","),
      comic.coverPath,
      comic.time,
      translatedTags
    ];
    if (order != null) {
      _db.execute("""
        insert into "$folder" (id, name, author, type, tags, cover_path, time, translated_tags, display_order)
        values (?, ?, ?, ?, ?, ?, ?, ?, ?);
      """, [...params, order]);
    } else if (appdata.settings['newFavoriteAddTo'] == "end") {
      _db.execute("""
        insert into "$folder" (id, name, author, type, tags, cover_path, time, translated_tags, display_order)
        values (?, ?, ?, ?, ?, ?, ?, ?, ?);
      """, [...params, maxValue(folder) + 1]);
    } else {
      _db.execute("""
        insert into "$folder" (id, name, author, type, tags, cover_path, time, translated_tags, display_order)
        values (?, ?, ?, ?, ?, ?, ?, ?, ?);
      """, [...params, minValue(folder) - 1]);
    }
    if (updateTime != null) {
      var columns = _db.select("""
      pragma table_info("$folder");
    """);
      if (columns.any((element) => element["name"] == "last_update_time")) {
        _db.execute("""
          update "$folder"
          set last_update_time = ?
          where id == ? and type == ?;
        """, [updateTime, comic.id, comic.type.value]);
      }
    }
    if (counts[folder] == null) {
      counts[folder] = count(folder);
    } else {
      counts[folder] = counts[folder]! + 1;
    }
    _addHashedId(comic.id, comic.type.value);
    FavoritesHooks.itemsWritten(_db, folder, [(comic.id, comic.type.value)], inserted: true);
    _notifyDataChanged();
    return true;
  }

  /// Delete folder memberships and return a one-shot restoration of every column,
  /// including display_order, favorite time and optional update metadata.
  VoidCallback removeComicsForUndo(String folder, List<FavoriteItem> comics) {
    final rows = <Map<String, Object?>>[];
    // Keep the cached cover too: deleting it here would make offline Undo lossy.
    _transaction(() {
      for (final comic in comics.toSet()) {
        rows.addAll(_db.select(
          'select * from "$folder" where id == ? and type == ?;',
          [comic.id, comic.type.value],
        ).map((row) => Map<String, Object?>.from(row)));
      }
      for (final row in rows) {
        _db.execute(
          'delete from "$folder" where id == ? and type == ?;',
          [row['id'], row['type']],
        );
      }
    });
    counts[folder] = count(folder);
    final removed = [for (final row in rows) (row['id'] as String, row['type'] as int)];
    for (final (id, type) in removed) {
      reduceHashedId(id, type);
    }
    FavoritesHooks.itemsRemoved(_db, {folder: removed});
    _notifyDataChanged();
    var restored = false;
    return () {
      if (restored || !existsFolder(folder)) {
        return;
      }
      final inserted = <Map<String, Object?>>[];
      _transaction(() {
        for (final row in rows) {
          final columns = row.keys.map((key) => '"$key"').join(', ');
          final placeholders = List.filled(row.length, '?').join(', ');
          // A comic re-added since deletion keeps its newer data.
          _db.execute(
            'insert or ignore into "$folder" ($columns) values ($placeholders);',
            row.values.toList(),
          );
          if (_db.select('select changes();').first[0] == 1) {
            inserted.add(row);
          }
        }
      });
      restored = true;
      counts[folder] = count(folder);
      for (final row in inserted) {
        _addHashedId(row['id'] as String, row['type'] as int);
      }
      FavoritesHooks.itemsWritten(_db, folder, [
        for (final row in inserted) (row['id'] as String, row['type'] as int),
      ], inserted: true);
      _notifyDataChanged();
    };
  }


  void moveFavorite(
      String sourceFolder, String targetFolder, String id, ComicType type) {
    _transfer(sourceFolder, targetFolder, [(id, type.value)],
        move: true, single: true);
  }

  void batchMoveFavorites(
      String sourceFolder, String targetFolder, List<FavoriteItem> items) {
    _transfer(sourceFolder, targetFolder,
        items.map((item) => (item.id, item.type.value)), move: true);
  }

  void batchCopyFavorites(
      String sourceFolder, String targetFolder, List<FavoriteItem> items) {
    _transfer(sourceFolder, targetFolder,
        items.map((item) => (item.id, item.type.value)), move: false);
  }

  void _transfer(String sourceFolder, String targetFolder,
      Iterable<(String, int)> items, {required bool move, bool single = false}) {
    if (!existsFolder(sourceFolder) || !existsFolder(targetFolder)) {
      throw StateError('Source or target folder does not exist');
    }
    if (sourceFolder == targetFolder) return;
    final from = favoriteTable(sourceFolder);
    final to = favoriteTable(targetFolder);
    final inserted = <(String, int)>{};
    final removed = <(String, int)>[];
    var order = single ? minValue(targetFolder) - 1 : maxValue(targetFolder) + 1;
    try {
      _transaction(() {
        for (final (id, type) in items) {
          _db.execute('''
            INSERT OR IGNORE INTO $to
              (id, name, author, type, tags, cover_path, time, translated_tags, display_order)
            SELECT id, name, author, type, tags, cover_path, time, translated_tags, ?
            FROM $from WHERE id = ? AND type = ?
          ''', [order++, id, type]);
          final added = _db.updatedRows != 0;
          if (added) inserted.add((id, type));
          if (!move || (single && !added)) continue;
          _db.execute('DELETE FROM $from WHERE id = ? AND type = ?', [id, type]);
          if (_db.updatedRows != 0) removed.add((id, type));
        }
      });
    } catch (error) {
      if (single) rethrow;
      Log.error('Transfer favorites', '$error');
      return;
    }
    if (move) {
      FavoritesHooks.itemsMoved(_db, sourceFolder, targetFolder, removed, inserted);
    } else {
      FavoritesHooks.itemsWritten(_db, targetFolder, inserted, inserted: true);
    }
    counts[sourceFolder] = count(sourceFolder);
    counts[targetFolder] = count(targetFolder);
    for (final (id, type) in inserted) {
      _addHashedId(id, type);
    }
    for (final (id, type) in removed) {
      reduceHashedId(id, type);
    }
    _notifyDataChanged();
  }

  /// delete a folder
  void deleteFolder(String name) {
    var rows = const <FavoriteRow>[];
    late List<(String, int)> removed;
    _transaction(() {
      if (FavoritesHooks.enabled) {
        rows = FavoriteFolder.read(_db, name)!.rows;
        removed = [for (final row in rows) (row.id, row.type)];
      } else {
        removed = [
          for (final row in _db.select('SELECT id, type FROM ${favoriteTable(name)}'))
            (row['id'] as String, row['type'] as int),
        ];
      }
      dropFavoriteTable(_db, name);
    });
    FavoritesHooks.foldersDeleted(_db, {name: rows});
    counts.remove(name);
    for (final (id, type) in removed) {
      reduceHashedId(id, type);
    }
    _notifyDataChanged();
  }

  void deleteComicWithId(String folder, String id, ComicType type) {
    LocalFavoriteImageProvider.delete(id, type.value);
    _db.execute("""
      delete from "$folder"
      where id == ? and type == ?;
    """, [id, type.value]);
    if (_db.updatedRows == 0) return;
    FavoritesHooks.itemsRemoved(_db, {folder: [(id, type.value)]});
    if (counts[folder] != null) {
      counts[folder] = counts[folder]! - 1;
    } else {
      counts[folder] = count(folder);
    }
    reduceHashedId(id, type.value);
    _notifyDataChanged();
  }


  void batchDeleteComics(String folder, List<FavoriteItem> comics) {
    _deleteMemberships([folder], comics.map((comic) => (comic.id, comic.type.value)));
  }

  void batchDeleteComicsInAllFolders(List<ComicID> comics) {
    _deleteMemberships(folderNames, comics.map((comic) => (comic.id, comic.type.value)));
  }

  void _deleteMemberships(List<String> folders, Iterable<(String, int)> items) {
    final removed = <String, List<(String, int)>>{};
    try {
      _transaction(() {
        for (final (id, type) in items) {
          LocalFavoriteImageProvider.delete(id, type);
          for (final folder in folders) {
            _db.execute(
              'DELETE FROM ${favoriteTable(folder)} WHERE id = ? AND type = ?',
              [id, type],
            );
            if (_db.updatedRows > 0) (removed[folder] ??= []).add((id, type));
          }
        }
      });
    } catch (error) {
      Log.error('Delete favorites', '$error');
      return;
    }
    FavoritesHooks.itemsRemoved(_db, removed);
    for (final entry in removed.entries) {
      counts[entry.key] = count(entry.key);
      for (final (id, type) in entry.value) {
        reduceHashedId(id, type);
      }
    }
    _notifyDataChanged();
  }

  Future<int> removeInvalid() async {
    int count = 0;
    await Future.microtask(() {
      var all = allComics();
      for (var c in all) {
        if (c.type.isBangumi) {
          continue;
        }
        var comicSource = c.type.comicSource;
        if ((c.type == ComicType.local &&
                LocalManager().find(c.id, c.type) == null) ||
            (c.type != ComicType.local && comicSource == null)) {
          deleteComicWithId(c.folder, c.id, c.type);
          count++;
        }
      }
    });
    return count;
  }

  Future<void> clearAll() async {
    final folders = {
      for (final name in folderNames)
        name: FavoritesHooks.enabled
            ? FavoriteFolder.read(_db, name)!.rows : const <FavoriteRow>[],
    };
    _transaction(() {
      for (final name in folders.keys) {
        dropFavoriteTable(_db, name);
      }
    });
    FavoritesHooks.foldersDeleted(_db, folders);
    _backupRevision.value++;
    reload();
  }

  void reorder(List<FavoriteItem> newFolder, String folder) async {
    if (!existsFolder(folder)) {
      throw Exception("Failed to reorder: folder not found");
    }
    _db.execute("BEGIN TRANSACTION");
    try {
      for (int i = 0; i < newFolder.length; i++) {
        _db.execute("""
          update "$folder"
          set display_order = ?
          where id == ? and type == ?;
        """, [
          i,
          newFolder[i].id,
          newFolder[i].type.value
        ]);
      }
    }
    catch (e) {
      Log.error("Reorder", e.toString());
      _db.execute("ROLLBACK");
      return;
    }
    _db.execute("COMMIT");
    FavoritesHooks.itemsOrdered(_db, folder, newFolder.map((item) => (item.id, item.type.value)));
    _notifyDataChanged();
  }

  void rename(String before, String after) {
    if (existsFolder(after)) {
      throw "Name already exists!";
    }
    if (after.contains('"')) {
      throw "Invalid name";
    }
    _transaction(() => renameFavoriteTable(_db, before, after));
    FavoritesHooks.folderRenamed(_db, before, after);
    counts[after] = counts[before] ?? 0;
    counts.remove(before);
    _notifyDataChanged();
  }

  void onRead(String id, ComicType type) async {
    if (appdata.settings['moveFavoriteAfterRead'] == "none") {
      markAsRead(id, type);
      return;
    }
    var followUpdatesFolder = appdata.settings['followUpdatesFolder'];
    for (final folder in folderNames) {
      var rows = _db.select("""
        select * from "$folder"
        where id == ? and type == ?;
      """, [id, type.value]);
      if (rows.isNotEmpty) {
        var newTime = DateTime.now()
            .toIso8601String()
            .replaceFirst("T", " ")
            .substring(0, 19);
        String updateLocationSql = "";
        if (appdata.settings['moveFavoriteAfterRead'] == "end") {
          int maxValue = _db.select("""
            SELECT MAX(display_order) AS max_value
            FROM "$folder";
          """).firstOrNull?["max_value"] ?? 0;
          updateLocationSql = "display_order = ${maxValue + 1},";
        } else if (appdata.settings['moveFavoriteAfterRead'] == "start") {
          int minValue = _db.select("""
            SELECT MIN(display_order) AS min_value
            FROM "$folder";
          """).firstOrNull?["min_value"] ?? 0;
          updateLocationSql = "display_order = ${minValue - 1},";
        }
        _db.execute("""
            UPDATE "$folder"
            SET 
              $updateLocationSql
              ${followUpdatesFolder == folder ? "has_new_update = 0," : ""}
              time = ?
            WHERE id == ? and type == ?;
          """, [newTime, id, type.value]);
        if (FavoritesHooks.enabled) {
          FavoritesHooks.read(_db, folder, FavoriteRow.fromRow(rows.first), newTime);
        }
        if (followUpdatesFolder == folder) {
          updateFollowUpdatesUI();
        }
      }
    }
    _notifyDataChanged();
  }

  List<FavoriteItem> searchInFolder(String folder, String keyword) {
    var keywordList = keyword.split(" ");
    keyword = keywordList.first;
    keyword = "%$keyword%";
    var res = _db.select("""
      SELECT * FROM "$folder" 
      WHERE name LIKE ? OR author LIKE ? OR tags LIKE ? OR translated_tags LIKE ?;
    """, [keyword, keyword, keyword, keyword]);
    var comics = res.map((e) => FavoriteItem.fromRow(e)).toList();
    bool test(FavoriteItem comic, String keyword) {
      if (comic.name.contains(keyword)) {
        return true;
      } else if (comic.author.contains(keyword)) {
        return true;
      } else if (comic.tags.any((element) => element.contains(keyword))) {
        return true;
      }
      return false;
    }

    for (var i = 1; i < keywordList.length; i++) {
      comics =
          comics.where((element) => test(element, keywordList[i])).toList();
    }
    return comics;
  }

  List<FavoriteItem> search(String keyword) {
    var keywordList = keyword.split(" ");
    keyword = keywordList.first;
    var comics = <FavoriteItem>{};
    for (var table in folderNames) {
      keyword = "%$keyword%";
      var res = _db.select("""
        SELECT * FROM "$table" 
        WHERE name LIKE ? OR author LIKE ? OR tags LIKE ? OR translated_tags LIKE ?;
      """, [keyword, keyword, keyword, keyword]);
      for (var comic in res) {
        comics.add(FavoriteItem.fromRow(comic));
      }
      if (comics.length > 200) {
        break;
      }
    }

    bool test(FavoriteItem comic, String keyword) {
      keyword = keyword.trim();
      if (keyword.isEmpty) {
        return true;
      }
      if (comic.name.contains(keyword)) {
        return true;
      } else if (comic.author.contains(keyword)) {
        return true;
      } else if (comic.tags.any((element) => element.contains(keyword))) {
        return true;
      }
      return false;
    }

    return comics.where((element) {
      for (var i = 1; i < keywordList.length; i++) {
        if (!test(element, keywordList[i])) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  void editTags(String id, String folder, List<String> tags) {
    _db.execute("""
        update "$folder"
        set tags = ?
        where id == ?;
      """, [tags.join(","), id]);
    _recordTagEdit(folder, id);
    _notifyDataChanged();
  }

  void _recordTagEdit(String folder, String id) {
    final rows = _db.select('SELECT type, tags FROM ${favoriteTable(folder)} WHERE id = ?', [id]);
    for (final row in rows) {
      _db.execute('UPDATE ${favoriteTable(folder)} SET translated_tags = ? WHERE id = ? AND type = ?', [
        translateTags((row['tags'] as String).split(',')), id, row['type'],
      ]);
    }
    FavoritesHooks.itemsWritten(_db, folder, [
      for (final row in rows) (id, row['type'] as int),
    ]);
  }

  bool isExist(String id, ComicType type) {
    var hash = id.hashCode ^ type.value;
    return _hashedIds.containsKey(hash);
  }

  void updateInfo(String folder, FavoriteItem comic, [bool notify = true]) {
    _db.execute("""
      update "$folder"
      set name = ?, author = ?, cover_path = ?, tags = ?, translated_tags = ?
      where id == ? and type == ?;
    """, [
      comic.name,
      comic.author,
      comic.coverPath,
      comic.tags.join(","),
      translateTags(comic.tags),
      comic.id,
      comic.type.value
    ]);
    if (_db.updatedRows > 0) {
      FavoritesHooks.itemsWritten(_db, folder, [(comic.id, comic.type.value)]);
    }
    if (notify) {
      _notifyDataChanged();
    }
  }

  String folderToJson(String folder) {
    var res = _db.select("""
      select * from "$folder";
    """);
    return jsonEncode({
      "info": "Generated by Venera",
      "name": folder,
      "comics": res.map((e) => FavoriteItem.fromRow(e).toJson()).toList(),
    });
  }

  void fromJson(String json) {
    var data = jsonDecode(json);
    var folder = data["name"];
    if (folder == null || folder is! String) {
      throw "Invalid data";
    }
    if (existsFolder(folder)) {
      int i = 0;
      while (existsFolder("$folder($i)")) {
        i++;
      }
      folder = "$folder($i)";
    }
    createFolder(folder);
    for (var comic in data["comics"]) {
      try {
        addComic(folder, FavoriteItem.fromJson(comic));
      } catch (e) {
        Log.error("Import Data", e.toString());
      }
    }
  }

  void prepareTableForFollowUpdates(String table, [bool clearData = true]) {
    // check if the table has the column "last_update_time" "has_new_update" "last_check_time"
    var columns = _db.select("""
      pragma table_info("$table");
    """);
    if (!columns.any((element) => element["name"] == "last_update_time")) {
      _db.execute("""
        alter table "$table"
        add column last_update_time TEXT;
      """);
    }
    if (!columns.any((element) => element["name"] == "has_new_update")) {
      _db.execute("""
        alter table "$table"
        add column has_new_update int;
      """);
    }
    if (clearData) {
      _db.execute("""
        update "$table"
        set has_new_update = 0;
      """);
    }
    if (!columns.any((element) => element["name"] == "last_check_time")) {
      _db.execute("""
        alter table "$table"
        add column last_check_time int;
      """);
    }
  }

  void updateUpdateTime(
    String folder,
    String id,
    ComicType type,
    String updateTime,
  ) {
    var oldTime = _db.select("""
      select last_update_time from "$folder"
      where id == ? and type == ?;
    """, [id, type.value]).first['last_update_time'];
    var hasNewUpdate = oldTime != updateTime;
    _db.execute("""
      update "$folder"
      set last_update_time = ?, has_new_update = ?, last_check_time = ?
      where id == ? and type == ?;
    """, [
      updateTime,
      hasNewUpdate ? 1 : 0,
      DateTime.now().millisecondsSinceEpoch,
      id,
      type.value,
    ]);
  }

  void updateCheckTime(
    String folder,
    String id,
    ComicType type,
  ) {
    _db.execute("""
      update "$folder"
      set last_check_time = ?
      where id == ? and type == ?;
    """, [DateTime.now().millisecondsSinceEpoch, id, type.value]);
  }

  int countUpdates(String folder) {
    return _db.select("""
      select count(*) as c from "$folder"
      where has_new_update == 1;
    """).first['c'];
  }

  List<FavoriteItemWithUpdateInfo> getUpdates(String folder) {
    if (!existsFolder(folder)) {
      return [];
    }
    var res = _db.select("""
      select * from "$folder"
      where has_new_update == 1;
    """);
    return res
        .map(
          (e) => FavoriteItemWithUpdateInfo(
            FavoriteItem.fromRow(e),
            e['last_update_time'],
            e['has_new_update'] == 1,
            e['last_check_time'],
          ),
        )
        .toList();
  }

  List<FavoriteItemWithUpdateInfo> getComicsWithUpdatesInfo(String folder) {
    if (!existsFolder(folder)) {
      return [];
    }
    var res = _db.select("""
      select * from "$folder";
    """);
    return res
        .map(
          (e) => FavoriteItemWithUpdateInfo(
            FavoriteItem.fromRow(e),
            e['last_update_time'],
            e['has_new_update'] == 1,
            e['last_check_time'],
          ),
        )
        .toList();
  }

  void markAsRead(String id, ComicType type) {
    var folder = appdata.settings['followUpdatesFolder'];
    // null until the user picks a folder for following updates
    if (folder == null || !existsFolder(folder)) {
      return;
    }
    _db.execute("""
      update "$folder"
      set has_new_update = 0
      where id == ? and type == ?;
    """, [id, type.value]);
  }

  void _transaction(void Function() action) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      action();
      _db.execute('COMMIT');
    } catch (_) {
      if (!_db.autocommit) _db.execute('ROLLBACK');
      rethrow;
    }
  }

  void close() {
    isInitialized = false;
    _db.dispose();
  }

  void notifyChanges() {
    notifyListeners();
  }
}
