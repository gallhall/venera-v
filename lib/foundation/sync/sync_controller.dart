/// The app's handle on the two-way sync (docs/sync/spec.md §9.2): whether
/// it is on, the button's state, and 立即同步. The full backup (DataSync)
/// is separate and has its own switch (§2).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart' show Dio;
import 'package:flutter/foundation.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/app_dio.dart' show RHttpAdapter;

import 'engine/sync_engine.dart';
import 'engine/remote_book_codec.dart';
import 'remote/dav.dart';
import 'remote/remote_files.dart';
import 'remote/remote_store.dart';
import 'source_vault/app_local.dart';
import 'source_vault/crypto.dart';
import 'source_vault/vault.dart';
import 'sync_actions.dart';
import 'sync_service.dart';
import 'sync_store.dart';

/// The button's state (§9.2).
enum SyncUiState { idle, running, done, partial, needsAttention, failed }

/// Runs a sync for the controller; the app's runs [SyncService]'s engine.
typedef SyncRunner =
    Future<SyncReport> Function(
      CancelToken cancel,
      void Function(SyncStage) onStage,
    );

typedef SyncDevice = ({
  String id,
  String name,
  int generation,
  bool local,
  bool retired,
  bool archived,
  bool isolated,
});

class SyncController with ChangeNotifier {
  SyncController._();

  /// A controller with its own runner and store, for tests.
  @visibleForTesting
  SyncController.forTest({
    SyncRunner? runner,
    SyncStore? store,
    bool enabled = true,
    DateTime Function()? now,
  }) : _runner = runner,
       _store = store,
       _enabledForTest = enabled {
    if (now != null) _now = now;
  }

  static SyncController? _instance;

  factory SyncController() => _instance ??= SyncController._();

  @visibleForTesting
  static set instance(SyncController? c) => _instance = c;

  SyncRunner? _runner;
  DateTime Function() _now = DateTime.now;
  SyncStore? _store;
  bool? _enabledForTest;
  VaultKey? _sourceKey;
  String? _unlockedProfile;
  List<VaultChoice> _sourceChoices = const [];

  List<VaultChoice> get sourceChoices =>
      sourceSyncUnlocked ? _sourceChoices : const [];

  String? get _profile {
    final config = appdata.settings['webdav'];
    if (config is! List ||
        config.length != 3 ||
        config.any((e) => e is! String)) {
      return null;
    }
    return sha256
        .convert(utf8.encode(jsonEncode(config.take(2).toList())))
        .toString();
  }

  bool get sourceSyncEnabled =>
      _profile != null &&
      appdata.implicitData['webdavSourceSync'] == _profile;

  bool get sourceSyncUnlocked =>
      _sourceKey != null && _unlockedProfile == _profile;

  void unlockSourceSync(String passphrase) {
    final profile = _profile;
    if (running || !enabled || profile == null) return;
    _sourceKey = VaultKey.fromPassphrase(passphrase);
    _sourceChoices = const [];
    _unlockedProfile = profile;
    appdata.implicitData['webdavSourceSync'] = profile;
    appdata.writeImplicitData();
    notifyListeners();
  }

  void disableSourceSync() {
    if (running) return;
    _sourceKey = null;
    _sourceChoices = const [];
    _unlockedProfile = null;
    appdata.implicitData.remove('webdavSourceSync');
    appdata.writeImplicitData();
    notifyListeners();
  }

  /// Two-way sync is on (and a WebDAV account is set).
  bool get enabled {
    if (_enabledForTest != null) return _enabledForTest!;
    var config = appdata.settings['webdav'];
    return appdata.implicitData['webdavSync'] == true &&
        config is List &&
        config.whereType<String>().length == 3;
  }

  SyncStore? get store => _store ?? SyncService.store;

  // Device-only preferences. Never reuse consent or a success time for
  // another WebDAV server or user, or enable automatic full backups here.
  bool get automatic {
    final profile = _profile;
    return enabled && profile != null &&
        appdata.implicitData['automaticTwoWaySync'] == profile;
  }

