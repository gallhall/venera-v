import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

/// The files owned by a complete backup. SQLite sidecars are moved out of
/// the way along with the database, never copied from the archive.
const backupDatabases = <String, String>{
  'history.db': 'history',
  'local_favorite.db': 'folder_order',
  'cookie.db': 'cookies',
};
const _settingsFile = 'appdata.json';
const _sourceDirectory = 'comic_source';
const _sqliteSidecars = ['-wal', '-shm', '-journal'];

Map<String, dynamic>? unpackFullBackup(String archivePath, String stagePath) {
  final input = InputFileStream(archivePath);
  try {
    final zip = ZipDecoder();
    final archive = zip.decodeStream(input);
    final headers = {
      for (final header in zip.directory.fileHeaders) header.filename: header,
    };
    if (headers.length != zip.directory.fileHeaders.length) {
      throw const FormatException('Duplicate backup entry');
    }
    final seen = <String>{};
    for (final entry in archive) {
      final name = entry.name.replaceAll('\\', '/');
      final parts = name.split('/');
      if (name == '$_sourceDirectory/' &&
          !entry.isFile &&
          !entry.isSymbolicLink) {
        Directory(p.join(stagePath, _sourceDirectory)).createSync();
        continue;
      }
      final isSource = parts.first == _sourceDirectory && parts.length > 1;
      if (!isSource &&
          !backupDatabases.containsKey(name) &&
          name != _settingsFile) {
        continue;
      }
      if (isSource && (parts.length != 2 || !_validSourceName(parts.last))) {
        throw const FormatException('Invalid source filename in backup');
      }
      if (!entry.isFile ||
          entry.isSymbolicLink ||
          !seen.add(name.toLowerCase())) {
        throw const FormatException('Invalid or duplicate backup entry');
      }
      final file = File(p.joinAll([stagePath, ...parts]));
      file.parent.createSync(recursive: true);
      final output = OutputFileStream(file.path);
      try {
        entry.writeContent(output);
      } finally {
        output.closeSync();
      }
      final header = headers[entry.name];
      if (header == null ||
          file.lengthSync() != header.uncompressedSize ||
          _checksum(file) != header.crc32) {
        throw FormatException('Damaged backup entry: $name');
      }
      final table = backupDatabases[name];
      if (table != null) _checkDatabase(file, table);
    }
    if (seen.isEmpty &&
        !Directory(p.join(stagePath, _sourceDirectory)).existsSync()) {
      throw const FormatException('No app data was found in this backup');
    }
    final file = File(p.join(stagePath, _settingsFile));
    if (!file.existsSync()) return null;
    final data = jsonDecode(file.readAsStringSync());
    if (data is! Map<String, dynamic> ||
        (data['settings'] is! Map<String, dynamic> &&
            data['settings'] != null) ||
        (data['searchHistory'] != null &&
            (data['searchHistory'] is! List ||
                !(data['searchHistory'] as List).every(
                  (item) => item is String,
                )))) {
      throw const FormatException('Invalid settings in backup');
    }
    return data;
  } finally {
    input.closeSync();
  }
}

bool _validSourceName(String name) =>
    name.isNotEmpty &&
    !name.endsWith('.') &&
    !name.endsWith(' ') &&
    !RegExp(r'[<>:"/\\|?*\x00-\x1f]').hasMatch(name) &&
    !RegExp(
      r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)',
      caseSensitive: false,
    ).hasMatch(name);

int _checksum(File file) {
  final input = file.openSync();
  final crc = Crc32();
  try {
    var bytes = input.readSync(64 * 1024);
    while (bytes.isNotEmpty) {
      crc.add(bytes);
      bytes = input.readSync(64 * 1024);
    }
    return crc.hash;
  } finally {
    input.closeSync();
  }
}

void _checkDatabase(File file, String table) {
  final db = sqlite3.open(file.path, mode: OpenMode.readOnly);
  try {
    final check = db.select('PRAGMA integrity_check');
    if (check.length != 1 ||
        check.single[0] != 'ok' ||
        db.select(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
          [table],
        ).isEmpty) {
      throw FormatException(
        'Invalid backup database: ${p.basename(file.path)}',
      );
    }
  } finally {
    db.dispose();
  }
}

