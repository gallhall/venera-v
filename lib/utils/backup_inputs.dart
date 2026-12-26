import 'dart:convert';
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
    // Retain the exact text checked for login fields. A concurrent atomic
    // save can replace the path before the archive copies it.
    final text = name.endsWith('.data') ? file.readAsStringSync() : null;
    yield (
      file: file,
      name: name,
      filtered: text == null ? null : legacySourceData(text) ?? text,
    );
  }
}

// Object key order is incidental. List order (including search history) is data.
Object? _ordered(Object? value) {
  if (value is Map) {
    return {
      for (final key in value.keys.cast<String>().toList()..sort())
        key: _ordered(value[key]),
    };
  }
  if (value is List) return value.map(_ordered).toList();
  return value;
}

String backupSettingsJson(Map<String, dynamic> data) => jsonEncode(
  _ordered({
    ...data,
    'settings': Map.of(data['settings'] as Map)..remove('dataVersion'),
  }),
);

List<int> backupSourceBytes(File file, String? filtered) {
  if (filtered == null) return file.readAsBytesSync();
  final text = filtered;
  try {
    return utf8.encode(jsonEncode(_ordered(jsonDecode(text))));
  } on FormatException {
    return utf8.encode(text);
  }
}
