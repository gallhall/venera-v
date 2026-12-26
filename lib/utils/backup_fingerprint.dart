import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';

import 'backup_inputs.dart';
import 'backup_restore.dart';

/// Hash logical backup inputs, not ZIP timestamps, SQLite page layout or the
/// version counter that is allocated only when we actually upload.
Future<String> backupFingerprint({bool legacy = false}) {
  final root = App.dataPath;
  final snapshot = appdata.backupSettingsSnapshot();
  final data = legacy ? snapshot : appdata.dataForWebDav(snapshot);
  if (legacy) {
    final settings = data['settings'] as Map;
    for (final key in appdata.splitField(settings['disableSyncFields'])) {
      settings.remove(key);
    }
    settings.remove('dataVersion');
  }
  return Isolate.run(() => digestBackupInputs(root, data, legacy: legacy));
}

String digestBackupInputs(
  String root,
  Map<String, dynamic> data, {
  bool legacy = false,
}) {
  late Digest digest;
  final sink = sha256.startChunkedConversion(
    ChunkedConversionSink<Digest>.withCallback(
      (values) => digest = values.single,
    ),
  );
  void add(Object? value) => sink.add(utf8.encode('${jsonEncode(value)}\n'));

  if (legacy) {
    add(data);
  } else {
    sink.add(utf8.encode('${backupSettingsJson(data)}\n'));
  }
  for (final name in backupDatabases.keys) {
    final path = p.join(root, name);
    if (!File(path).existsSync()) continue;
    add(name);
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      db.execute('PRAGMA busy_timeout = 2000');
      final tables = db.select(
        "SELECT name, sql FROM sqlite_master WHERE type='table' "
        "AND name NOT GLOB 'sqlite_*' ORDER BY name",
      );
      for (final table in tables) {
        add(table.values);
        final quoted = (table['name'] as String).replaceAll('"', '""');
        // INSERT OR REPLACE can change rowids without changing the record.
        final columns = db.select('PRAGMA table_info("$quoted")').toList()
          ..sort((a, b) => (a['pk'] as int).compareTo(b['pk'] as int));
        final keys = columns.where((column) => column['pk'] != 0);
        final order = (!legacy && keys.isEmpty ? columns : keys)
            .map((column) => (column['cid'] as int) + 1)
            .join(',');
        final statement = db.prepare(
          'SELECT * FROM "$quoted"'
          '${order.isEmpty ? '' : ' ORDER BY $order'}',
        );
        try {
          final rows = statement.selectCursor();
          while (rows.moveNext()) {
            add(rows.current.values);
          }
        } finally {
          statement.dispose();
        }
      }
    } finally {
      db.dispose();
    }
  }
  for (final source in backupSources(root)) {
    final bytes = legacy
        ? (source.filtered == null
              ? source.file.readAsBytesSync()
              : utf8.encode(source.filtered!))
        : backupSourceBytes(source.file, source.filtered);
    add([source.name, sha256.convert(bytes).toString()]);
  }
  sink.close();
  return digest.toString();
}
