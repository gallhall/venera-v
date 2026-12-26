import 'dart:async';

import 'package:venera/foundation/app_caches.dart';
import 'package:flutter/foundation.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/webdav_account.dart';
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

import 'backup_fingerprint.dart';
import 'io.dart';
import 'webdav_backup.dart';

/// The 完整备份 on WebDAV: a `.venera` snapshot of all data.
///
/// Restoring one replaces local data, so it only ever happens when the user
/// asks for it ([restore] from a button). Uploading one happens on the
/// user's request ([uploadData]) or, with automatic backup on, when data
/// changes ([onDataChanged]); nothing else uploads.
class DataSync with ChangeNotifier {
  DataSync._()
    : _testClient = null,
      _upload = null,
      _download = null,
      _saveState = appdata.writeImplicitData,
      _fingerprint = backupFingerprint {
    _listen();
    if (App.isDesktop) {
      Future.delayed(const Duration(seconds: 1), () {
        final context = App.rootNavigatorKey.currentContext;
        if (context == null) return; // Headless backup has no window.
        final controller = WindowFrame.of(context);
        controller.addCloseListener(_handleWindowClose);
      });
    }
  }

  /// With [upload] and [download] standing in for the network.
  @visibleForTesting
  DataSync.forTest({
    Future<Res<bool>> Function()? upload,
    Client? client,
    required Future<Res<bool>> Function() download,
    Future<String> Function() fingerprint = backupFingerprint,
    VoidCallback? saveState,
  }) : assert((upload == null) != (client == null)),
       _testClient = client,
       _upload = upload,
       _download = download,
       _saveState = saveState ?? _ignoreWrite,
       _fingerprint = fingerprint {
    _listen();
  }

  final Client? _testClient;
  final Future<Res<bool>> Function()? _upload;
  final Future<Res<bool>> Function()? _download;

  final Future<String> Function() _fingerprint;
  late final _changes = <Listenable, VoidCallback>{
    LocalFavoritesManager().backupChanges: () => onDataChanged(source: 'favorites'),
    ComicSourceManager().backupChanges: () => onDataChanged(source: 'sources'),
    WatchLater().backupChanges: () => onDataChanged(source: 'watch later'),
  };
  String _source = 'persisted pending';
  bool _retryScheduled = false;
  int? _activeRevision;
  Timer? _timer;
  int _revision = 0;
  static const _pendingKey = 'pendingFullBackup';
  static const _pendingTempsKey = 'pendingWebdavTempUploads';
  static const _successKey = 'lastFullBackupSuccess';

  Set<String> _pendingTempsFor(String account) {
    final saved = appdata.implicitData[_pendingTempsKey];
    if (saved is! Map) return {};
    final list = saved[account];
    if (list is! List) return {};
    return {
      for (final item in list)
        if (item is String && WebDavBackupFile.isStagingName(item)) item,
    };
  }

  Future<void> _recordTempStarted(String account, String temporary) async {
    final saved = appdata.implicitData[_pendingTempsKey];
    final map = <String, dynamic>{
      if (saved is Map)
        for (final entry in saved.entries)
          if (entry.key is String) entry.key as String: entry.value,
    };
    final list = _pendingTempsFor(account)..add(temporary);
    map[account] = list.toList();
    appdata.implicitData[_pendingTempsKey] = map;
    _saveState();
    if (_saveState == appdata.writeImplicitData) {
      await appdata.pendingImplicitWrites;
    }
  }

  @visibleForTesting
  String? get accountScopeForTest => _account;

  @visibleForTesting
  Set<String> pendingTempsForTest(String account) => _pendingTempsFor(account);

  @visibleForTesting
  Future<void> recordTempStartedForTest(String account, String temporary) =>
      _recordTempStarted(account, temporary);

  @visibleForTesting
  Future<void> recordTempClearedForTest(String account, String temporary) =>
      _recordTempCleared(account, temporary);

  Future<void> _recordTempCleared(String account, String temporary) async {
    final saved = appdata.implicitData[_pendingTempsKey];
    if (saved is! Map || !saved.containsKey(account)) return;
    final list = _pendingTempsFor(account)..remove(temporary);
    final map = <String, dynamic>{
      for (final entry in saved.entries)
        if (entry.key is String) entry.key as String: entry.value,
    };
    if (list.isEmpty) {
      map.remove(account);
    } else {
      map[account] = list.toList();
    }
    if (map.isEmpty) {
      appdata.implicitData.remove(_pendingTempsKey);
    } else {
      appdata.implicitData[_pendingTempsKey] = map;
    }
    _saveState();
    if (_saveState == appdata.writeImplicitData) {
      await appdata.pendingImplicitWrites;
    }
  }

