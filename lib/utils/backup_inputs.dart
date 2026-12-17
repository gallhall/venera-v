import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:venera/foundation/sync/source_vault/login_cookies.dart';

/// File order and login-field filtering must match for export and deduplication.
/// Keep ordinary files on disk so archive creation need not buffer them.
Iterable<({File file, String name, String? filtered})> backupSources(
  String root,
) sync* {
  final sources = Directory(p.join(root, 'comic_source'));
  if (!sources.existsSync()) return;
  final files =
      sources
          .listSync()
          .whereType<File>()
          .where((file) => !file.path.endsWith('.tmp'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final name = p.basename(file.path);
    yield (
      file: file,
      name: name,
      filtered: name.endsWith('.data')
          ? legacySourceData(file.readAsStringSync())
          : null,
    );
  }
}
