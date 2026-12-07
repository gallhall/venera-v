import 'package:venera/foundation/app_caches.dart';
import 'package:flutter/foundation.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/foundation/sync/sync_service.dart';
import 'package:venera/foundation/watch_later.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/utils/data.dart';
import 'package:webdav_client/webdav_client.dart' hide File;
import 'package:venera/utils/translations.dart';

import 'io.dart';
import 'webdav_backup.dart';

/// The 完整备份 on WebDAV: a `.venera` snapshot of all data.
///
/// Restoring one replaces local data, so it only ever happens when the user
/// asks for it ([restore] from a button). Uploading one happens on the
/// user's request ([uploadData]) or, with automatic backup on, when data
/// changes ([onDataChanged]); nothing else uploads.
class DataSync with ChangeNotifier {
  DataSync._() : _upload = null, _download = null {
    _listen();
    if (App.isDesktop) {
      Future.delayed(const Duration(seconds: 1), () {
        var controller = WindowFrame.of(App.rootContext);
        controller.addCloseListener(_handleWindowClose);
      });
    }
  }

  /// With [upload] and [download] standing in for the network.
  @visibleForTesting
  DataSync.forTest({
    required Future<Res<bool>> Function() upload,
    required Future<Res<bool>> Function() download,
  }) : _upload = upload, _download = download {
    _listen();
  }

  final Future<Res<bool>> Function()? _upload;
  final Future<Res<bool>> Function()? _download;

  void _listen() {
    // Nothing is downloaded here: a full backup would replace local data at
    // every start.
    LocalFavoritesManager().addListener(onDataChanged);
    ComicSourceManager().addListener(() {
      if (!refreshingSyncedSources) onDataChanged();
    });
    // 稍后看 lives in history.db and notifies on its own.
    WatchLater().addListener(onDataChanged);
  }

  static bool refreshingSyncedSources = false;

  /// Data changed: upload a full backup if automatic backup is on.
  void onDataChanged() {
    if (isEnabled && !SyncService.restoringBackup) {
      (_upload ?? uploadData)();
    }
  }

  /// The user asked to restore the full backup from WebDAV.
  Future<Res<bool>> restore() =>
      _download?.call() ?? downloadData(allowOlder: true);

  /// The user asked to upload a full backup to WebDAV.
  Future<Res<bool>> backup() => (_upload ?? uploadData)();

  bool _handleWindowClose() {
    if (_isUploading) {
      _showWindowCloseDialog();
      return false;
    }
    return true;
  }

  void _showWindowCloseDialog() async {
    showLoadingDialog(
      App.rootContext,
      cancelButtonText: "Shut Down".tl,
      onCancel: () => exit(0),
      barrierDismissible: false,
      message: "Uploading data...".tl,
    );
    while (_isUploading) {
      await Future.delayed(const Duration(milliseconds: 50));
    }
    exit(0);
  }

  static DataSync? instance;

  factory DataSync() => instance ?? (instance = DataSync._());

  bool _isDownloading = false;

  bool get isDownloading => _isDownloading;

  bool _isUploading = false;

  bool get isUploading => _isUploading;

  bool _haveWaitingTask = false;

  String? _lastError;

  String? get lastError => _lastError;

  /// A WebDAV account is set.
  bool get isConfigured {
    var config = appdata.settings['webdav'];
    return config is List && config.isNotEmpty;
  }

  /// Automatic backup is on: every data change uploads a full backup.
  bool get isEnabled {
    var autoSync = appdata.implicitData['webdavAutoSync'] ?? false;
    return autoSync == true && isConfigured;
  }

  List<String>? _validateConfig() {
    var config = appdata.settings['webdav'];
    if (config is! List) {
      return null;
    }
    if (config.isEmpty) {
      return [];
    }
    if (config.length != 3 || config.whereType<String>().length != 3) {
      return null;
    }
    return List.from(config);
  }

  Future<Res<bool>> uploadData() async {
    if (isDownloading || SyncService.restoringBackup) return const Res(false);
    if (_haveWaitingTask) return const Res(false);
    while (isUploading) {
      _haveWaitingTask = true;
      await Future.delayed(const Duration(milliseconds: 100));
    }
    _haveWaitingTask = false;
    _isUploading = true;
    _lastError = null;
    notifyListeners();
    try {
      var config = _validateConfig();
      if (config == null) {
        _lastError = 'Invalid WebDAV configuration';
        return const Res.error('Invalid WebDAV configuration');
      }
      if (config.isEmpty) {
        return const Res(false);
      }
      String url = config[0];
      String user = config[1];
      String pass = config[2];

      var client = newClient(
        url,
        user: user,
        password: pass,
        adapter: RHttpAdapter(),
      );

      try {
        appdata.settings['dataVersion']++;
        await appdata.saveData(false);
        final backup = WebDavBackupFile.create(
          appdata.settings['dataVersion'] as int,
        );
        await exportAppData(
          (data) async => backup.upload(client, await data.readAsBytes()),
          sync: appdata.settings['disableSyncFields'].toString().isNotEmpty,
        );
        Log.info("Upload Data", "Data uploaded successfully");
        return const Res(true);
      } catch (e, s) {
        Log.error("Upload Data", e, s);
        _lastError = e.toString();
        return Res.error(e.toString());
      }
    } finally {
      _isUploading = false;
      notifyListeners();
    }
  }

  Future<Res<bool>> downloadData({bool allowOlder = false}) async {
    if (_haveWaitingTask || SyncService.restoringBackup) return const Res(false);
    while (isDownloading || isUploading) {
      _haveWaitingTask = true;
      await Future.delayed(const Duration(milliseconds: 100));
    }
    _haveWaitingTask = false;
    _isDownloading = true;
    _lastError = null;
    notifyListeners();
    try {
      var config = _validateConfig();
      if (config == null) {
        _lastError = 'Invalid WebDAV configuration';
        return const Res.error('Invalid WebDAV configuration');
      }
      if (config.isEmpty) {
        return const Res(false);
      }
      String url = config[0];
      String user = config[1];
      String pass = config[2];

      var client = newClient(
        url,
        user: user,
        password: pass,
        adapter: RHttpAdapter(),
      );

      try {
        final files = await WebDavBackupFile.list(client);
        if (files.isEmpty) throw 'No data file found';
        final backup = files.last;
        final currentVersion = appdata.settings['dataVersion'];
        final version = backup.version;
        if (!allowOlder &&
            version != null &&
            currentVersion is int &&
            version <= currentVersion) {
          Log.info('Data Sync', 'No new data to download');
          return const Res(false);
        }
        return await AppCaches().withTemporaryDirectory((directory) async {
          final localFile = directory.joinFile('backup.venera');
          await client.read2File(backup.name, localFile.path);
          final applied = await importAppData(
            localFile,
            checkVersion: !allowOlder,
            backupVersion: version,
          );
          if (applied) Log.info('Data Sync', 'Data downloaded successfully');
          return Res(applied);
        });
      } catch (e, s) {
        Log.error("Data Sync", e, s);
        _lastError = e.toString();
        return Res.error(e.toString());
      }
    } finally {
      _isDownloading = false;
      notifyListeners();
    }
  }
}
