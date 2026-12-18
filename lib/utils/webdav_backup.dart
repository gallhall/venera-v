import 'dart:typed_data';

import 'package:uuid/uuid.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/network_error.dart';
import 'package:webdav_client/webdav_client.dart' show Client;
import 'package:webdav_client/webdav_client.dart' as dav show File;

class WebDavBackupFile implements Comparable<WebDavBackupFile> {
  WebDavBackupFile(this.name, {this.size, this.modified}) : _parts = _nameFormat.firstMatch(name);

  static final _nameFormat = RegExp(r'^(\d+)-(\d+)(?:-[a-z0-9-]+)?\.venera$');

  final String name;
  final int? size;
  final DateTime? modified;
  final RegExpMatch? _parts;

  int? get day => int.tryParse(_parts?[1] ?? '');
  int? get version => int.tryParse(_parts?[2] ?? '');

  static WebDavBackupFile create(int version) {
    final day = DateTime.now().millisecondsSinceEpoch ~/ 86400000;
    return WebDavBackupFile('$day-$version.venera');
  }

  static Future<List<WebDavBackupFile>> list(Client client) async {
    return _backups(await client.readDir('/'));
  }

  static List<WebDavBackupFile> _backups(List<dav.File> entries) {
    return [
      for (final entry in entries)
        if (entry.isDir != true)
          if (entry.name case final name?)
            if (name.endsWith('.venera') &&
                !RegExp(r'[/\\:\x00-\x1f]').hasMatch(name))
              WebDavBackupFile(
                name,
                // webdav_client reports zero when getcontentlength is absent.
                size: (entry.size ?? 0) > 0 ? entry.size : null,
                modified: entry.mTime,
              ),
    ]..sort();
  }

  @override
  int compareTo(WebDavBackupFile other) {
    final byDay = (day ?? -1).compareTo(other.day ?? -1);
    if (byDay != 0) return byDay;
    final byVersion = (version ?? -1).compareTo(other.version ?? -1);
    return byVersion != 0 ? byVersion : name.compareTo(other.name);
  }

  Future<void> upload(Client client, Uint8List contents) async {
    // Separate staging names let two devices upload the same backup version.
    final uploadId = const Uuid().v4().replaceAll('-', '').substring(0, 12);
    final temporary = '$name.$uploadId.uploading';
    try {
      for (var attempt = 0; ; attempt++) {
        try {
          await client.write(temporary, contents);
          break;
        } catch (error) {
          if (attempt >= 2 || !isTransportError(error)) rethrow;
          final delay = Duration(seconds: 1 << attempt);
          Log.warning(
            'WebDAV backup',
            'Retrying upload in ${delay.inSeconds}s',
          );
          await Future<void>.delayed(delay);
        }
      }
      await client.rename(temporary, name, false);
    } catch (_) {
      try {
        await client.remove(temporary);
      } catch (error, stack) {
        Log.error('WebDAV backup temporary file', error, stack);
      }
      rethrow;
    }
    try {
      final entries = await client.readDir('/');
      final files = _backups(entries);
      if (!files.any((file) => file.name == name)) return;
      final older = files.where((file) {
        final fileDay = file.day;
        final fileVersion = file.version;
        if (fileDay == null || fileVersion == null) return false;
        return fileDay < day! || (fileDay == day && fileVersion < version!);
      });
      final remove = {
        for (final file in older)
          if (file.day == day) file.name,
      };
      var remaining = files.length - remove.length;
      for (final file in older) {
        if (remaining <= 10) break;
        if (remove.add(file.name)) remaining--;
      }
      for (final name in remove) {
        await client.remove(name);
      }
      // Reuse the successful listing. Never guess based on the date in the
      // filename: another device may be writing a backup with an old clock.
      final cutoff = DateTime.now().subtract(const Duration(days: 7));
      final staged = RegExp(r'^\d+-\d+\.venera\.[0-9a-f]{12}\.uploading$');
      for (final entry in entries) {
        final path = entry.name;
        if (entry.isDir != false ||
            path == null ||
            !staged.hasMatch(path) ||
            entry.mTime?.isBefore(cutoff) != true) {
          continue;
        }
        try {
          await client.remove(path);
        } catch (error, stack) {
          Log.error('WebDAV backup temporary file', error, stack);
        }
      }
    } catch (error, stack) {
      // The new snapshot already exists. The next backup can retry rotation.
      Log.error('WebDAV backup rotation', error, stack);
    }
  }
}
