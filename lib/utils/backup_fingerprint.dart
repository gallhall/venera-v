import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/sync/source_vault/login_cookies.dart';

import 'backup_restore.dart';

/// Hash logical backup inputs, not ZIP timestamps, SQLite page layout or the
/// version counter that is allocated only when we actually upload.
Future<String> backupFingerprint() {
  final root = App.dataPath;
  final snapshot = appdata.backupSettingsSnapshot();
  final data = appdata.dataForWebDav(snapshot) ?? snapshot;
  (data['settings'] as Map).remove('dataVersion');
  return Isolate.run(() => _digest(root, data));
}

String _digest(String root, Map<String, dynamic> data) {
  late Digest digest;
  final sink = sha256.startChunkedConversion(
    ChunkedConversionSink<Digest>.withCallback(
      (values) => digest = values.single,
    ),
  );
  void add(Object? value) => sink.add(utf8.encode('${jsonEncode(value)}\n'));

  add(data);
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
        final keys =
            db
                .select('PRAGMA table_info("$quoted")')
                .where((column) => column['pk'] != 0)
                .toList()
              ..sort((a, b) => (a['pk'] as int).compareTo(b['pk'] as int));
        final order = keys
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
  final sources = Directory(p.join(root, 'comic_source'));
  if (sources.existsSync()) {
    final files =
        sources
            .listSync()
            .whereType<File>()
            .where((file) => !file.path.endsWith('.tmp'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      final filtered = file.path.endsWith('.data')
          ? legacySourceData(file.readAsStringSync())
          : null;
      final bytes = filtered == null
          ? file.readAsBytesSync()
          : utf8.encode(filtered);
      add([p.basename(file.path), sha256.convert(bytes).toString()]);
    }
  }
  sink.close();
  return digest.toString();
}
