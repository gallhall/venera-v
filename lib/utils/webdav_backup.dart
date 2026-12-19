import 'dart:typed_data';

import 'package:dio/dio.dart' show DioException;
import 'package:uuid/uuid.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/network_error.dart';
import 'package:webdav_client/webdav_client.dart' show Client;
import 'package:webdav_client/webdav_client.dart' as dav show File;

class WebDavBackupFile implements Comparable<WebDavBackupFile> {
  WebDavBackupFile(this.name, {this.size, this.modified}) : _parts = _nameFormat.firstMatch(name);

  static final _nameFormat = RegExp(r'^(\d+)-(\d+)(?:-[a-z0-9-]+)?\.venera$');
  static final _stagingFormat = RegExp(r'^\d+-\d+\.venera\.[0-9a-f]{12}\.uploading$');
  static final Set<String> _inFlight = {};

  static bool isStagingName(String name) => _stagingFormat.hasMatch(name);

  static bool _isNotFound(Object error) =>
      error is DioException && error.response?.statusCode == 404;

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

  Future<bool> _removeTemporary(
    Client client,
    String path,
    Future<void> Function(String temporary)? onTempCleared,
  ) async {
    try {
      await client.remove(path);
      await onTempCleared?.call(path);
      return true;
    } catch (error, stack) {
      if (_isNotFound(error)) {
        await onTempCleared?.call(path);
        return true;
      }
      Log.error('WebDAV backup temporary file', error, stack);
      return false;
    }
  }

  Future<void> upload(
    Client client,
    Uint8List contents, {
    String? scope,
    Set<String> pendingTemps = const {},
    Future<void> Function(String temporary)? onTempStarted,
    Future<void> Function(String temporary)? onTempCleared,
  }) async {
    // Separate staging names let two devices upload the same backup version.
    final uploadId = const Uuid().v4().replaceAll('-', '').substring(0, 12);
    final temporary = '$name.$uploadId.uploading';
    final scopePrefix = '${scope ?? ''}:';
    final inFlightKey = '$scopePrefix$temporary';
    _inFlight.add(inFlightKey);
    try {
      await onTempStarted?.call(temporary);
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
        await _removeTemporary(client, temporary, onTempCleared);
        rethrow;
      }
      try {
        final entries = await client.readDir('/');
        final files = _backups(entries);
        final entryByName = <String, dav.File>{
          for (final entry in entries)
            if (entry.name case final path?) path: entry,
        };
        final hasPublished = files.any((file) => file.name == name);
        if (hasPublished) {
          final currentEntry = entryByName[temporary];
          if (currentEntry == null) {
            await onTempCleared?.call(temporary);
          } else if (currentEntry.isDir != true) {
            await _removeTemporary(client, temporary, onTempCleared);
          }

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
          for (final oldName in remove) {
            await client.remove(oldName);
          }
        }

        // Immediately clean this device's own previously interrupted uploads,
        // skipping anything still actively running on this device.
        final handled = <String>{temporary};
        for (final pending in pendingTemps) {
          if (!isStagingName(pending) ||
              pending == temporary ||
              _inFlight.contains('$scopePrefix$pending')) {
            continue;
          }
          handled.add(pending);
          final entry = entryByName[pending];
          if (entry == null) {
            await onTempCleared?.call(pending);
            continue;
          }
          if (entry.isDir == true) continue;
          await _removeTemporary(client, pending, onTempCleared);
        }

        if (!hasPublished) return;

        // Reuse the successful listing. Never guess based on the date in the
        // filename: another device may be writing a backup with an old clock.
        final cutoff = DateTime.now().subtract(const Duration(days: 7));
        for (final entry in entries) {
          final path = entry.name;
          if (entry.isDir == true ||
              path == null ||
              !isStagingName(path) ||
              handled.contains(path) ||
              _inFlight.contains('$scopePrefix$path') ||
              entry.mTime?.isBefore(cutoff) != true) {
            continue;
          }
          await _removeTemporary(client, path, null);
        }
      } catch (error, stack) {
        // The new snapshot already exists. The next backup can retry rotation.
        Log.error('WebDAV backup rotation', error, stack);
      }
    } finally {
      _inFlight.remove(inFlightKey);
    }
  }
}