  DateTime? get lastSuccess {
    final saved = appdata.implicitData['lastTwoWaySync'];
    if (saved is! Map || saved['profile'] != _profile) return null;
    final time = saved['time'];
    return time is String ? DateTime.tryParse(time)?.toLocal() : null;
  }

  void _savePreferences() {
    if (_enabledForTest == null) appdata.writeImplicitData();
  }

  Future<void> setAutomatic(bool value) async {
    if (value && (!enabled || _profile == null)) return;
    if (value) {
      appdata.implicitData['automaticTwoWaySync'] = _profile;
    } else {
      appdata.implicitData.remove('automaticTwoWaySync');
    }
    _savePreferences();
    _updateTimer();
    notifyListeners();
    if (value) await syncAutomatically(SyncTrigger.resume);
  }

  DateTime? _lastAttempt;
  Timer? _timer;
  bool _foreground = false;

  void setForeground(bool active) {
    if (_foreground == active) return;
    _foreground = active;
    _updateTimer();
    if (active) unawaited(syncAutomatically(SyncTrigger.resume));
  }

  void _updateTimer() {
    _timer?.cancel();
    _timer = null;
    if (_foreground && automatic) {
      _timer = Timer.periodic(const Duration(minutes: 10), (_) {
        unawaited(syncAutomatically(SyncTrigger.timer));
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// The server and username identify an account. Password rotation does
  /// not invalidate its report, automatic sync consent or cooldown.
  void setConnection(List<String> config) {
    final previous = _profile;
    appdata.settings['webdav'] = config;
    if (previous == _profile) return;
    _sourceKey = null;
    _unlockedProfile = null;
    _sourceChoices = const [];
    appdata.implicitData.remove('automaticTwoWaySync');
    appdata.implicitData.remove('lastTwoWaySync');
    _updateTimer();
    _lastAttempt = null;
    _report = null;
    if (!running) _state = SyncUiState.idle;
    notifyListeners();
  }

  Future<void> syncAutomatically(SyncTrigger trigger) async {
    if (!automatic || running || SyncService.restoringBackup) return;
    final last = _lastAttempt;
    if (last != null &&
        _now().difference(last).abs() < const Duration(minutes: 1)) {
      return;
    }
    await syncNow(trigger: trigger);
  }

  bool get identityIsolated {
    final s = store;
    return s != null && !s.readOnly && s.identityIsolated;
  }

  List<SyncDevice> get devices {
    final s = store;
    if (s == null || s.readOnly) return [];
    final book = loadRemoteBook(s);
    final state = s.load();
    final retired = {for (final r in state.retired) r.device};
    final archived = s.archivedDevices();
    final ids = {...book.devices, ...book.peers.keys, ...retired}
      ..remove(book.deviceId);
    return [
      for (final id in [book.deviceId, ...(ids.toList()..sort())])
        (
          id: id,
          name: book.names[id] ?? '',
          generation: id == book.deviceId
              ? book.confirmed?.generation ?? 0
              : book.peers[id]?.generation ?? 0,
          local: id == book.deviceId,
          retired: retired.contains(id),
          archived: archived.contains(id),
          isolated: state.causality.taintStart(id) != null,
        ),
    ];
  }

  void setDeviceArchived(String device, bool archived) {
    final s = store;
    if (running || s == null || s.readOnly) return;
    s.setDeviceArchived(device, archived);
    notifyListeners();
  }

  SyncUiState _state = SyncUiState.idle;
  SyncUiState get state => _state;

  SyncStage? _stage;
  SyncStage? get stage => _stage;

  SyncReport? _report;
  SyncReport? get lastReport => _report;

  CancelToken? _cancel;

  bool get running => _state == SyncUiState.running;

  /// Cancelling is possible except while stage 6 writes (§9.2).
  bool get canCancel =>
      running && _stage != SyncStage.apply && !(_cancel?.cancelled ?? true);

  /// Turns two-way sync on: creates `sync.db`; the next sync joins (§7.1).
  void enable() {
    SyncService.enable();
    appdata.implicitData['webdavSync'] = true;
    appdata.writeImplicitData();
    notifyListeners();
  }

  /// Turns it off; `sync.db` stays, so turning it on again goes on.
  /// A sync still running is cancelled (or, in stage 6, finishes) and
  /// keeps being tracked, so turning sync on again cannot start a second
  /// one beside it.
  void disable() {
    appdata.implicitData.remove('automaticTwoWaySync');
    appdata.implicitData['webdavSync'] = false;
    _updateTimer();
    appdata.writeImplicitData();
    _sourceKey = null;
    _unlockedProfile = null;
    _sourceChoices = const [];
    if (running) {
      _cancel?.cancel();
    } else {
      _state = SyncUiState.idle;
    }
    notifyListeners();
  }

  /// 立即同步. While a sync runs, returns that one.
  Future<SyncReport?> syncNow({
    SyncTrigger trigger = SyncTrigger.manual,
    bool rescueIdentity = false,
    String? retireDevice,
    ScriptApproval? approveSourceScript,
    VaultChoice? sourceChoice,
  }) async {
    if (!enabled) return null;
    if (running) return null;
    final profile = _profile;
    _lastAttempt = _now();
    var cancel = _cancel = CancelToken();
    _state = SyncUiState.running;
    _stage = null;
    notifyListeners();
    var watch = Stopwatch()..start();
    Log.info('Sync', 'sync started');
    SyncReport report;
    try {
      void onStage(SyncStage s) {
        _stage = s;
        Log.info('Sync', 'stage ${s.name}');
        notifyListeners();
      }

      final runner = _runner;
      report = runner != null
          ? await runner(cancel, onStage)
          : await _runApp(
              cancel,
              onStage,
              trigger: trigger,
              rescueIdentity: rescueIdentity,
              retireDevice: retireDevice,
              approveSourceScript: approveSourceScript,
              sourceChoice: sourceChoice,
            );
    } catch (e, st) {
      Log.error('Sync', 'sync failed: $e', st);
      report = SyncReport(SyncOutcome.failed, reason: '$e', error: e);
    }
    // One line per sync: what happened, for the log and bug reports.
    Log.info(
      'Sync',
      'sync ended in ${watch.elapsedMilliseconds} ms: $report'
          '${report.error == null ? '' : ' (${report.error.runtimeType})'}'
          ', published ${report.published}'
          ', new suspects ${report.newSuspects.length}',
    );
    _stage = null;
    if (profile == _profile && enabled) {
      _finish(report);
      if (report.outcome == SyncOutcome.done && profile != null) {
        appdata.implicitData['lastTwoWaySync'] = {
          'profile': profile,
          'time': _now().toUtc().toIso8601String(),
        };
        _savePreferences();
      }
    } else {
      _report = null;
      _state = SyncUiState.idle;
    }
    _pruneArchive();
    notifyListeners();
    return report;
  }

  void _finish(SyncReport report) {
    _report = report;
    _state = switch (report.outcome) {
      SyncOutcome.done => SyncUiState.done,
      SyncOutcome.partial => SyncUiState.partial,
      SyncOutcome.needsAttention => SyncUiState.needsAttention,
      SyncOutcome.failed => SyncUiState.failed,
      SyncOutcome.cancelled => SyncUiState.idle,
    };
  }

  /// Shows [report] as if a sync had just ended, for tests.
  @visibleForTesting
  void debugReport(SyncReport report) {
    _finish(report);
    notifyListeners();
  }

  void cancel() {
    if (!canCancel) return;
    _cancel?.cancel();
    notifyListeners();
  }

  /// The 同步存档 retention in days (§10), only for resolved entries.
  int get archiveDays =>
      (appdata.implicitData['syncArchiveDays'] as int?) ?? defaultArchiveDays;

  set archiveDays(int days) {
    appdata.implicitData['syncArchiveDays'] = days;
    appdata.writeImplicitData();
    _pruneArchive();
    notifyListeners();
  }

  void _pruneArchive() {
    var s = store;
    if (s == null || s.readOnly) return;
    try {
      pruneArchive(s, archiveDays, now: DateTime.now().millisecondsSinceEpoch);
    } catch (e) {
      Log.error('Sync', 'pruning the archive failed: $e');
    }
  }

  /// Something on the sync pages changed `sync.db`.
  void changed() {
    if (!running &&
        _report?.reason == 'suspected deletions wait for confirmation' &&
        store?.suspects().isEmpty == true) {
      _report = null;
      _state = SyncUiState.idle;
    }
    notifyListeners();
  }

  Future<SyncReport> _runApp(
    CancelToken cancel,
    void Function(SyncStage) onStage, {
    required SyncTrigger trigger,
    required bool rescueIdentity,
    required String? retireDevice,
    required ScriptApproval? approveSourceScript,
    required VaultChoice? sourceChoice,
  }) async {
    var config = (appdata.settings['webdav'] as List).cast<String>();
    var dio = Dio()..httpClientAdapter = RHttpAdapter();
    final dav = DavClient(
      HttpDavTransport(dio, user: config[1], password: config[2]),
      Uri.parse(config[0]),
      isCancelled: cancel.check,
    );

    try {
      final sourceIssue =
          sourceSyncEnabled && !rescueIdentity && retireDevice == null
          ? await _runSourceSync(
              dav,
              cancel,
              onStage,
              approveSourceScript,
              sourceChoice,
            )
          : null;
      var engine = SyncService.engine((_) => RemoteStore(dav));
      void listener() {
        var s = engine.stage.value;
        if (s != null) onStage(s);
      }

      engine.stage.addListener(listener);
      try {
        final report = await engine.run(
          trigger,
          cancel: cancel,
          rescueIdentity: rescueIdentity,
          retireDevice: retireDevice,
        );
        report.sourceVaultIssue = sourceIssue;
        if (report.outcome == SyncOutcome.done && sourceIssue != null) {
          report.outcome = SyncOutcome.partial;
        }
        return report;
      } finally {
        engine.stage.removeListener(listener);
      }
    } finally {
      dio.close();
    }
  }

  Future<VaultIssue?> _runSourceSync(
    DavClient dav,
    CancelToken cancel,
    void Function(SyncStage) onStage,
    ScriptApproval? approveSourceScript,
    VaultChoice? sourceChoice,
  ) async {
    final key = _sourceKey;
    if (!sourceSyncUnlocked || key == null) return VaultIssue.locked;
    final local = AppVaultLocal();
    try {
      return await SyncService.withSourceSync(() async {
        final file = '${App.dataPath}/source-sync-${_profile!}.db';
        final store = SourceVault.openStore(file);
        try {
          final issue =
              await SourceVault(
                store,
                local,
                RemoteStore(
                  VaultDav(dav, key),
                  stateLimits: vaultStateLimits,
                  publishLimits: vaultPublishLimits,
                  listingLimits: const ListingLimits(devices: 20),
                ),
                deviceName: Platform.operatingSystem,
              ).run(
                cancel,
                keyIdentity: key.keyId,
                approveScript:
                    approveSourceScript ??
                    (source, version, digest) async => false,
                onStage: onStage,
                choice: sourceChoice,
              );
          store.pruneArchive(
            DateTime.now()
                .subtract(Duration(days: archiveDays))
                .millisecondsSinceEpoch,
          );
          _sourceChoices = List.unmodifiable(
            vaultChoices(store, markCurrent: issue != VaultIssue.changed),
          );
          return issue;
        } finally {
          store.dispose();
        }
      });
    } on SyncCancelled {
      return VaultIssue.interrupted;
    } on VaultAuthentication {
      return VaultIssue.authentication;
    } on VaultFailure catch (e) {
      return e.issue;
    } on PublishTooLarge {
      return VaultIssue.tooLarge;
    } on DavException catch (e) {
      return e.kind == DavErrorKind.protocol && e.message == 'file is too large'
          ? VaultIssue.tooLarge
          : VaultIssue.interrupted;
    } on FileSystemException {
      return VaultIssue.changed;
    } catch (e) {
      // Source files and data can contain secrets even in exception messages.
      Log.warning('Sync', 'encrypted source sync stopped (${e.runtimeType})');
      return VaultIssue.invalid;
    } finally {
      local.notifyAppliedSources();
    }
  }
}

/// The sizes a too-large state reported (§9.2 "同步数据过大").
PublishTooLarge? tooLargeOf(SyncReport? r) =>
    r?.error is PublishTooLarge ? r!.error as PublishTooLarge : null;