  DateTime? get lastSuccess {
    final saved = appdata.implicitData[_successKey];
    if (saved is! Map || saved['account'] != _account) return null;
    final time = saved['time'];
    return time is int ? DateTime.fromMillisecondsSinceEpoch(time) : null;
  }

  void _recordSuccess(String account) {
    appdata.implicitData[_successKey] = {
      'account': account,
      'time': DateTime.now().millisecondsSinceEpoch,
    };
  }

  static const _lastKey = 'fullBackupFingerprint';

  void _listen() {
    _changes.forEach((changes, listener) => changes.addListener(listener));
  }

  @override
  void dispose() {
    _cancelTimer();
    _changes.forEach((changes, listener) => changes.removeListener(listener));
    super.dispose();
  }

  String? get _account => webDavAccount(appdata.settings['webdav']);

  bool get busy => _active != null;

  bool get hasPendingBackup =>
      isEnabled &&
      _account != null &&
      appdata.implicitData[_pendingKey] == _account;

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  static void _ignoreWrite() {}
  final VoidCallback _saveState;

  void onDataChanged({String source = 'data'}) {
    if (!isEnabled || SyncService.restoringBackup) return;
    final account = _account;
    if (account == null) return;
    _revision++;
    _source = source;
    _retryScheduled = false;
    if (appdata.implicitData[_pendingKey] != account) {
      appdata.implicitData[_pendingKey] = account;
      _saveState();
    }
    // A fixed window avoids indefinitely postponing a busy reader's backup.
    _timer ??= Timer(
      const Duration(minutes: 1), () => flushPending(trigger: '60s'),
    );
  }

  void configurationChanged() {
    if (!hasPendingBackup) {
      _cancelTimer();
      if (appdata.implicitData.remove(_pendingKey) != null) _saveState();
    }
    if (isEnabled && !hasPendingBackup) unawaited(_rememberInitialState());
  }

  // Establish the comparison point on first enable, without a network request.
  Future<void> _rememberInitialState() async {
    final account = _account;
    final revision = _revision;
    if (account == null || _lastDigest(account) != null) return;
    try {
      final digest = await _fingerprint();
      if (_account == account &&
          isEnabled &&
          revision == _revision &&
          !hasPendingBackup &&
          _lastDigest(account) == null) {
        _remember(account, digest);
        _saveState();
      }
    } catch (error, stack) {
      Log.error('Backup fingerprint', error, stack);
    }
  }

  String? _lastDigest(String account) {
    final saved = appdata.implicitData[_lastKey];
    return saved is Map &&
            saved['account'] == account &&
            saved['digest'] is String
        ? saved['digest'] as String
        : null;
  }

  void _remember(String account, String digest) {
    appdata.implicitData[_lastKey] = {'account': account, 'digest': digest, 'format': 2};
  }

  bool _resumedDuringUpload = false;

  void resume() {
    if (_timer != null) return;
    if (_active != null) {
      if (_activeRevision == _revision && hasPendingBackup) {
        _resumedDuringUpload = true;
      }
      return;
    }
    if (hasPendingBackup) {
      unawaited(flushPending(trigger: 'resume'));
    } else {
      configurationChanged();
    }
  }

  Future<void> flushPending({String trigger = 'flush'}) async {
    _cancelTimer();
    if (hasPendingBackup) await _runUpload(automatic: true, trigger: trigger);
  }

  void resetAfterRestore() {
    _restoreGeneration++;
    _revision++;
    _cancelTimer();
    appdata.implicitData.remove(_pendingKey);
    appdata.implicitData.remove(_lastKey);
    _saveState();
  }

  Future<Res<bool>> restore() =>
      _download?.call() ?? downloadData(allowOlder: true);

  Future<Res<bool>> backup() => uploadData();

  bool _handleWindowClose() {
    if ((_active != null && !_isDownloading) || hasPendingBackup) {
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
      message: "Uploading full backup to WebDAV...".tl,
    );
    await flushPending(trigger: 'close');
    while (_active != null) {
      await _active!.future;
    }
    await appdata.pendingImplicitWrites;
    exit(0);
  }

  static DataSync? instance;

  factory DataSync() => instance ?? (instance = DataSync._());

  bool _isDownloading = false;

  bool get isDownloading => _isDownloading;

  bool _isUploading = false;

  bool get isUploading => _isUploading;

  // A manual upload or restore can follow a pending comparison. Recheck the
  // account and the pending flag after waiting, before doing any network I/O.
  Completer<void>? _active;
  int _restoreGeneration = 0;

  String? _lastError;

  String? get lastError => _lastError;

  /// A WebDAV account is set.
  bool get isConfigured {
    var config = appdata.settings['webdav'];
    return config is List && config.isNotEmpty;
  }

