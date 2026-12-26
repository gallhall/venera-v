import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:sqlite3/sqlite3.dart';
import 'package:venera/foundation/app_caches.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/sync/source_vault/app_local.dart';
import 'package:venera/foundation/sync/sync_service.dart';
import 'package:venera/network/cookie_jar.dart';
import 'package:venera/utils/ext.dart';
import 'package:zip_flutter/zip_flutter.dart';

import 'backup_fingerprint.dart';
import 'backup_inputs.dart';
import 'backup_restore.dart';
import 'backup_restore_transaction.dart';
import 'data_sync.dart';
import 'io.dart';

Future<T> exportAppData<T>(
  Future<T> Function(File file) use, {
  bool sync = true,
  int? backupVersion,
  void Function(String?)? onSnapshot,
}) => AppCaches().withTemporaryDirectory((directory) async {
  final cacheFile = directory.joinFile('data.venera');
  final digest = await appdata.withDataWriteLock(() async {
    var settingsPath = FilePath.join(
      App.dataPath, sync ? 'syncdata.json' : 'appdata.json',
    );
    if (backupVersion != null) {
      final data = appdata.dataForWebDav(appdata.backupSettingsSnapshot());
      final settings = data['settings'] as Map;
      if (settings.containsKey('dataVersion')) {
        settings['dataVersion'] = backupVersion;
      }
      final staged = directory.joinFile('appdata.json');
      await staged.writeAsString(jsonEncode(data));
      settingsPath = staged.path;
    }
    return _writeArchive(
      App.dataPath, directory.path, cacheFile.path, settingsPath, onSnapshot != null,
    );
  });
  onSnapshot?.call(digest);
  return use(cacheFile);
});

// Keep the upload callback (and its client and pending futures) outside
// the closure sent to the archive isolate.
Future<String?> _writeArchive(
  String dataPath,
  String cachePath,
  String cacheFilePath,
  String settingsPath,
  bool fingerprint,
) => Isolate.run(() {
  final zip = ZipFile.open(cacheFilePath);
  final sources = Directory(FilePath.join(cachePath, 'comic_source'));
  try {
    for (final name in backupDatabases.keys) {
      final sourcePath = FilePath.join(dataPath, name);
      if (!File(sourcePath).existsSync()) continue;
      final snapshotPath = FilePath.join(cachePath, name);
      final db = sqlite3.open(sourcePath, mode: OpenMode.readOnly);
      try {
        db.execute('PRAGMA busy_timeout = 5000');
        db.execute('VACUUM INTO ?', [snapshotPath]);
      } finally {
        db.dispose();
      }
      zip.addFile(name, snapshotPath);
    }
    zip.addFile('appdata.json', settingsPath);
    zip.addDirectory('comic_source');
    for (final source in backupSources(dataPath)) {
      var sourcePath = source.file.path;
      // Hash the same immutable files as the ZIP, even if a source saves
      // again while SQLite snapshots are being prepared.
      if (fingerprint || source.filtered != null) {
        sources.createSync();
        sourcePath = FilePath.join(sources.path, source.name);
        if (source.filtered case final legacy?) {
          File(sourcePath).writeAsStringSync(legacy);
        } else {
          source.file.copySync(sourcePath);
        }
      }
      zip.addFile('comic_source/${source.name}', sourcePath);
    }
    if (!fingerprint) return null;
    try {
      return digestBackupInputs(
        cachePath, jsonDecode(File(settingsPath).readAsStringSync()),
      );
    } catch (_) {
      // A manual backup can still publish a valid archive.
      return null;
    }
  } finally {
    zip.close();
  }
});

/// Returns false when a caller that requested a newer backup was already
/// up to date. A manual restore has no version restriction.
Future<bool> importAppData(
  File file, {
  bool checkVersion = false,
  int? backupVersion,
}) => SyncService.withBackupRestore(() async {
  final files = BackupRestoreFiles(App.dataPath);
  return files.prepare((stage) async {
    final archivePath = file.path;
    final stagePath = stage.path;
    final incoming = await Isolate.run(
      () => unpackFullBackup(archivePath, stagePath),
    );
    return appdata.withDataWriteLock(() async {
      final metadata = incoming?['settings'] as Map?;
      final version = metadata?['dataVersion'];
      final currentVersion = appdata.settings['dataVersion'];
      if (checkVersion && currentVersion is int) {
        final versions = [
          if (version is int) version,
          if (backupVersion != null) backupVersion,
        ];
        if (versions.isEmpty ||
            versions.any((value) => value <= currentVersion)) {
          return false;
        }
      }
      await _restoreFullBackup(files, stage, incoming);
      DataSync.instance?.resetAfterRestore();
      return true;
    });
  });
});

