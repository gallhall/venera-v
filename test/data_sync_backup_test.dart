import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:venera/foundation/watch_later.dart';
import 'package:venera/foundation/webdav_account.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_source/source_installation.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/foundation/sync/sync_controller.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/translations.dart';

/// The 完整备份 on WebDAV: only the user restores it, and only automatic
/// backup uploads it on its own.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late int uploads;
  late int downloads;

  var content = 'initial';
  DataSync fake() => DataSync.forTest(
    fingerprint: () async => content,
    upload: () async {
      uploads++;
      return const Res(true);
    },
    download: () async {
      downloads++;
      return const Res(true);
    },
  );

  setUpAll(() async {
    var dir = await Directory.systemTemp.createTemp('venera_backup');
    App.dataPath = dir.path;
    App.cachePath = '${dir.path}/cache';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => dir.path,
        );
    await appdata.init();
    await AppTranslation.init();
  });

  setUp(() {
    uploads = 0;
    downloads = 0;
    appdata.settings['webdav'] = ['https://dav.invalid/', 'user', 'pass'];
    appdata.implicitData['webdavAutoSync'] = false;
    appdata.settings['language'] = 'en-US';
    content = 'initial';
    appdata.implicitData.remove('pendingFullBackup');
    appdata.implicitData.remove('fullBackupFingerprint');
    DataSync.instance = fake();
  });

  tearDown(() {
    DataSync.instance?.dispose();
    DataSync.instance = null;
  });

  group('WebDAV account upgrade', () {
    late Map<String, dynamic> original;
    setUp(() {
      original = appdata.implicitData;
      appdata.implicitData = {};
    });
    tearDown(() => appdata.implicitData = original);
    test('normalization keeps other accounts and query values isolated', () {
      final account = webDavAccount(['https://dav.invalid', 'user', 'pw']);
      expect(webDavAccount(['https://dav.invalid///', 'user', 'new']), account);
      expect(webDavAccount(['https://dav.invalid', 'other', 'pw']), isNot(account));
      expect(
        webDavAccount(['https://dav.invalid?base=a/', 'user', 'pw']),
        isNot(webDavAccount(['https://dav.invalid?base=a', 'user', 'pw'])),
      );
      final state = <String, dynamic>{'pendingFullBackup': 'other'};
      expect(migrateWebDavAccount(appdata.settings['webdav'], state), isFalse);
      expect(state['pendingFullBackup'], 'other');
      expect(webDavAccount([]), isNull);
      expect(webDavAccount(['bad', null, 1]), isNull);
    });

    test('upgrade from 3.6.6 retries a pending backup', () async {
      final old = sha256
          .convert(utf8.encode(jsonEncode(['https://dav.invalid/', 'user'])))
          .toString();
      appdata.implicitData['webdavAutoSync'] = true;
      appdata.implicitData['pendingFullBackup'] = old;
      appdata.implicitData['fullBackupFingerprint'] = {
        'account': old,
        'digest': 'previous',
      };
      appdata.implicitData['lastFullBackupSuccess'] = {
        'account': old,
        'time': 123,
      };
      appdata.implicitData['pendingWebdavTempUploads'] = {
        old: ['20806-5031.venera.0ac0953558c7.uploading'],
      };
      final s = DataSync.instance!;
      final state = appdata.implicitData;
      final key = s.accountScopeForTest!;
      state['pendingWebdavTempUploads'][key] = [
        '20806-5032.venera.111111111111.uploading',
      ];
      state['pendingWebdavTempUploads']['other'] = ['unrelated'];
      expect(migrateWebDavAccount(appdata.settings['webdav'], state), isTrue);
      expect(migrateWebDavAccount(appdata.settings['webdav'], state), isFalse);
      expect(s.hasPendingBackup, isTrue);
      expect(s.lastSuccess?.millisecondsSinceEpoch, 123);
      expect(s.pendingTempsForTest(key), hasLength(2));
      expect(state['pendingWebdavTempUploads']['other'], ['unrelated']);
      expect(state['pendingWebdavTempUploads'].containsKey(old), isFalse);
      expect(state['fullBackupFingerprint']['account'], key);
      s.resume();
      await Future<void>.delayed(Duration.zero);
      expect(uploads, 1);
    });
    test('two-way sync retains automatic mode on slash edit', () {
      final c = SyncController.forTest(enabled: true);
      final old = sha256
          .convert(utf8.encode(jsonEncode(['https://dav.invalid/', 'user'])))
          .toString();
      appdata.implicitData['automaticTwoWaySync'] = old;
      final state = appdata.implicitData;
      state['webdavSourceSync'] = old;
      state['lastTwoWaySync'] = {
        'profile': old,
        'time': '2026-01-01T00:00:00Z',
      };
      migrateWebDavAccount(appdata.settings['webdav'], state);
      expect(c.automatic, isTrue);
      c.setConnection(['https://dav.invalid', 'user', 'pass']);
      expect(c.automatic, isTrue);
      expect(c.sourceSyncEnabled, isTrue);
      expect(c.lastSuccess, isNotNull);
      c.setConnection(['https://dav.invalid/other', 'user', 'pass']);
      expect(c.automatic, isFalse);
      expect(c.sourceSyncEnabled, isFalse);
      c.dispose();
    });
  });

  testWidgets('WebDAV masks the password and keeps edits when toggled', (
    tester,
  ) async {
    SyncController.instance = SyncController.forTest();
    addTearDown(() => SyncController.instance = null);
    await tester.pumpWidget(const MaterialApp(home: WebdavSettings()));
    final field = find.byType(TextField).at(2);
    expect(tester.widget<TextField>(field).obscureText, isTrue);
    await tester.enterText(field, 'edited');
    final controller = tester.widget<TextField>(field).controller!;
    controller.selection = const TextSelection.collapsed(offset: 2);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).obscureText, isFalse);
    expect(controller.selection.baseOffset, 2);
    await tester.tap(find.byTooltip('Hide password'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).obscureText, isTrue);
    expect(tester.widget<TextField>(field).controller!.text, 'edited');
    expect((appdata.settings['webdav'] as List).last, 'pass');
    expect((uploads, downloads), (0, 0));
  });

  test('checking source updates at startup does not upload a backup', () async {
    appdata.implicitData['webdavAutoSync'] = true;

    expect(await SourceInstallation.checkUpdates(), 0);

    expect(uploads, 0);
  });

  test('saving settings uploads nothing with automatic backup off', () async {
    await appdata.saveData();
    expect(uploads, 0);
  });

  test('saving settings queues a backup with automatic backup on', () async {
    await appdata.saveData(false);
    appdata.settings['language'] = 'zh-CN';
    appdata.implicitData['webdavAutoSync'] = true;
    await appdata.saveData();
    expect(uploads, 0);
    expect(DataSync().hasPendingBackup, isTrue);
    await DataSync().flushPending();
    expect(uploads, 1);
  });

  test('identical saves and sync reloads do not queue a backup', () async {
    await appdata.saveData(false);
    appdata.implicitData['webdavAutoSync'] = true;
    await appdata.saveData();
    expect(DataSync().hasPendingBackup, isFalse);
    WatchLater().reload();
    expect(DataSync().hasPendingBackup, isFalse);
  });

  test('a queued no-op save cannot promote a later silent write', () async {
    await appdata.saveData(false);
    appdata.implicitData['webdavAutoSync'] = true;
    final lock = Completer<void>();
    final held = appdata.withDataWriteLock(() => lock.future);
    final unchanged = appdata.saveData();
    appdata.settings['language'] = 'zh-CN';
    final silent = appdata.saveData(false);
    lock.complete();
    await Future.wait([held, unchanged, silent]);
    await DataSync().flushPending();
    expect(uploads, 0);
  });

  test('a queued background save cannot swallow a later edit', () async {
    await appdata.saveData(false);
    appdata.implicitData['webdavAutoSync'] = true;
    final lock = Completer<void>();
    final held = appdata.withDataWriteLock(() => lock.future);
    final background = appdata.saveData(false);
    appdata.settings['language'] = 'zh-CN';
    final edit = appdata.saveData();
    lock.complete();
    await Future.wait([held, background, edit]);
    expect(DataSync().hasPendingBackup, isTrue);
    await DataSync().flushPending();
    expect(uploads, 1);
  });

  testWidgets('comparison retries once and keeps a persistent failure pending', (tester) async {
    appdata.implicitData['webdavAutoSync'] = true;
    DataSync.instance!.dispose();
    var attempts = 0;
    final sync = DataSync.instance = DataSync.forTest(
      fingerprint: () async {
        attempts++;
        throw StateError('busy');
      },
      upload: () async {
        uploads++;
        return const Res(true);
      },
      download: () async => const Res(false),
    );
    sync.onDataChanged();
    await tester.pump(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 2));
    expect(attempts, 2);
    expect(uploads, 0);
    expect(sync.hasPendingBackup, isTrue);
  });

  test('failed comparison defers automatic uploads but allows manual', () async {
    appdata.implicitData['webdavAutoSync'] = true;
    DataSync.instance!.dispose();
    var fail = true;
    final sync = DataSync.instance = DataSync.forTest(
      fingerprint: () async => fail ? throw StateError('busy') : content,
      upload: () async {
        uploads++;
        return const Res(true);
      },
      download: () async => const Res(false),
    );
    sync.onDataChanged();
    await sync.flushPending();
    expect(uploads, 0);
    expect(sync.hasPendingBackup, isTrue);
    fail = false;
    await sync.flushPending();
    expect(uploads, 1);
    fail = true;
    await sync.uploadData();
    expect(uploads, 2);
  });

  test('resume during a failing upload retries only once after completion', () async {
    appdata.implicitData['webdavAutoSync'] = true;
    DataSync.instance!.dispose();
    final first = Completer<Res<bool>>();
    final sync = DataSync.instance = DataSync.forTest(
      fingerprint: () async => content,
      upload: () async => ++uploads == 1 ? await first.future : const Res(true),
      download: () async => const Res(false),
    );
    sync.onDataChanged();
    final paused = sync.flushPending(trigger: 'paused');
    await pumpEventQueue();
    sync.resume();
    sync.resume();
    expect(uploads, 1);
    first.complete(const Res.error('offline'));
    await paused;
    await pumpEventQueue();
    expect(uploads, 2);
    expect(sync.hasPendingBackup, isFalse);
  });

  test('pause and detach share a failed attempt until resume', () async {
    appdata.implicitData['webdavAutoSync'] = true;
    DataSync.instance!.dispose();
    final sync = DataSync.instance = DataSync.forTest(
      fingerprint: () async => content,
      upload: () async => ++uploads == 1 ? const Res.error('offline') : const Res(true),
      download: () async => const Res(false),
    );
    sync.onDataChanged();
    await Future.wait([
      sync.flushPending(trigger: 'paused'),
      sync.flushPending(trigger: 'detached'),
    ]);
    expect(uploads, 1);
    expect(sync.hasPendingBackup, isTrue);
    sync.resume();
    await pumpEventQueue();
    expect(uploads, 2);
    expect(sync.hasPendingBackup, isFalse);
  });

  test('notification during comparison does not duplicate a snapshot', () async {
    appdata.implicitData['webdavAutoSync'] = true;
    final sync = DataSync()..onDataChanged();
    final first = sync.flushPending();
    sync.onDataChanged();
    await first;
    await sync.flushPending();
    expect(uploads, 1);
    expect(sync.hasPendingBackup, isFalse);
  });

  test('saveData(false) never uploads', () async {
    appdata.implicitData['webdavAutoSync'] = true;
    await appdata.saveData(false);
    expect(uploads, 0);
  });

  test('without an account nothing uploads, switch on or not', () async {
    appdata.settings['webdav'] = [];
    appdata.implicitData['webdavAutoSync'] = true;
    DataSync().onDataChanged();
    await appdata.saveData();
    expect(uploads, 0);
    expect(DataSync().isConfigured, isFalse);
    expect(DataSync().isEnabled, isFalse);
  });

  testWidgets('a data change uploads only with automatic backup on', (
    tester,
  ) async {
    DataSync().onDataChanged();
    expect(uploads, 0);
    appdata.implicitData['webdavAutoSync'] = true;
    DataSync().onDataChanged();
    expect(uploads, 0);
    await tester.pump(const Duration(seconds: 60));
    expect(uploads, 1);
  });

  testWidgets(
    'continuous edits share a 60s deadline, unchanged content is skipped',
    (tester) async {
      appdata.implicitData['webdavAutoSync'] = true;
      final sync = DataSync()..resume();
      await tester.pump();
      sync.onDataChanged();
      await tester.pump(const Duration(seconds: 60));
      expect(uploads, 0);
      content = 'changed';
      sync.onDataChanged();
      await tester.pump(const Duration(seconds: 59));
      content = 'changed again';
      sync.onDataChanged();
      expect(uploads, 0);
      await tester.pump(const Duration(seconds: 1));
      expect(uploads, 1);
      expect(sync.hasPendingBackup, isFalse);
      sync.onDataChanged();
      await tester.pump(const Duration(seconds: 60));
      expect(uploads, 1);
      expect(sync.hasPendingBackup, isFalse);
    },
  );

  testWidgets('manual upload runs now and consumes the pending change', (
    tester,
  ) async {
    appdata.implicitData['webdavAutoSync'] = true;
    final sync = DataSync()..onDataChanged();
    await sync.backup();
    expect(uploads, 1);
    await tester.pump(const Duration(minutes: 2));
    expect(uploads, 1);
    await sync.uploadData();
    expect(uploads, 2);
  });

  testWidgets(
    'turning backup off, account changes and restores cancel the batch',
    (tester) async {
      appdata.implicitData['webdavAutoSync'] = true;
      final sync = DataSync()..onDataChanged();
      appdata.implicitData['webdavAutoSync'] = false;
      sync.configurationChanged();
      appdata.implicitData['webdavAutoSync'] = true;
      await tester.pump(const Duration(minutes: 1));
      expect(uploads, 0);
      sync.onDataChanged();
      appdata.settings['webdav'] = ['https://dav.invalid/', 'other', 'pass'];
      sync.configurationChanged();
      await tester.pump(const Duration(minutes: 1));
      expect(sync.hasPendingBackup, isFalse);
      sync.onDataChanged();
      sync.resetAfterRestore();
      await tester.pump(const Duration(minutes: 1));
      expect(uploads, 0);
    },
  );

  testWidgets('background flush retries a failed change on the next startup', (
    tester,
  ) async {
    DataSync.instance!.dispose();
    appdata.implicitData['webdavAutoSync'] = true;
    final failed = DataSync.forTest(
      fingerprint: () async => content,
      upload: () async => const Res.error('offline'),
      download: () async => const Res(false),
    );
    failed.onDataChanged();
    await failed.flushPending();
    expect(failed.hasPendingBackup, isTrue);
    failed.dispose();
    DataSync.instance = fake()..resume();
    await tester.pump();
    expect(uploads, 1);
    expect(DataSync().hasPendingBackup, isFalse);
    DataSync().resume();
    await tester.pump();
    expect(uploads, 1);
  });

  testWidgets('an edit made during upload is backed up in the next window', (
    tester,
  ) async {
    final first = Completer<Res<bool>>();
    appdata.implicitData['webdavAutoSync'] = true;
    DataSync.instance!.dispose();
    final sync = DataSync.instance = DataSync.forTest(
      fingerprint: () async => content,
      upload: () async => ++uploads == 1 ? await first.future : const Res(true),
      download: () async => const Res(false),
    );
    sync.onDataChanged();
    await tester.pump(const Duration(minutes: 1));
    expect(uploads, 1);
    content = 'later';
    sync.onDataChanged();
    first.complete(const Res(true));
    await tester.pump();
    expect(sync.hasPendingBackup, isTrue);
    await tester.pump(const Duration(minutes: 1));
    expect(uploads, 2);
    expect(sync.hasPendingBackup, isFalse);
  });

  test(
    'pending changes survive reloading device-only state from disk',
    () async {
      appdata.implicitData['webdavAutoSync'] = true;
      DataSync.instance!.dispose();
      DataSync persisted() => DataSync.forTest(
        saveState: appdata.writeImplicitData,
        fingerprint: () async => content,
        upload: () async {
          uploads++;
          return const Res(true);
        },
        download: () async => const Res(false),
      );
      final file = File('${App.dataPath}/implicitData.json');
      final first = DataSync.instance = persisted();
      first.onDataChanged();
      await appdata.pendingImplicitWrites;
      first.dispose();
      appdata.implicitData = jsonDecode(await file.readAsString());
      final next = DataSync.instance = persisted();
      expect(next.hasPendingBackup, isTrue);
      next.resume();
      await pumpEventQueue();
      await appdata.pendingImplicitWrites;
      expect(uploads, 1);
      appdata.implicitData = jsonDecode(await file.readAsString());
      expect(next.hasPendingBackup, isFalse);
      next.onDataChanged();
      await next.flushPending();
      await appdata.pendingImplicitWrites;
      expect(uploads, 1);
    },
  );

  testWidgets('background and timer cannot double-send an identical snapshot', (
    tester,
  ) async {
    final first = Completer<Res<bool>>();
    appdata.implicitData['webdavAutoSync'] = true;
    DataSync.instance!.dispose();
    final sync = DataSync.instance = DataSync.forTest(
      fingerprint: () async => content,
      upload: () async {
        uploads++;
        return first.future;
      },
      download: () async => const Res(false),
    );
    sync.onDataChanged();
    await tester.pump(const Duration(minutes: 1));
    sync.onDataChanged();
    final flush = sync.flushPending();
    first.complete(const Res(true));
    await flush;
    expect(uploads, 1);
    expect(sync.hasPendingBackup, isFalse);
  });

  testWidgets(
    'switching accounts during comparison prevents uploading to either',
    (tester) async {
      final comparison = Completer<String>();
      appdata.implicitData['webdavAutoSync'] = true;
      DataSync.instance!.dispose();
      final sync = DataSync.instance = DataSync.forTest(
        fingerprint: () => comparison.future,
        upload: () async {
          uploads++;
          return const Res(true);
        },
        download: () async => const Res(false),
      );
      sync.onDataChanged();
      final flush = sync.flushPending();
      appdata.settings['webdav'] = ['https://other.invalid/', 'user', 'pass'];
      sync.configurationChanged();
      comparison.complete('old');
      await flush;
      expect(uploads, 0);
      expect(sync.hasPendingBackup, isFalse);
    },
  );

  test('an old non-bool switch value counts as off', () async {
    appdata.implicitData['webdavAutoSync'] = 'true';
    DataSync().onDataChanged();
    expect(uploads, 0);
  });

  test('starting up restores nothing, even with automatic backup on', () async {
    appdata.implicitData['webdavAutoSync'] = true;
    DataSync.instance!.dispose();
    DataSync.instance = fake();
    DataSync().resume();
    await pumpEventQueue();
    expect(downloads, 0);
    expect(uploads, 0);
  });

  test('restoring is the user asking for it', () async {
    await DataSync().restore();
    expect(downloads, 1);
    expect(uploads, 0);
  });

  test('manual controls show for any account, automatic backup or not', () {
    expect(DataSync().isConfigured, isTrue);
    expect(DataSync().isEnabled, isFalse);
  });

  testWidgets(
    'WebDAV settings back up and confirm restore with auto backup off',
    (tester) async {
      final controller = SyncController.forTest();
      SyncController.instance = controller;
      addTearDown(() => SyncController.instance = null);
      await tester.pumpWidget(const MaterialApp(home: WebdavSettings()));
      await tester.pumpAndSettle();
      final upload = find.text('Upload Full Backup');
      final restore = find.widgetWithText(
        OutlinedButton,
        'Restore Full Backup',
      );
      expect(upload, findsOneWidget);
      expect(restore, findsOneWidget);

      await tester.ensureVisible(upload);
      await tester.tap(upload);
      await tester.pumpAndSettle();
      expect(uploads, 1);

      await tester.ensureVisible(restore);
      await tester.tap(restore);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Replace the data on this device with the full backup on WebDAV?',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(downloads, 0);
      expect(uploads, 1);

      await tester.tap(restore);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(downloads, 1);
      expect(uploads, 1);
      expect(DataSync().isEnabled, isFalse);
      expect(controller.enabled, isTrue);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    },
  );

  test(
    'follow-updates UI refresh does not upload a backup; real favorite edits do',
    () async {
      await LocalFavoritesManager().init();
      addTearDown(LocalFavoritesManager().close);
      appdata.implicitData['webdavAutoSync'] = true;
      uploads = 0;

      LocalFavoritesManager().notifyChanges();
      expect(uploads, 0);

      expect(DataSync().hasPendingBackup, isFalse);
      LocalFavoritesManager().createFolder('TestFolder');
      expect(DataSync().hasPendingBackup, isTrue);
      await DataSync().flushPending();
      expect(uploads, 1);
    },
  );

  test(
    'JS source init saveData does not upload a backup; runtime changes do',
    () async {
      appdata.implicitData['webdavAutoSync'] = true;
      JsEngine.cacheJsInit(File('assets/init.js').readAsBytesSync());
      await JsEngine().init();
      final sourceFile = File('${App.dataPath}/comic_source/init_fixture.js');
      await sourceFile.parent.create(recursive: true);
      await sourceFile.writeAsString('''
class InitFixture extends ComicSource {
  name = 'InitFixture';
  key = 'init_fixture';
  version = '1.0.0';
  async init() {
    this.saveData('cache_keys', []);
    await Promise.resolve();
    this.saveData('categories_ts', 12345);
    this.deleteData('missing_key');
  }
}
''');
      final source = await ComicSourceParser().parse(
        await sourceFile.readAsString(),
        sourceFile.path,
      );
      ComicSourceManager().replaceSyncedSource(source.key, source);
      addTearDown(
        () => ComicSourceManager().replaceSyncedSource(source.key, null),
      );

      uploads = 0;
      Future<void> waitForSourceSave() async {
        final deadline = Stopwatch()..start();
        while (source.isRunningInit || source.dataSaveInProgress ||
            !source.data.containsKey('categories_ts')) {
          if (deadline.elapsed > const Duration(seconds: 5)) {
            fail('Source init or save did not finish');
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      }

      await waitForSourceSave();
      expect(source.data['cache_keys'], isEmpty);
      expect(source.data['categories_ts'], 12345);
      expect(uploads, 0);

      // Unchanged runtime saveData is a no-op and uploads nothing.
      JsEngine().runCode(
        "ComicSource.sources.init_fixture.saveData('cache_keys', [])",
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(uploads, 0);

      expect(DataSync().hasPendingBackup, isFalse);
      // Actual runtime data change triggers backup upload.
      JsEngine().runCode(
        "ComicSource.sources.init_fixture.saveData('token', 'abc')",
      );
      await waitForSourceSave();
      expect(source.data['token'], 'abc');
      expect(DataSync().hasPendingBackup, isTrue);
      await DataSync().flushPending();
      expect(uploads, 1);
    },
    skip: !_jsAvailable(),
  );

  test(
    'pending WebDAV temp records are isolated by server, user, and directory',
    () async {
      final sync = DataSync();
      addTearDown(() => appdata.implicitData.remove('pendingWebdavTempUploads'));

      const tempA = '20806-5031.venera.0ac0953558c7.uploading';
      const tempB = '20806-5032.venera.111111111111.uploading';

      appdata.settings['webdav'] = ['https://dav-a.invalid/dir1', 'alice', 'p'];
      final scopeA = sync.accountScopeForTest!;

      appdata.settings['webdav'] = ['https://dav-a.invalid/dir1/', 'alice', 'p'];
      final scopeATrailingSlash = sync.accountScopeForTest!;

      appdata.settings['webdav'] = ['https://dav-b.invalid/dir1', 'alice', 'p'];
      final scopeOtherServer = sync.accountScopeForTest!;

      appdata.settings['webdav'] = ['https://dav-a.invalid/dir1', 'bob', 'p'];
      final scopeOtherUser = sync.accountScopeForTest!;

      appdata.settings['webdav'] = ['https://dav-a.invalid/dir2', 'alice', 'p'];
      final scopeOtherDir = sync.accountScopeForTest!;

      expect(scopeATrailingSlash, scopeA);
      expect(
        {scopeA, scopeOtherServer, scopeOtherUser, scopeOtherDir},
        hasLength(4),
      );

      await sync.recordTempStartedForTest(scopeA, tempA);
      await sync.recordTempStartedForTest(scopeOtherDir, tempB);

      expect(sync.pendingTempsForTest(scopeA), {tempA});
      expect(sync.pendingTempsForTest(scopeOtherServer), isEmpty);
      expect(sync.pendingTempsForTest(scopeOtherUser), isEmpty);
      expect(sync.pendingTempsForTest(scopeOtherDir), {tempB});

      await sync.recordTempClearedForTest(scopeA, tempA);
      expect(sync.pendingTempsForTest(scopeA), isEmpty);
      expect(sync.pendingTempsForTest(scopeOtherDir), {tempB});

      await sync.recordTempClearedForTest(scopeOtherDir, tempB);
      expect(appdata.implicitData.containsKey('pendingWebdavTempUploads'), isFalse);
    },
  );
}

bool _jsAvailable() {
  if (!Platform.isWindows) return false;
  try {
    DynamicLibrary.open('flutter_qjs_plugin.dll');
    return true;
  } on ArgumentError {
    return false;
  }
}