  /// Automatic full backups are independent of two-way sync.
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

  Client _backupClient(List<String> config) {
    const timeout = Duration(seconds: 180);
    return newClient(
        config[0],
        user: config[1],
        password: config[2],
        adapter: RHttpAdapter(),
      )
      ..setSendTimeout(timeout.inMilliseconds)
      ..setReceiveTimeout(timeout.inMilliseconds);
  }

  Future<Res<bool>> uploadData() =>
      _runUpload(automatic: false, trigger: 'manual');

  // Retry once without a lifecycle event. Persistent failures stay pending
  // for resume/restart or a new edit, without an endless retry loop.
  Res<bool> _deferComparison(String trigger) {
    if (!_retryScheduled && _timer == null && hasPendingBackup) {
      _retryScheduled = true;
      _timer = Timer(
        const Duration(minutes: 1), () => flushPending(trigger: 'retry'),
      );
      Log.warning('Full backup', '$trigger: comparison failed, retry pending');
    }
    return const Res(false);
  }

  Future<Res<bool>> _runUpload({
    required bool automatic,
    required String trigger,
  }) async {
    final account = _account;
    final generation = _restoreGeneration;
    if (SyncService.restoringBackup) return const Res(false);
    while (_active != null) {
      // Pause and detach can arrive together. Share this attempt, including
      // a failure, unless an edit needs a comparison of its own.
      final covered = automatic && _activeRevision == _revision;
      await _active!.future;
      if (covered) return const Res(false);
    }
    if (generation != _restoreGeneration ||
        account != _account ||
        SyncService.restoringBackup ||
        (automatic && !hasPendingBackup)) {
      return const Res(false);
    }
    _active = Completer<void>();
    _cancelTimer();
    final revision = _revision;
    _activeRevision = revision;
    var failed = false;
    try {
      var config = _validateConfig();
      if (config == null) {
        _lastError = 'Invalid WebDAV configuration';
        return const Res.error('Invalid WebDAV configuration');
      }
      if (config.isEmpty) {
        return const Res(false);
      }
      if (account == null) return const Res(false);
      final source = _source;
      String? digest;
      var sameLegacyBackup = false;
      // Real manual uploads only need the final snapshot fingerprint.
      if (automatic || _upload != null) {
        try {
          final saved = appdata.implicitData[_lastKey];
          if (automatic && _fingerprint == backupFingerprint &&
              saved is Map && saved['format'] == null &&
              _lastDigest(account) != null) {
            // Upgrade only a proven match. Never rebaseline an offline edit.
            sameLegacyBackup =
                await backupFingerprint(legacy: true) == _lastDigest(account);
          }
          digest = await _fingerprint();
        } catch (_) {
          // Recheck the account and restore generation before retrying.
        }
      }
      if (generation != _restoreGeneration ||
          account != _account ||
          SyncService.restoringBackup ||
          (automatic && !hasPendingBackup)) {
        return const Res(false);
      }
      if (automatic && digest == null) return _deferComparison(trigger);
      if (automatic && sameLegacyBackup) {
        // A notification during migration invalidates the comparison pair.
        // Let the next window compare again against the original baseline.
        if (revision != _revision) return const Res(false);
        _remember(account, digest!);
      }
      bool unchanged(String? value) {
        if (!automatic || value != _lastDigest(account)) return false;
        if (_revision == revision) {
          appdata.implicitData.remove(_pendingKey);
          _saveState();
        }
        return true;
      }

      if (unchanged(digest)) {
        return const Res(false);
      }

      _isUploading = true;
      _lastError = null;
      notifyListeners();
      void logUpload() {
        final reason = !automatic
            ? 'manual request'
            : '$trigger, $source, ${_lastDigest(account) == null ? "no baseline" : "content changed"}';
        Log.info('Full backup', 'Uploading: $reason');
      }

      final Res<bool> result;
      if (_upload != null) {
        logUpload();
        result = await _upload();
      } else {
        result = await _send(
          config, automatic, generation, account, logUpload,
          (snapshot) {
            digest = snapshot;
            if (automatic && snapshot == null) {
              _deferComparison(trigger);
              return false;
            }
            return !unchanged(snapshot);
          },
        );
      }
      failed = !result.success;
      if (result.success &&
          result.data &&
          _account == account &&
          generation == _restoreGeneration) {
        _recordSuccess(account);
        if (digest case final String value) {
          _remember(account, value);
        } else {
          appdata.implicitData.remove(_lastKey);
        }
        if (_revision == revision) appdata.implicitData.remove(_pendingKey);
        _saveState();
      }
      return result;
    } catch (e, s) {
      failed = true;
      Log.error("Upload Data", e, s);
      _lastError = e.toString();
      return Res.error(e.toString());
    } finally {
      final retry = failed && _resumedDuringUpload &&
          revision == _revision && generation == _restoreGeneration &&
          account == _account;
      _resumedDuringUpload = false;
      _activeRevision = null;
      _active!.complete();
      _active = null;
      if (_isUploading || _lastError != null) {
        _isUploading = false;
        notifyListeners();
      }
      if (retry && hasPendingBackup && _timer == null) {
        unawaited(flushPending(trigger: 'resume after failure'));
      }
    }
  }

