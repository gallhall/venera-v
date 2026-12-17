import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/utils/backup_restore.dart';
import 'package:venera/utils/backup_restore_transaction.dart';

void main() {
  for (final scenario in [
    'open',
    'mark',
    'rejoin',
    'commit',
    'cookie',
    'success',
  ]) {
    test('restore transaction: $scenario', () async {
      final root = Directory.systemTemp.createTempSync();
      addTearDown(() => root.deleteSync(recursive: true));
      final files = BackupRestoreFiles(root.path);
      final name = scenario == 'cookie' ? 'cookie.db' : 'history.db';
      final live = File('${root.path}/$name')..writeAsStringSync('old');
      final events = <String>[];
      final restore = files.prepare((stage) async {
        File('${stage.path}/$name').writeAsStringSync('new');
        if (scenario == 'commit') {
          Directory('${stage.parent.path}/committed.json').createSync();
        }
        await restoreBackupTransaction(
          files: files,
          owners: [
            (
              name: name,
              close: () => events.add('close'),
              open: () async {
                final data = live.readAsStringSync();
                events.add('open $data');
                if (data == 'new' && scenario == 'open') {
                  throw StateError('open');
                }
              },
            ),
          ],
          applySettings: null,
          restoreSettings: () => events.add('restore'),
          notifySettings: () => fail('no settings'),
          persistSettings: () async => fail('no settings'),
          reload: null,
          markRestore: () {
            events.add('mark');
            if (scenario == 'mark') throw StateError('mark');
          },
          prepareRejoin: () {
            events.add('rejoin');
            if (scenario == 'rejoin') throw StateError('rejoin');
          },
        );
      });
      final success = scenario == 'success' || scenario == 'cookie';
      if (success) {
        await restore;
      } else {
        await expectLater(
          restore,
          throwsA(
            scenario == 'commit' ? isA<FileSystemException>() : isStateError,
          ),
        );
      }
      files.recover();
      expect(live.readAsStringSync(), success ? 'new' : 'old');
      expect(events, [
        'close',
        'open new',
        if (scenario != 'open') 'mark',
        if (scenario != 'open' && scenario != 'cookie' && scenario != 'mark')
          'rejoin',
        if (!success) ...['close', 'restore', 'open old'],
      ]);
    });
  }

  test(
    'migration settings and reloaded sources roll back before notification',
    () async {
      final root = Directory.systemTemp.createTempSync();
      addTearDown(() => root.deleteSync(recursive: true));
      final files = BackupRestoreFiles(root.path);
      final events = <String>[];
      File source(Directory dir) => File('${dir.path}/comic_source/a.js');
      source(root)
        ..createSync(recursive: true)
        ..writeAsStringSync('old');
      final restore = files.prepare((stage) async {
        source(stage)
          ..createSync(recursive: true)
          ..writeAsStringSync('new');
        File('${stage.path}/appdata.json').writeAsStringSync('{}');
        await restoreBackupTransaction(
          files: files,
          owners: [],
          applySettings: () => events.add('apply'),
          restoreSettings: () => events.add('restore'),
          notifySettings: () => events.add('notify'),
          persistSettings: () async {
            events.add('persist');
            throw StateError('disk');
          },
          reload: () async => events.add(source(root).readAsStringSync()),
          markRestore: () => fail('not ready for commit'),
          prepareRejoin: () => fail('no synced databases'),
        );
      });
      await expectLater(restore, throwsStateError);
      files.recover();
      expect(source(root).readAsStringSync(), 'old');
      expect(events, ['apply', 'new', 'persist', 'restore', 'old', 'notify']);
    },
  );
}