Future<void> _restoreFullBackup(
  BackupRestoreFiles files,
  Directory stage,
  Map<String, dynamic>? incoming,
) async {
  final history = HistoryManager();
  final favorites = LocalFavoritesManager();
  final stagedHistory = stage.joinFile('history.db');
  final stagedFavorites = stage.joinFile('local_favorite.db');
  if (stagedFavorites.existsSync() && !stagedHistory.existsSync()) {
    // Reopening an old favorites database may migrate its 稍后看 to history.
    // Journal history too, even if the archive omitted it.
    history.database.execute('VACUUM INTO ?', [stagedHistory.path]);
  }
  final owners = <RestoreOwner>[
    if (stagedHistory.existsSync())
      (name: 'history.db', close: history.close, open: history.init),
    if (stagedFavorites.existsSync())
      (name: 'local_favorite.db', close: favorites.close, open: favorites.init),
    if (stage.joinFile('cookie.db').existsSync())
      (
        name: 'cookie.db',
        close: () => SingleInstanceCookieJar.instance?.dispose(),
        open: () {
          final jar = SingleInstanceCookieJar.instance;
          if (jar == null) {
            SingleInstanceCookieJar(FilePath.join(App.dataPath, 'cookie.db'));
          } else {
            // Existing interceptors retain this instance.
            jar.init();
          }
        },
      ),
  ];
  final oldSettings = appdata.backupSettingsSnapshot();
  final newSettings = incoming == null
      ? null
      : appdata.prepareBackupSettings(incoming);
  final sources = Directory(FilePath.join(stage.path, 'comic_source'));
  if (newSettings != null) {
    stage
        .joinFile('appdata.json')
        .writeAsStringSync(jsonEncode(newSettings), flush: true);
    stage.joinFile('syncdata.json').writeAsStringSync(
      jsonEncode(appdata.dataForWebDav(newSettings)), flush: true,
    );
  }

  await restoreBackupTransaction(
    files: files,
    owners: owners,
    applySettings: newSettings == null
        ? null
        : () => appdata.applyBackupSettings(newSettings),
    restoreSettings: () => appdata.applyBackupSettings(oldSettings),
    persistSettings: appdata.persistCurrentSettings,
    notifySettings: appdata.notifyBackupSettingsChanged,
    reload: sources.existsSync()
        ? () async {
            await ComicSourceManager().reload();
          }
        : null,
    markRestore: AppVaultLocal.markBackupRestore,
    prepareRejoin: SyncService.prepareBackupRestore,
  );
}

