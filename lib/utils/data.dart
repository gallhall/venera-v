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
import 'package:venera/foundation/sync/source_vault/login_cookies.dart';
import 'package:venera/foundation/sync/sync_service.dart';
import 'package:venera/network/cookie_jar.dart';
import 'package:venera/utils/ext.dart';
import 'package:zip_flutter/zip_flutter.dart';

import 'backup_restore.dart';
import 'data_sync.dart';
import 'io.dart';

Future<T> exportAppData<T>(
  Future<T> Function(File file) use, {
  bool sync = true,
}) => AppCaches().withTemporaryDirectory((directory) async {
  final cacheFile = directory.joinFile('data.venera');
  await appdata.withDataWriteLock(
    () => _writeArchive(App.dataPath, directory.path, cacheFile.path, sync),
  );
  return use(cacheFile);
});

// Keep the upload callback (and its client and pending futures) outside
// the closure sent to the archive isolate.
Future<void> _writeArchive(
  String dataPath,
  String cachePath,
  String cacheFilePath,
  bool sync,
) => Isolate.run(() {
  final zip = ZipFile.open(cacheFilePath);
  Directory? filtered;
  try {
    for (final name in backupDatabases.keys) {
      zip.addFile(name, FilePath.join(dataPath, name));
    }
    zip.addFile(
      'appdata.json',
      FilePath.join(dataPath, sync ? 'syncdata.json' : 'appdata.json'),
    );
    zip.addDirectory('comic_source');
    for (final file in Directory(
      FilePath.join(dataPath, 'comic_source'),
    ).listSync()) {
      if (file is! File || file.name.endsWith('.tmp')) continue;
      final legacy = file.name.endsWith('.data')
          ? legacySourceData(file.readAsStringSync())
          : null;
      var sourcePath = file.path;
      if (legacy != null) {
        filtered ??= Directory(cachePath).createTempSync('legacy-sources-');
        sourcePath = FilePath.join(filtered.path, file.name);
        File(sourcePath).writeAsStringSync(legacy);
      }
      zip.addFile('comic_source/${file.name}', sourcePath);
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

typedef _RestoreOwner = ({
  String name,
  void Function() close,
  FutureOr<void> Function() open,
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
  final owners = <_RestoreOwner>[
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
  final names = [
    for (final owner in owners) owner.name,
    if (newSettings != null) ...['appdata.json', 'syncdata.json'],
    if (sources.existsSync()) 'comic_source',
  ];
  if (newSettings != null) {
    stage
        .joinFile('appdata.json')
        .writeAsStringSync(jsonEncode(newSettings), flush: true);
    if (appdata.dataForWebDav(newSettings) case final filtered?) {
      stage
          .joinFile('syncdata.json')
          .writeAsStringSync(jsonEncode(filtered), flush: true);
    }
  }

  final closed = <_RestoreOwner>[];
  final reopening = <_RestoreOwner>[];
  var reloadSources = false;
  try {
    for (final owner in owners) {
      owner.close();
      closed.add(owner);
    }
    files.apply(names);
    if (newSettings != null) appdata.applyBackupSettings(newSettings);
    for (final owner in closed) {
      reopening.add(owner);
      await owner.open();
    }
    if (names.contains('comic_source')) {
      reloadSources = true;
      await ComicSourceManager().reload();
    }
    // Reopen/migration may have adjusted settings, e.g. a missing follow folder.
    if (newSettings != null) {
      await appdata.persistCurrentSettings();
    }
    AppVaultLocal.markBackupRestore();
    if (owners.any((owner) => owner.name != 'cookie.db')) {
      SyncService.prepareBackupRestore();
    }
    files.commit();
  } catch (error, stack) {
    try {
      for (final owner in reopening.reversed) {
        owner.close();
      }
      files.rollback();
      appdata.applyBackupSettings(oldSettings);
      for (final owner in closed) {
        await owner.open();
      }
      if (reloadSources) await ComicSourceManager().reload();
    } catch (rollbackError, rollbackStack) {
      Log.error('Backup restore', rollbackError, rollbackStack);
      throw StateError(
        'Could not complete backup rollback. Restart the app to retry recovery.',
      );
    }
    Error.throwWithStackTrace(error, stack);
  } finally {
    if (newSettings != null) appdata.notifyBackupSettingsChanged();
  }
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
