import 'dart:convert';
import 'dart:io';

import '../log.dart';

typedef _Entry = ({FileSystemEntity file, int size, DateTime modified});

/// A single scan, used both for reporting and enforcing the playback budget.
/// The streamer serializes scans with changes of directory ownership.
class TorrentCache {
  TorrentCache(this.root, {this.sparse = true});

  final Directory root;
  final bool sparse;
  final _idle = <_Entry>[];
  int used = 0;
  bool failed = false;

  static String name(FileSystemEntity entry) =>
      entry.uri.pathSegments.lastWhere((part) => part.isNotEmpty);

  static bool kept(FileSystemEntity entry) =>
      name(entry).startsWith('torrent-');

  static Future<Map<String, int>?> record(Directory directory) async {
    try {
      final file = File('${directory.path}/.kept');
      if (!await file.exists()) return null;
      final values = (jsonDecode(await file.readAsString()) as Map)
          .cast<String, int>();
      if (values.values.any((n) => n < 0)) return null;
      return values;
    } catch (_) {
      // Interrupted session or unreadable record. Count file lengths instead.
      return null;
    }
  }

  Future<int> _size(FileSystemEntity entry) async {
    if (entry is File) return entry.length();
    if (entry is! Directory) return 0;
    if (sparse && kept(entry)) {
      final saved = await record(entry);
      if (saved != null) return saved.values.fold<int>(0, (a, b) => a + b);
    }
    var bytes = 0;
    await for (final child in entry.list(recursive: true, followLinks: false)) {
      if (child is File) bytes += await child.length();
    }
    return bytes;
  }

  void _failure(FileSystemException error) {
    failed = true;
    Log.warning('Torrent', 'Cache maintenance failed: $error');
  }

  Future<void> scan({
    Set<String> active = const {},
    int activeBytes = 0,
  }) async {
    _idle.clear();
    failed = false;
    used = activeBytes;
    if (!await root.exists() || await FileSystemEntity.isLink(root.path)) return;
    await for (final entry in root.list(followLinks: false)) {
      if (active.contains(name(entry))) continue;
      try {
        final size = await _size(entry);
        final modified = (await entry.stat()).modified;
        _idle.add((file: entry, size: size, modified: modified));
        used += size;
      } on FileSystemException catch (e) {
        _failure(e);
      }
    }
  }

  Future<void> trim({
    required int limit,
    required bool keep,
    Future<void> Function(FileSystemEntity)? remove,
  }) async {
    // Remove abandoned session data before deciding whether reusable files
    // need eviction. Once the threshold is hit leave 20% for the next stream.
    _idle.sort((a, b) => a.modified.compareTo(b.modified));
    Future<void> discard(_Entry item) async {
      try {
        if (remove != null) {
          await remove(item.file);
        } else {
          await item.file.delete(recursive: true);
        }
        used -= item.size;
      } on FileSystemException catch (e) {
        _failure(e);
      }
    }

    for (final item in _idle) {
      if (!kept(item.file)) await discard(item);
    }
    if (keep && used < limit) return;
    final target = limit - (limit + 4) ~/ 5;
    for (final item in _idle) {
      if (keep && limit > 0 && used <= target) break;
      if (kept(item.file)) await discard(item);
    }
  }
}