Future<void> importPicaData(File file) => AppCaches().withTemporaryDirectory((
  cacheDir,
) async {
  final cacheDirPath = cacheDir.path;
  await Isolate.run(() {
    ZipFile.openAndExtract(file.path, cacheDirPath);
  });
  var localFavoriteFile = cacheDir.joinFile("local_favorite.db");
  if (localFavoriteFile.existsSync()) {
    var db = sqlite3.open(localFavoriteFile.path);
    try {
      var folderNames = db
          .select("SELECT name FROM sqlite_master WHERE type='table';")
          .map((e) => e["name"] as String)
          .toList();
      folderNames.removeWhere((e) => e == "folder_order" || e == "folder_sync");
      for (var folderSyncValue in db.select("SELECT * FROM folder_sync;")) {
        var folderName = folderSyncValue["folder_name"];
        String sourceKey = folderSyncValue["key"];
        sourceKey = sourceKey.toLowerCase() == "htmanga" ? "wnacg" : sourceKey;
        // 有值就跳过
        if (LocalFavoritesManager().findLinked(folderName).$1 != null) {
          continue;
        }
        try {
          LocalFavoritesManager().linkFolderToNetwork(
            folderName,
            sourceKey,
            jsonDecode(folderSyncValue["sync_data"])["folderId"],
          );
        } catch (e, stack) {
          Log.error(e.toString(), stack);
        }
      }
      for (var folderName in folderNames) {
        if (!LocalFavoritesManager().existsFolder(folderName)) {
          LocalFavoritesManager().createFolder(folderName);
        }
        for (var comic in db.select("SELECT * FROM \"$folderName\";")) {
          LocalFavoritesManager().addComic(
            folderName,
            FavoriteItem(
              id: comic['target'],
              name: comic['name'],
              coverPath: comic['cover_path'],
              author: comic['author'],
              type: ComicType(switch (comic['type']) {
                0 => 'picacg'.hashCode,
                1 => 'ehentai'.hashCode,
                2 => 'jm'.hashCode,
                3 => 'hitomi'.hashCode,
                4 => 'wnacg'.hashCode,
                6 => 'nhentai'.hashCode,
                _ => comic['type'],
              }),
              tags: comic['tags'].split(','),
            ),
          );
        }
      }
    } catch (e) {
      Log.error("Import Data", "Failed to import local favorite: $e");
    } finally {
      db.dispose();
    }
  }
  var historyFile = cacheDir.joinFile("history.db");
  if (historyFile.existsSync()) {
    var db = sqlite3.open(historyFile.path);
    try {
      for (var comic in db.select("SELECT * FROM history;")) {
        HistoryManager().addHistory(
          History.fromMap({
            "type": switch (comic['type']) {
              0 => 'picacg'.hashCode,
              1 => 'ehentai'.hashCode,
              2 => 'jm'.hashCode,
              3 => 'hitomi'.hashCode,
              4 => 'wnacg'.hashCode,
              5 => 'nhentai'.hashCode,
              _ => comic['type'],
            },
            "id": comic['target'],
            "max_page": comic["max_page"],
            "ep": comic["ep"],
            "page": comic["page"],
            "time": comic["time"],
            "title": comic["title"],
            "subtitle": comic["subtitle"],
            "cover": comic["cover"],
            "readEpisode": [comic["ep"]],
          }),
        );
      }
      List<ImageFavoritesComic> imageFavoritesComicList =
          ImageFavoriteManager().comics;
      for (var comic in db.select("SELECT * FROM image_favorites;")) {
        String sourceKey = comic["id"].split("-")[0];
        // 换名字了, 绅士漫画
        if (sourceKey.toLowerCase() == "htmanga") {
          sourceKey = "wnacg";
        }
        if (ComicSource.find(sourceKey) == null) {
          continue;
        }
        String id = comic["id"].split("-")[1];
        int page = comic["page"];
        // 章节和page是从1开始的, pica 可能有从 0 开始的, 得转一下
        int ep = comic["ep"] == 0 ? 1 : comic["ep"];
        String title = comic["title"];
        String epName = "";
        ImageFavoritesComic? tempComic = imageFavoritesComicList
            .firstWhereOrNull((e) => e.id == id && e.sourceKey == sourceKey);
        ImageFavorite curImageFavorite = ImageFavorite(
          page,
          "",
          null,
          "",
          id,
          ep,
          sourceKey,
          epName,
        );
        if (tempComic == null) {
          tempComic = ImageFavoritesComic(
            id,
            [],
            title,
            sourceKey,
            [],
            [],
            DateTime.now(),
            "",
            {},
            "",
            1,
          );
          tempComic.imageFavoritesEp = [
            ImageFavoritesEp("", ep, [curImageFavorite], epName, 1),
          ];
          imageFavoritesComicList.add(tempComic);
        } else {
          ImageFavoritesEp? tempEp = tempComic.imageFavoritesEp
              .firstWhereOrNull((e) => e.ep == ep);
          if (tempEp == null) {
            tempComic.imageFavoritesEp.add(
              ImageFavoritesEp("", ep, [curImageFavorite], epName, 1),
            );
          } else {
            // 如果已经有这个page了, 就不添加了
            if (tempEp.imageFavorites.firstWhereOrNull((e) => e.page == page) ==
                null) {
              tempEp.imageFavorites.add(curImageFavorite);
            }
          }
        }
      }
      for (var temp in imageFavoritesComicList) {
        ImageFavoriteManager().addOrUpdateOrDelete(
          temp,
          temp == imageFavoritesComicList.last,
        );
      }
    } catch (e, stack) {
      Log.error("Import Data", "Failed to import history: $e", stack);
    } finally {
      db.dispose();
    }
  }
});