  Future<Res<bool>> _send(
    List<String> config,
    bool automatic,
    int generation,
    String account,
    VoidCallback logUpload,
    bool Function(String?) shouldSend,
  ) async {
    final client = _testClient ?? _backupClient(config);
    final version = (appdata.settings['dataVersion'] as int) + 1;
    bool valid() =>
        generation == _restoreGeneration &&
        !SyncService.restoringBackup &&
        account == _account &&
        config[2] == _validateConfig()?[2] &&
        (!automatic || hasPendingBackup);

    String? snapshot;
    final sent = await exportAppData((data) async {
      if (!valid() || !shouldSend(snapshot)) return false;
      final bytes = await data.readAsBytes();
      // Reserve a version only for a snapshot that passed both comparisons.
      final reserved = await appdata.withDataWriteLock(() async {
        if (!valid() || appdata.settings['dataVersion'] != version - 1) {
          return false;
        }
        appdata.settings['dataVersion'] = version;
        await appdata.persistCurrentSettings();
        return true;
      });
      if (!reserved || !valid()) return false;
      final backup = WebDavBackupFile.create(version);
      logUpload();
      await backup.upload(
        client,
        bytes,
        scope: account,
        pendingTemps: _pendingTempsFor(account),
        onTempStarted: (temporary) => _recordTempStarted(account, temporary),
        onTempCleared: (temporary) => _recordTempCleared(account, temporary),
      );
      return true;
    }, backupVersion: version, onSnapshot: (value) => snapshot = value);
    if (!sent) return const Res(false);
    Log.info("Upload Data", "Data uploaded successfully");
    return const Res(true);
  }

  Future<List<BackupChoice>> listBackups() async {
    final config = _validateConfig();
    final account = _account;
    if (config == null || account == null) throw 'Invalid WebDAV configuration';
    final client = _testClient ?? _backupClient(config);
    final files = await WebDavBackupFile.list(client);
    if (_account != account) throw 'WebDAV account changed'.tl;
    return [for (final file in files.reversed) BackupChoice._(account, file)];
  }

  Future<void> deleteBackup(BackupChoice selected) async {
    final config = _validateConfig();
    final account = _account;
    if (config == null || account == null) throw 'Invalid WebDAV configuration';
    if (selected._account != account) throw 'WebDAV account changed'.tl;
    final client = _testClient ?? _backupClient(config);
    await client.remove(selected.file.name);
  }

  Future<Res<bool>> downloadData({
    bool allowOlder = false,
    BackupChoice? selected,
  }) async {
    final account = _account;
    if (SyncService.restoringBackup) return const Res(false);
    while (_active != null) {
      await _active!.future;
    }
    if (account != _account || (selected != null && selected._account != account) || SyncService.restoringBackup) {
      return const Res(false);
    }
    _active = Completer<void>();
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
      final client = _backupClient(config);

      try {
        final files = await WebDavBackupFile.list(client);
        if (files.isEmpty) throw 'No data file found';
        final backup = selected == null ? files.last : files.where(selected.matches).firstOrNull;
        if (backup == null) throw 'Backup changed. Refresh the list.'.tl;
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
          if (account != _account || (selected != null && backup.size != null && localFile.lengthSync() != backup.size)) {
            throw 'Backup changed. Refresh the list.'.tl;
          }
          final applied = await importAppData(
            localFile,
            checkVersion: !allowOlder,
            backupVersion: version,
          );
          if (applied && account != null && account == _account) {
            _recordSuccess(account);
            _saveState();
            Log.info('Data Sync', 'Data downloaded successfully');
          }
          return Res(applied);
        });
      } catch (e, s) {
        Log.error("Data Sync", e, s);
        _lastError = e.toString();
        return Res.error(e.toString());
      }
    } finally {
      _active!.complete();
      _active = null;
      _isDownloading = false;
      notifyListeners();
    }
  }
}

class BackupChoice {
  const BackupChoice._(this._account, this.file);
  final String _account;
  final WebDavBackupFile file;

  bool matches(WebDavBackupFile current) =>
      file.name == current.name && file.size == current.size &&
      file.modified == current.modified;
}
