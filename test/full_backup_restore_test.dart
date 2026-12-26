import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:venera/pages/home_page.dart';
import 'package:venera/utils/translations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/utils/backup_restore.dart';
import 'package:venera/utils/backup_inputs.dart';
import 'package:venera/utils/backup_fingerprint.dart';
import 'package:venera/utils/data.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/webdav_backup.dart';
import 'package:webdav_client/webdav_client.dart' as dav;

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('full-backup-test-');
  });

  tearDown(() => dir.delete(recursive: true));

  File dataFile(String name) => File(p.join(dir.path, name));
  File stageFile(Directory stage, String name) =>
      File(p.join(stage.path, name));

  File archiveWith(List<ArchiveFile> entries) {
    final archive = Archive();
    for (final entry in entries) {
      archive.addFile(entry);
    }
    return dataFile('backup.venera')
      ..writeAsBytesSync(ZipEncoder().encode(archive));
  }

  test('an interrupted restore is rolled back at startup', () async {
    dataFile('appdata.json').writeAsStringSync('old settings');
    dataFile('history.db').writeAsStringSync('old history');
    dataFile('history.db-wal').writeAsStringSync('old sidecar');
    final sources = Directory(p.join(dir.path, 'comic_source'))..createSync();
    File(p.join(sources.path, 'old.js')).writeAsStringSync('old source');
    final files = BackupRestoreFiles(dir.path);
    await expectLater(
      files.prepare((stage) async {
        stageFile(stage, 'appdata.json').writeAsStringSync('new settings');
        stageFile(stage, 'history.db').writeAsStringSync('new history');
        stageFile(
          stage,
          'syncdata.json',
        ).writeAsStringSync('new filtered settings');
        final stagedSources = Directory(p.join(stage.path, 'comic_source'))
          ..createSync();
        File(
          p.join(stagedSources.path, 'new.js'),
        ).writeAsStringSync('new source');
        files.apply([
          'appdata.json',
          'history.db',
          'syncdata.json',
          'comic_source',
        ]);
        expect(dataFile('history.db').readAsStringSync(), 'new history');
        expect(dataFile('history.db-wal').existsSync(), isFalse);
        throw StateError('simulated interruption');
      }),
      throwsStateError,
    );

    BackupRestoreFiles(dir.path).recover();
    BackupRestoreFiles(dir.path).recover();
    expect(dataFile('appdata.json').readAsStringSync(), 'old settings');
    expect(dataFile('history.db').readAsStringSync(), 'old history');
    expect(dataFile('history.db-wal').readAsStringSync(), 'old sidecar');
    expect(dataFile('syncdata.json').existsSync(), isFalse);
    expect(
      File(p.join(sources.path, 'old.js')).readAsStringSync(),
      'old source',
    );
    expect(File(p.join(sources.path, 'new.js')).existsSync(), isFalse);
  });

  test('a committed restore is kept at startup', () async {
    dataFile('appdata.json').writeAsStringSync('old settings');
    final files = BackupRestoreFiles(dir.path);
    await files.prepare((stage) async {
      stageFile(stage, 'appdata.json').writeAsStringSync('new settings');
      files.apply(['appdata.json']);
      files.commit();
    });
    BackupRestoreFiles(dir.path).recover();
    expect(dataFile('appdata.json').readAsStringSync(), 'new settings');
  });

  test(
    'an invalid archive is rejected before any app data is replaced',
    () async {
      dataFile('history.db').writeAsStringSync('original contents');
      final archive = archiveWith([
        ArchiveFile.string('history.db', 'This is not SQLite'),
      ]);
      final files = BackupRestoreFiles(dir.path);
      await expectLater(
        files.prepare(
          (stage) async => unpackFullBackup(archive.path, stage.path),
        ),
        throwsA(isA<SqliteException>()),
      );
      expect(dataFile('history.db').readAsStringSync(), 'original contents');
    },
  );

  test('checks a real SQLite backup and accepts its source directory', () {
    final dbFile = dataFile('fixture.db');
    final db = sqlite3.open(dbFile.path);
    db.execute('CREATE TABLE history (id TEXT)');
    db.dispose();
    final archive = archiveWith([
      ArchiveFile.bytes('history.db', dbFile.readAsBytesSync()),
      ArchiveFile.string('comic_source/example.js', 'source contents'),
    ]);
    final stage = Directory(p.join(dir.path, 'stage'))..createSync();
    expect(unpackFullBackup(archive.path, stage.path), isNull);
    expect(stageFile(stage, 'history.db').existsSync(), isTrue);
    expect(
      stageFile(stage, 'comic_source/example.js').readAsStringSync(),
      'source contents',
    );
  });

  test(
    'manual import accepts older settings and preserves local exclusions',
    () async {
      App.dataPath = dir.path;
      final before = appdata.backupSettingsSnapshot();
      addTearDown(() => appdata.applyBackupSettings(before));
      appdata.settings['dataVersion'] = 20;
      appdata.settings['proxy'] = 'direct';
      appdata.searchHistory = ['Current'];
      final archive = archiveWith([
        ArchiveFile.string(
          'appdata.json',
          jsonEncode({
            'settings': {'dataVersion': 12, 'proxy': 'old proxy'},
            'searchHistory': ['Older'],
          }),
        ),
      ]);

      expect(await importAppData(archive, checkVersion: true), isFalse);
      expect(appdata.searchHistory, ['Current']);
      expect(dataFile('appdata.json').existsSync(), isFalse);
      expect(await importAppData(archive), isTrue);
      expect(appdata.searchHistory, ['Older']);
      expect(appdata.settings['dataVersion'], 20);
      expect(appdata.settings['proxy'], 'direct');
      expect(
        jsonDecode(
          dataFile('appdata.json').readAsStringSync(),
        )['searchHistory'],
        ['Older'],
      );
    },
  );

  test('restore rolls back if a database cannot be reopened', () async {
    App.dataPath = dir.path;
    final history = HistoryManager();
    await history.init();
    final before = appdata.backupSettingsSnapshot();
    addTearDown(() {
      history.close();
      appdata.applyBackupSettings(before);
    });
    history.database.execute("INSERT INTO history (id) VALUES ('original')");
    dataFile('appdata.json').writeAsStringSync('Original settings');
    appdata.searchHistory = ['Original'];
    final fixture = dataFile('incompatible.db');
    final incompatible = sqlite3.open(fixture.path);
    incompatible.execute('CREATE TABLE history (id TEXT)');
    incompatible.execute('CREATE TABLE duration_records (record_id INTEGER)');
    incompatible.dispose();
    final archive = archiveWith([
      ArchiveFile.bytes('history.db', fixture.readAsBytesSync()),
      ArchiveFile.string(
        'appdata.json',
        jsonEncode({
          'settings': <String, Object>{},
          'searchHistory': ['Backup'],
        }),
      ),
    ]);

    await expectLater(importAppData(archive), throwsA(isA<SqliteException>()));

    expect(
      history.database.select('SELECT id FROM history').single['id'],
      'original',
    );
    expect(appdata.searchHistory, ['Original']);
    expect(dataFile('appdata.json').readAsStringSync(), 'Original settings');
  });

  test('new exports preserve an empty source directory', () async {
    App.dataPath = dir.path;
    App.cachePath = dir.path;
    Directory(p.join(dir.path, 'comic_source')).createSync();
    dataFile('appdata.json').writeAsStringSync('{"settings": {}}');
    for (final entry in backupDatabases.entries) {
      final db = sqlite3.open(dataFile(entry.key).path);
      db.execute('CREATE TABLE ${entry.value} (id TEXT)');
      db.dispose();
    }
    await exportAppData((backup) async {
      final stage = Directory(p.join(dir.path, 'stage'))..createSync();
      expect(unpackFullBackup(backup.path, stage.path), {
        'settings': <String, Object>{},
      });
      expect(Directory(p.join(stage.path, 'comic_source')).listSync(), isEmpty);
    }, sync: false);
    final file = dataFile('comic_source/demo.data');
    file.writeAsStringSync('{"token":"a"}');
    final fingerprint = await backupFingerprint();
    file.writeAsStringSync('{"token":"a","_veneraSyncLoginCookies":true}');
    dataFile('comic_source/ignore.tmp').writeAsStringSync('temporary');
    expect(await backupFingerprint(), fingerprint);
    await exportAppData((backup) async {
      final stage = Directory(p.join(dir.path, 'filtered'))..createSync();
      unpackFullBackup(backup.path, stage.path);
      expect(stageFile(stage,'comic_source/ignore.tmp').existsSync(), isFalse);
      expect(jsonDecode(stageFile(stage,'comic_source/demo.data').readAsStringSync()), {'token':'a'});
    }, sync: false);
  });

  test(
    'automatic backup exports once per change and manual backup always exports',
    () async {
      App.dataPath = dir.path;
      App.cachePath = dir.path;
      final settings = appdata.backupSettingsSnapshot();
      final implicit = appdata.implicitData;
      addTearDown(() {
        appdata.applyBackupSettings(settings);
        appdata.implicitData = implicit;
      });
      appdata.settings['webdav'] = ['https://dav.invalid', 'user', 'password'];
      appdata.settings['disableSyncFields'] = 'webdav,color';
      appdata.settings['dataVersion'] = 100;
      appdata.implicitData = {'webdavAutoSync': true};
      Directory(p.join(dir.path, 'comic_source')).createSync();
      for (final entry in backupDatabases.entries) {
        final db = sqlite3.open(dataFile(entry.key).path);
        db.execute('CREATE TABLE ${entry.value} (id TEXT)');
        db.dispose();
      }
      final client = _BackupDav([]);
      final sync = DataSync.forTest(
        client: client,
        download: () async => const Res(false),
      );
      addTearDown(sync.dispose);
      sync.onDataChanged();
      await sync.flushPending();
      expect(sync.lastError, isNull);
      final firstSuccess = sync.lastSuccess;
      expect(firstSuccess, isNotNull);
      expect(client.calls, hasLength(3));
      expect(appdata.settings['dataVersion'], 101);
      appdata.settings['color'] = 17;
      sync.onDataChanged();
      await sync.flushPending();
      expect(client.calls, hasLength(3));
      expect(appdata.settings['dataVersion'], 101);
      expect(sync.lastSuccess, firstSuccess);
      appdata.settings['webdav'] = ['https://dav.invalid', 'other', 'password'];
      expect(sync.lastSuccess, isNull);
      appdata.settings['webdav'] = ['https://dav.invalid', 'user', 'password'];
      appdata.searchHistory.add('new query');
      sync.onDataChanged();
      await sync.flushPending();
      expect(appdata.settings['dataVersion'], 102);
      expect((await sync.backup()).data, isTrue);
      expect(appdata.settings['dataVersion'], 103);
      expect(client.calls.where((c) => c.startsWith('PUT ')), hasLength(3));
      expect(client.backups.single, endsWith('-103.venera'));
      final archive = dataFile('uploaded.venera')
        ..writeAsBytesSync(client.bytes);
      final stage = Directory(p.join(dir.path, 'stage'))..createSync();
      final restored = unpackFullBackup(archive.path, stage.path)!;
      expect(restored['searchHistory'], contains('new query'));
      expect(restored['settings']['dataVersion'], 103);
      expect(restored['settings'], isNot(contains('webdav')));
      expect(restored['settings'], isNot(contains('color')));
    },
  );

  test('upgrade and edits between comparison and ZIP use the exported digest', () async {
    App.dataPath = App.cachePath = dir.path;
    final settings = appdata.backupSettingsSnapshot();
    final implicit = appdata.implicitData;
    addTearDown(() {
      appdata.applyBackupSettings(settings);
      appdata.implicitData = implicit;
    });
    appdata.settings['webdav'] = ['https://dav.invalid', 'user', 'password'];
    appdata.settings['disableSyncFields'] = '';
    appdata.implicitData = {'webdavAutoSync': true};
    final client = _BackupDav([]);
    final sync = DataSync.forTest(client: client, download: () async => const Res(false));
    addTearDown(sync.dispose);
    final source = dataFile('comic_source/demo.data');
    source.parent.createSync();
    source.writeAsStringSync('{"b":1,"a":2}');
    appdata.implicitData['fullBackupFingerprint'] = {
      'account': sync.accountScopeForTest,
      'digest': await backupFingerprint(legacy: true),
    };
    sync.onDataChanged();
    final migrating = sync.flushPending();
    sync.onDataChanged();
    await migrating;
    await sync.flushPending();
    expect(client.calls, isEmpty);
    source.writeAsStringSync('{"a":2,"b":1}');
    sync.onDataChanged();
    await sync.flushPending();
    expect(client.calls, isEmpty);
    final version = appdata.settings['dataVersion'];
    void revertBeforeExport() {
      if (sync.isUploading) appdata.searchHistory.removeLast();
    }
    sync.addListener(revertBeforeExport);
    appdata.searchHistory.add('reverted');
    sync.onDataChanged();
    await sync.flushPending();
    sync.removeListener(revertBeforeExport);
    expect(client.calls, isEmpty);
    expect(appdata.settings['dataVersion'], version);
    appdata.searchHistory.add('before');
    sync.addListener(() {
      if (sync.isUploading) {
        appdata.searchHistory.add('during');
        sync.onDataChanged();
      }
    });
    sync.onDataChanged();
    await sync.flushPending();
    expect(sync.hasPendingBackup, isTrue);
    final archive = dataFile('sent.venera')..writeAsBytesSync(client.bytes);
    final stage = Directory(p.join(dir.path, 'check'))..createSync();
    final sent = unpackFullBackup(archive.path, stage.path)!;
    expect(sent['searchHistory'], contains('during'));
    expect(sent['settings'], isNot(contains('webdav')));
    expect(sent['settings'], isNot(contains('deviceId')));
    expect(appdata.implicitData['fullBackupFingerprint']['digest'],
        digestBackupInputs(stage.path, sent));
    await sync.flushPending();
    expect(sync.hasPendingBackup, isFalse);
    expect(client.calls.where((c) => c.startsWith('PUT ')), hasLength(1));
  });

  testWidgets('home sync opens history without uploading or restoring', (tester) async {
    await AppTranslation.init();
    final settings = appdata.backupSettingsSnapshot();
    final previous = DataSync.instance;
    final pending = Completer<void>();
    final client = _BackupDav(['100-1.venera'])..waitForListing = pending.future;
    final sync = DataSync.forTest(client: client, download: () async => const Res(false));
    DataSync.instance = sync;
    addTearDown(() {
      DataSync.instance = previous;
      sync.dispose();
      appdata.applyBackupSettings(settings);
    });
    appdata.settings['language'] = 'en-US';
    appdata.settings['webdav'] = ['https://dav.invalid', 'home', 'password'];
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
      body: CustomScrollView(slivers: [HomeBackupCard()]),
    )));
    await tester.pumpAndSettle();
    expect(find.text('No successful sync yet'), findsOneWidget);
    await tester.tap(find.text('Sync Data'));
    await tester.pumpAndSettle();
    expect(find.text('Backup history'), findsOneWidget);
    expect(find.text('Loading backup history…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byTooltip('Upload data'), findsOneWidget);
    expect(find.byTooltip('Download data'), findsOneWidget);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('Loading backup history…'), findsNothing);
    expect(find.text('100-1.venera'), findsOneWidget);
    expect(client.calls, ['LIST']);
  });

  test('backup history keeps metadata and ignores directories and staging files', () async {
    final modified = DateTime.utc(2026, 12, 18);
    final client = _BackupDav(['101-2.venera.uploading', '../bad.venera'])
      ..extra.addAll([
        dav.File(name: '100-1.venera', size: 0, isDir: false),
        dav.File(name: '102-3.venera', size: 512, mTime: modified, isDir: false),
        dav.File(name: '103-4.venera', isDir: true),
      ]);
    final files = await WebDavBackupFile.list(client);
    expect(files.map((f) => f.name), ['100-1.venera', '102-3.venera']);
    expect(files.first.size, isNull);
    expect(files.last.size, 512);
    expect(files.last.modified, modified);
  });

  test('WebDAV gives new backups a short name', () {
    final backup = WebDavBackupFile.create(10);
    expect(backup.name, '${backup.day}-10.venera');
  });

  for (final failures in [2, 3]) {
    test('WebDAV temporary write times out $failures times', () async {
      final client = _BackupDav(['100-2.venera'])..timeouts = failures;
      final backup = WebDavBackupFile('100-10.venera');
      final upload = backup.upload(client, Uint8List.fromList([1]));
      if (failures == 3) {
        await expectLater(upload, throwsA(isA<DioException>()));
        expect(client.backups, ['100-2.venera']);
      } else {
        await upload;
        expect(client.backups, [backup.name]);
      }
      expect(client.calls, [
        for (var i = 0; i < 3; i++) 'PUT ${client.stagedPath}',
        if (failures == 3)
          'DELETE ${client.stagedPath}'
        else ...[
          'MOVE ${client.stagedPath} ${backup.name}',
          'LIST',
          'DELETE 100-2.venera',
        ],
      ]);
    });
  }

  test('a source replacement cannot change the already checked payload', () {
    final file = dataFile('comic_source/demo.data');
    file.parent.createSync();
    file.writeAsStringSync('{"id":1}');
    final source = backupSources(dir.path).single;
    file.writeAsStringSync('{"id":2,"_veneraSyncLoginCookies":true}');
    expect(source.filtered ?? source.file.readAsStringSync(), '{"id":1}');
    expect(backupSources(dir.path).single.filtered, '{"id":2}');
  });

  test(
    'fingerprints cover settings, database records and exported source data',
    () async {
      final snapshot = appdata.backupSettingsSnapshot();
      addTearDown(() {
        appdata.applyBackupSettings(snapshot);
      });
      App.dataPath = dir.path;
      appdata.settings['disableSyncFields'] = 'color';
      final db = sqlite3.open(dataFile('cookie.db').path);
      try {
        db.execute('CREATE TABLE cookies (name TEXT PRIMARY KEY, value TEXT)');
        db.execute("INSERT INTO cookies VALUES ('a','first'),('b','second')");
        final original = await backupFingerprint();
        appdata.settings['dataVersion']++;
        appdata.settings['color'] = 123;
        appdata.settings['deviceId'] = 'other';
        appdata.settings['followUpdatesFolder'] = 'local folder';
        db.execute("INSERT OR REPLACE INTO cookies VALUES ('a','first')");
        expect(await backupFingerprint(), original);
        db.execute("UPDATE cookies SET value='changed' WHERE name='a'");
        final changed = await backupFingerprint();
        expect(changed, isNot(original));
        appdata.searchHistory.add('query');
        final searched = await backupFingerprint();
        expect(searched, isNot(changed));
        final file = dataFile('comic_source/demo.data');
        file.parent.createSync();
        file.writeAsStringSync('{"token":"a"}');
        final source = await backupFingerprint();
        expect(source, isNot(searched));
        file.writeAsStringSync('{"token":"a","_veneraSyncLoginCookies":true}');
        dataFile('comic_source/ignore.tmp').writeAsStringSync('not exported');
        expect(await backupFingerprint(), source);
        file.writeAsStringSync('{"token":"b"}');
        expect(await backupFingerprint(), isNot(source));
      } finally {
        db.dispose();
      }
    },
  );

  test(
    'only stale, dated staging files are removed after publication',
    () async {
      final old = DateTime.now().subtract(const Duration(days: 8));
      const stale = '99-1.venera.abcdef123456.uploading';
      final client = _BackupDav([])
        ..extra.addAll([
          dav.File(name: stale, mTime: old, isDir: false),
          dav.File(
            name: '99-2.venera.abcdef123456.uploading',
            mTime: DateTime.now(),
            isDir: false,
          ),
          dav.File(name: '99-3.venera.abcdef123456.uploading', isDir: false),
          dav.File(
            name: '99-4.venera.abcdef123456.uploading',
            mTime: old,
            isDir: true,
          ),
          dav.File(name: 'other.uploading', mTime: old, isDir: false),
          dav.File(
            name: '../99-1.venera.abcdef123456.uploading',
            mTime: old,
            isDir: false,
          ),
        ]);
      await WebDavBackupFile('100-10.venera').upload(client, Uint8List(1));
      expect(client.calls.where((c) => c.startsWith('DELETE')), [
        'DELETE $stale',
      ]);
      expect(client.calls.where((c) => c == 'LIST'), hasLength(1));
      expect(client.backups, ['100-10.venera']);
    },
  );

  test('WebDAV keeps the old backup if sending the new one fails', () async {
    final client = _BackupDav(['100-2.venera'])..failUpload = true;
    final backup = WebDavBackupFile('100-10.venera');
    await expectLater(
      backup.upload(client, Uint8List.fromList([1])),
      throwsStateError,
    );
    expect(client.calls, [
      'PUT ${client.stagedPath}',
      'DELETE ${client.stagedPath}',
    ]);
    expect(client.backups, ['100-2.venera']);
  });

  test('WebDAV keeps the old backup if publishing the new one fails', () async {
    final client = _BackupDav(['100-2.venera'])..failRename = true;
    final backup = WebDavBackupFile('100-10.venera');
    await expectLater(
      backup.upload(client, Uint8List.fromList([1])),
      throwsStateError,
    );
    expect(client.calls, [
      'PUT ${client.stagedPath}',
      'MOVE ${client.stagedPath} 100-10.venera',
      'DELETE ${client.stagedPath}',
    ]);
    expect(client.backups, ['100-2.venera']);
  });

  test(
    'WebDAV confirms the new backup before rotating older versions',
    () async {
      final client = _BackupDav([
        '100-2.venera',
        '100-9.venera',
        '100-10-concurrent.venera',
        '101-1.venera',
      ]);
      final backup = WebDavBackupFile('100-10.venera');
      await backup.upload(client, Uint8List.fromList([1]));
      expect(
        client.stagedPath,
        matches(r'^100-10\.venera\.[a-f0-9]{12}\.uploading$'),
      );
      expect(client.calls, [
        'PUT ${client.stagedPath}',
        'MOVE ${client.stagedPath} 100-10.venera',
        'LIST',
        'DELETE 100-2.venera',
        'DELETE 100-9.venera',
      ]);
      expect(client.backups, [
        '100-10-concurrent.venera',
        '101-1.venera',
        '100-10.venera',
      ]);
    },
  );

  test(
    'WebDAV keeps an existing short name when publishing conflicts',
    () async {
      final client = _BackupDav(['100-10.venera']);
      final backup = WebDavBackupFile('100-10.venera');

      await expectLater(
        backup.upload(client, Uint8List.fromList([1])),
        throwsA(
          isA<DioException>().having(
            (error) => error.response?.statusCode,
            'status code',
            HttpStatus.preconditionFailed,
          ),
        ),
      );

      expect(client.calls, [
        'PUT ${client.stagedPath}',
        'MOVE ${client.stagedPath} 100-10.venera',
        'DELETE ${client.stagedPath}',
      ]);
      expect(client.backups, ['100-10.venera']);
    },
  );

  test(
    'cleans own recent staging file immediately without touching others',
    () async {
      final now = DateTime.now();
      const own = '20806-5031.venera.0ac0953558c7.uploading';
      const other = '20806-5032.venera.abcdef123456.uploading';
      final client = _BackupDav([])
        ..extra.addAll([
          dav.File(name: own, mTime: now, isDir: false),
          dav.File(name: other, mTime: now, isDir: false),
          dav.File(name: 'bad.uploading', mTime: now, isDir: false),
        ]);
      final started = <String>[];
      final cleared = <String>[];
      await WebDavBackupFile('20806-5033.venera').upload(
        client,
        Uint8List(1),
        scope: 'server-a:user-a:/dir-a',
        pendingTemps: {own, 'bad.uploading'},
        onTempStarted: (t) async => started.add(t),
        onTempCleared: (t) async => cleared.add(t),
      );
      expect(started, [client.stagedPath]);
      expect(cleared, [client.stagedPath, own]);
      expect(client.calls.where((c) => c.startsWith('DELETE')), [
        'DELETE $own',
      ]);
    },
  );

  test('retains pending record on DELETE failure and clears on 404', () async {
    const own = '20806-5031.venera.0ac0953558c7.uploading';
    final cleared = <String>[];

    final failing = _BackupDav([])
      ..extra.add(dav.File(name: own, mTime: DateTime.now(), isDir: false))
      ..removeError = StateError('temporary failure');
    await WebDavBackupFile('20806-5033.venera').upload(
      failing,
      Uint8List(1),
      scope: 'scope-a',
      pendingTemps: {own},
      onTempCleared: (t) async => cleared.add(t),
    );
    expect(cleared, [failing.stagedPath]);

    cleared.clear();
    final missing = _BackupDav([])
      ..extra.add(dav.File(name: own, mTime: DateTime.now(), isDir: false))
      ..removeError = DioException.badResponse(
        statusCode: HttpStatus.notFound,
        requestOptions: RequestOptions(path: own, method: 'DELETE'),
        response: Response(
          requestOptions: RequestOptions(path: own, method: 'DELETE'),
          statusCode: HttpStatus.notFound,
        ),
      );
    await WebDavBackupFile('20806-5034.venera').upload(
      missing,
      Uint8List(1),
      scope: 'scope-a',
      pendingTemps: {own},
      onTempCleared: (t) async => cleared.add(t),
    );
    expect(cleared, [missing.stagedPath, own]);
  });

  test('removes leftover source staging file when MOVE does not delete it', () async {
    final client = _BackupDav([])..leaveSourceOnRename = true;
    final cleared = <String>[];
    await WebDavBackupFile('20806-5035.venera').upload(
      client,
      Uint8List(1),
      scope: 'scope-a',
      onTempCleared: (t) async => cleared.add(t),
    );
    expect(client.calls.where((c) => c.startsWith('DELETE')), [
      'DELETE ${client.stagedPath}',
    ]);
    expect(cleared, [client.stagedPath]);
  });

  test('does not delete an in-flight concurrent upload on the same device', () async {
    final holdFirst = Completer<void>();
    final firstStarted = Completer<String>();
    final first = _BackupDav([])..writeGate = holdFirst.future;
    final firstUpload = WebDavBackupFile('20806-5040.venera').upload(
      first,
      Uint8List(1),
      scope: 'scope-same',
      onTempStarted: (t) async => firstStarted.complete(t),
    );
    final activeTemp = await firstStarted.future;

    final second = _BackupDav([])
      ..extra.add(
        dav.File(name: activeTemp, mTime: DateTime.now(), isDir: false),
      );
    final secondCleared = <String>[];
    await WebDavBackupFile('20806-5041.venera').upload(
      second,
      Uint8List(1),
      scope: 'scope-same',
      pendingTemps: {activeTemp},
      onTempCleared: (t) async => secondCleared.add(t),
    );
    expect(second.calls.where((c) => c.startsWith('DELETE')), isEmpty);
    expect(secondCleared, [second.stagedPath]);

    holdFirst.complete();
    await firstUpload;
  });

  test(
    '7-day fallback ignores entries missing mTime or with invalid names, allows null isDir',
    () async {
      final old = DateTime.now().subtract(const Duration(days: 8));
      const staleNoIsDir = '99-5.venera.abcdef123456.uploading';
      final client = _BackupDav([])
        ..extra.addAll([
          dav.File(name: staleNoIsDir, mTime: old),
          dav.File(name: '99-6.venera.abcdef123456.uploading'),
          dav.File(name: '99-7.venera.short.uploading', mTime: old),
          dav.File(name: '99-8.venera.abcdef123456.uploading.bak', mTime: old),
          dav.File(name: '99-9.venera.abcdef123456.uploading', mTime: old, isDir: true),
        ]);
      await WebDavBackupFile('100-10.venera').upload(client, Uint8List(1));
      expect(client.calls.where((c) => c.startsWith('DELETE')), [
        'DELETE $staleNoIsDir',
      ]);
    },
  );
}