/// A journal in app data survives cache cleanup and process termination.
/// Apply is synchronous so a second app callback cannot run between renames.
class BackupRestoreFiles {
  BackupRestoreFiles(this.dataPath)
    : _workspace = Directory(p.join(dataPath, '.venera-backup-restore'));

  final String dataPath;
  final Directory _workspace;
  Directory get stage => Directory(p.join(_workspace.path, 'incoming'));
  File get _pending => File(p.join(_workspace.path, 'pending.json'));
  String _previous(String name) => p.join(_workspace.path, 'previous', name);

  T _locked<T>(T Function() action) {
    final lock = File(
      p.join(dataPath, '.venera-backup-restore.lock'),
    ).openSync(mode: FileMode.append);
    try {
      lock.lockSync(FileLock.exclusive);
      return action();
    } finally {
      lock.closeSync();
    }
  }

  Future<T> prepare<T>(Future<T> Function(Directory stage) action) async {
    final lock = File(
      p.join(dataPath, '.venera-backup-restore.lock'),
    ).openSync(mode: FileMode.append);
    try {
      lock.lockSync(FileLock.exclusive);
      try {
        _recover();
        stage.createSync(recursive: true);
        Directory(p.join(_workspace.path, 'previous')).createSync();
        return await action(stage);
      } finally {
        if (!_pending.existsSync() && _workspace.existsSync()) {
          try {
            _discard();
          } on FileSystemException {
            // Startup retries cleanup. A committed restore still succeeded.
          }
        }
      }
    } finally {
      lock.closeSync();
    }
  }

  /// Must run before opening the app's databases, settings or source directory.
  void recover() {
    if (_workspace.existsSync()) _locked(_recover);
  }

  void _recover() {
    if (_pending.existsSync()) rollback();
    if (_workspace.existsSync()) _discard();
  }

  void _discard() {
    _workspace.deleteSync(recursive: true);
  }

  void apply(Iterable<String> files) {
    final names = [
      for (final name in files) ...[
        name,
        if (backupDatabases.containsKey(name))
          for (final suffix in _sqliteSidecars) '$name$suffix',
      ],
    ];
    if (names.any((name) => !_allowedFile(name))) {
      throw ArgumentError('Unsupported file in backup restore');
    }
    final original = {
      for (final name in names) name: _entity(p.join(dataPath, name)) != null,
    };
    final writing = File(p.join(_workspace.path, 'pending.tmp'));
    writing.writeAsStringSync(jsonEncode(original), flush: true);
    writing.renameSync(_pending.path);
    for (final name in names) {
      final destination = p.join(dataPath, name);
      _entity(destination)?.renameSync(_previous(name));
      _entity(p.join(stage.path, name))?.renameSync(destination);
    }
  }

  void commit() {
    _pending.renameSync(p.join(_workspace.path, 'committed.json'));
  }

  void rollback() {
    if (!_pending.existsSync()) return;
    final saved = jsonDecode(_pending.readAsStringSync());
    if (saved is! Map<String, dynamic> ||
        saved.entries.any(
          (entry) => !_allowedFile(entry.key) || entry.value is! bool,
        )) {
      throw const FormatException('Invalid backup restore journal');
    }
    for (final entry in saved.entries.toList().reversed) {
      final original = _entity(_previous(entry.key));
      if (original == null && entry.value == true) continue;
      final target = p.join(dataPath, entry.key);
      _entity(target)?.deleteSync(recursive: true);
      original?.renameSync(target);
    }
    _pending.renameSync(p.join(_workspace.path, 'rolled-back.json'));
  }

  static bool _allowedFile(String name) =>
      const {_settingsFile, _sourceDirectory, 'syncdata.json'}.contains(name) ||
      backupDatabases.keys.any(
        (db) =>
            name == db || _sqliteSidecars.any((suffix) => name == '$db$suffix'),
      );

  static FileSystemEntity? _entity(String path) =>
      switch (FileSystemEntity.typeSync(path, followLinks: false)) {
        FileSystemEntityType.file => File(path),
        FileSystemEntityType.directory => Directory(path),
        FileSystemEntityType.link => Link(path),
        FileSystemEntityType.notFound => null,
        _ => throw FileSystemException('Unsupported backup file type', path),
      };
}
