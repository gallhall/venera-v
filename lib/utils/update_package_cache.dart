import 'dart:io';

import 'package:path/path.dart' as p;

import '../foundation/log.dart';

/// Only the updater's private cache, never Downloads or an exported copy.
class UpdatePackageCache {
  UpdatePackageCache(String root, this.version)
    : directory = Directory(p.join(root, folder));

  static const folder = 'app_updates';
  final Directory directory;
  final String version;

  static final _version = RegExp(r'\d+\.\d+\.\d+');
  static final _name = RegExp(
    r'^(?:venera-v-@(?:-arm64-v8a|-armeabi-v7a|-x86_64)?\.apk|'
            r'venera-v-ios-@\+\d+\.ipa|venera-v-@\+\d+\.dmg|'
            r'Venera-V-@-windows(?:-arm64)?(?:\.zip|-installer\.exe)|'
            r'venera-v-@-\d+-x86_64\.pkg\.tar\.zst|'
            r'venera-v_@_(?:amd64|arm64)\.deb)$'
        .replaceAll('@', _version.pattern),
  );

  static final _helper = RegExp(
    r'^portable-(?:(\d+\.\d+\.\d+)-)?[a-zA-Z0-9]+$',
  );
  static const _markers = {'ready', 'install', 'cancel', 'error', 'error.tmp'};

  Stream<File> _files({required bool includePending}) async* {
    if (await FileSystemEntity.type(directory.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return;
    }
    await for (final entry in directory.list(followLinks: false)) {
      final name = p.basename(entry.path);
      if (entry is File && _name.hasMatch(name)) {
        final target = _version.firstMatch(name)![0]!;
        if (includePending || !compareVersion(target, version)) yield entry;
      }
    }
  }

  Future<int> size() async {
    var bytes = 0;
    await for (final file in _files(includePending: true)) {
      try {
        bytes += await file.length();
      } on FileSystemException {
        // It may have been removed by startup cleanup.
      }
    }
    return bytes;
  }

  Future<void> clear({bool includePending = false}) async {
    try {
      await for (final file in _files(includePending: includePending)) {
        try {
          await file.delete();
        } on FileSystemException catch (e) {
          Log.warning('Update cache', e.toString());
        }
      }
      if (await FileSystemEntity.type(directory.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        return;
      }
      await for (final dir in directory.list(followLinks: false)) {
        if (dir is! Directory) continue;
        final match = _helper.firstMatch(p.basename(dir.path));
        if (match == null) continue;
        final target = match[1];
        if (target == null) {
          // Older versions didn't label their helpers. Avoid active installs.
          if (DateTime.now().difference((await dir.stat()).modified) <
              const Duration(days: 1)) {
            continue;
          }
        } else if (compareVersion(target, version)) {
          continue;
        }
        final helper = File(p.join(dir.path, 'portable-update.exe'));
        if (await FileSystemEntity.type(helper.path, followLinks: false) !=
            FileSystemEntityType.file) {
          continue;
        }
        try {
          // Windows locks a running helper. Leave its markers intact until it exits.
          await helper.delete();
          await for (final item in dir.list(followLinks: false)) {
            if (item is File && _markers.contains(p.basename(item.path))) {
              await item.delete();
            }
          }
          if (await dir.list(followLinks: false).isEmpty) await dir.delete();
        } on FileSystemException catch (e) {
          Log.warning('Update helper', e.toString());
        }
      }
    } on FileSystemException catch (e) {
      Log.warning('Update cache', e.toString());
    }
  }
}

/// return true if version1 > version2
bool compareVersion(String version1, String version2) {
  var v1 = version1.split(".");
  var v2 = version2.split(".");
  for (var i = 0; i < v1.length || i < v2.length; i++) {
    var a = i < v1.length ? int.tryParse(v1[i]) ?? 0 : 0;
    var b = i < v2.length ? int.tryParse(v2[i]) ?? 0 : 0;
    if (a > b) {
      return true;
    }
    if (a < b) {
      return false;
    }
  }
  return false;
}