class _BackupDav implements dav.Client {
  _BackupDav(this.backups);

  Future<void>? waitForListing;

  final List<String> backups;
  final extra = <dav.File>[];
  final calls = <String>[];
  late String stagedPath;
  late Uint8List bytes;
  bool failUpload = false;
  int timeouts = 0;
  bool failRename = false;
  bool leaveSourceOnRename = false;
  Object? removeError;
  Future<void>? writeGate;

  @override
  Future<void> write(
    String path,
    Uint8List data, {
    void Function(int, int)? onProgress,
    CancelToken? cancelToken,
  }) async {
    calls.add('PUT $path');
    stagedPath = path;
    bytes = data;
    if (!backups.contains(path)) backups.add(path);
    if (writeGate != null) await writeGate;
    if (timeouts-- > 0) {
      throw DioException(
        requestOptions: RequestOptions(path: path, method: 'PUT'),
        type: DioExceptionType.sendTimeout,
      );
    }
    if (failUpload) throw StateError('Upload failed');
  }

  @override
  Future<void> rename(
    String oldPath,
    String newPath,
    bool overwrite, [
    CancelToken? cancelToken,
  ]) async {
    calls.add('MOVE $oldPath $newPath');
    if (failRename) throw StateError('Rename failed');
    expect(overwrite, isFalse);
    if (backups.contains(newPath)) {
      final request = RequestOptions(path: oldPath, method: 'MOVE');
      throw DioException.badResponse(
        statusCode: HttpStatus.preconditionFailed,
        requestOptions: request,
        response: Response(
          requestOptions: request,
          statusCode: HttpStatus.preconditionFailed,
        ),
      );
    }
    if (!leaveSourceOnRename) backups.remove(oldPath);
    backups.add(newPath);
  }

  @override
  Future<List<dav.File>> readDir(
    String path, [
    CancelToken? cancelToken,
  ]) async {
    calls.add('LIST');
    if (waitForListing != null) await waitForListing;
    return [...extra, for (final backup in backups) dav.File(name: backup)];
  }

  @override
  Future<void> remove(String path, [CancelToken? cancelToken]) async {
    calls.add('DELETE $path');
    if (removeError != null) throw removeError!;
    backups.remove(path);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
