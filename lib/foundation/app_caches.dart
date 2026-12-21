import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/danmaku/danmaku_cache.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/torrent/torrent_cache.dart';
import 'package:venera/foundation/torrent/torrent_streamer.dart';
import 'package:venera/network/download_queue.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/update_package_cache.dart';

/// One kind of cache: files the app makes again when they are gone.
class AppCache {
  /// Untranslated.
  final String name;

  /// Untranslated: what it holds, and what clearing it costs.
  final String description;
  final Future<int> Function() size;
  final Future<void> Function() clear;

  const AppCache({
    required this.name,
    required this.description,
    required this.size,
    required this.clear,
  });
}

/// Every cache of the app, to show and clear in one place. Downloads are
/// not caches: they are managed where they are listed. Neither are the
/// offline copies of image favorites, kept in the cache directory.
///
/// [root] is the cache directory. The image cache and the BT cache have
/// owners that know what is in use: [imageSize], [clearImages] and
/// [clearTorrents] ask them. [downloading] tells whether a download may be
/// using its temporary files, [syncing] whether a data sync is using its
/// backup: those are no leftovers yet.
class AppCaches {
  AppCaches({
    String? root,
    Future<int> Function()? imageSize,
    Future<void> Function()? clearImages,
    Future<void> Function()? clearTorrents,
    Future<void> Function()? trimTorrents,
    bool Function()? downloading,
    bool Function()? syncing,
  }) : root = root ?? App.cachePath,
       _imageSize = imageSize ?? (() async => CacheManager().currentSize),
       _clearImages = clearImages ?? (() => CacheManager().clear()),
       _clearTorrents = clearTorrents ?? (() => TorrentStreamer.instance.clearIdleCache()),
       trimPlaybackCache = trimTorrents ?? (() => TorrentStreamer.instance.maintainCache()),
       _torrentSize = root == null
           ? (() => TorrentStreamer.instance.cacheSize())
           : (() async {
               final cache = TorrentCache(Directory('$root/torrent'));
               await cache.scan();
               return cache.used;
             }),
       _downloading = downloading ?? (() => DownloadQueue().tasks.isNotEmpty),
       _syncing = syncing ?? (() =>
           DataSync.instance?.isUploading == true ||
           DataSync.instance?.isDownloading == true);

  final String root;
  final Future<int> Function() _torrentSize;
  final Future<void> Function() trimPlaybackCache;
  final Future<int> Function() _imageSize;
  final Future<void> Function() _clearImages;
  final Future<void> Function() _clearTorrents;
  final bool Function() _downloading;
  final bool Function() _syncing;

  static const _operationPrefix = 'venera-operation-';
  static const _leaseName = '.in-use';
  static final _activeDirectories = <String>{};

  /// Owns temporary data throughout [use], including while a file is being
  /// read by a picker or uploaded. A stopped process leaves a reclaimable
  /// directory in the cache.
  Future<T> withTemporaryDirectory<T>(
    Future<T> Function(Directory directory) use,
  ) async {
    final directory = Directory(root).createTempSync(_operationPrefix);
    final path = directory.absolute.path;
    _activeDirectories.add(path);
    RandomAccessFile? lease;
    try {
      lease = directory.joinFile(_leaseName).openSync(mode: FileMode.write);
      lease.lockSync(FileLock.exclusive);
      lease.writeByteSync(1);
      lease.flushSync();
      return await use(directory);
    } finally {
      try {
        lease?.closeSync();
      } finally {
        try {
          await directory.deleteIgnoreError(recursive: true);
        } finally {
          _activeDirectories.remove(path);
        }
      }
    }
  }

  static bool _canReclaim(Directory directory) {
    if (_activeDirectories.contains(directory.absolute.path)) return false;
    final marker = directory.joinFile(_leaseName);
    // A second process can see the directory just before its owner locks it.
    // The marker is written with the lock held.
    try {
      if (marker.lengthSync() == 0) return false;
      final lease = marker.openSync(mode: FileMode.append);
      try {
        lease.lockSync(FileLock.exclusive);
        return true;
      } finally {
        lease.closeSync();
      }
    } on FileSystemException {
      return false;
    }
  }

  /// What exports, imports and archive downloads leave in [root] when they
  /// are interrupted. Named one by one: the system and the webview keep
  /// files of their own there.
  static const _temporary = [
    'video_export', 'video_export_ios', 'comics_export', 'comics_export.zip',
    'cbz_import', 'cbz_export', 'import_data_temp',
    'selected_directory', 'ios-download-probe',
  ];

  /// Where a backup is unpacked while it is imported, as a data sync does.
  static const _unpacked = 'temp_data';

  /// Used by a comic archive while it downloads.
  static const _archives = 'archive_downloading';

  late final imageCache = AppCache(
    name: 'Image cache',
    description: 'Covers and comic pages loaded from the network',
    size: _imageSize,
    clear: _clearImages,
  );

  late final btPlaybackCache = AppCache(
    name: 'BT playback cache',
    description: 'Video data of BT streams; what is playing is kept',
    size: _torrentSize,
    clear: _clearTorrents,
  );

  late final packages = UpdatePackageCache(root, App.version);
  late final updatePackages = AppCache(
    name: 'Update packages',
    description: 'Clear separately to remove pending installers. Clearing all caches keeps them.',
    size: packages.size,
    clear: () => packages.clear(),
  );

  late final List<AppCache> all = [
    imageCache,
    btPlaybackCache,
    updatePackages,
    AppCache(
      name: 'Danmaku cache',
      description: 'Danmaku loaded recently',
      size: () => _sizeOf(['danmaku']),
      clear: () async {
        DanmakuCommentCache.clear();
        await _delete(['danmaku']);
      },
    ),
    AppCache(
      name: 'Playback temporary files',
      description: 'Ad-free playlists and the buffer of the player',
      size: () => _sizeOf(['ad_free_hls', 'video_cache']),
      clear: () => _delete(['ad_free_hls', 'video_cache']),
    ),
    AppCache(
      name: 'Import and export temporary files',
      description: 'Left behind by interrupted imports, exports and backups',
      size: () async => _sizeOf(await _temporaryNames()),
      clear: () async => _delete(await _temporaryNames()),
    ),
  ];

  Future<List<String>> _temporaryNames() async {
    // A sync uploads the backup it made, or imports the one it fetched,
    // some requests later.
    var syncing = _syncing();
    var names = [
      ..._temporary,
      if (!_downloading()) _archives,
      if (!syncing) _unpacked,
    ];
    try {
      await for (var entry in Directory(root).list(followLinks: false)) {
        // Backups, and files imported through a copy.
        if (entry is Directory && entry.name.startsWith(_operationPrefix)) {
          if (_canReclaim(entry)) {
            names.add(entry.name);
          }
        } else if (entry is File &&
            (!syncing && entry.name.endsWith('.venera') ||
                entry.name.startsWith('import_'))) {
          names.add(entry.name);
        }
      }
    } on FileSystemException {
      // No cache directory yet.
    }
    return names;
  }

  Future<int> _sizeOf(List<String> names) async {
    var total = 0;
    for (var name in names) {
      var path = FilePath.join(root, name);
      try {
        // Asked of the file and the directory themselves: on Android
        // FileSystemEntity.type says "not found" for a directory of the
        // cache that is there, and every cache was shown as empty.
        if (await FileSystemEntity.isLink(path)) {
          continue;
        }
        if (await Directory(path).exists()) {
          await for (var entry in Directory(path)
              .list(recursive: true, followLinks: false)) {
            if (entry is File && entry.name != _leaseName) {
              try {
                total += await entry.length();
              } on FileSystemException {
                // Deleted during the scan.
              }
            }
          }
        } else if (await File(path).exists()) {
          total += await File(path).length();
        }
      } on FileSystemException {
        // Deleted during the scan.
      }
    }
    return total;
  }

  /// Files in use (on Windows) stay: the rest is still cleared.
  Future<void> _delete(List<String> names) async {
    for (var name in names) {
      var path = FilePath.join(root, name);
      try {
        if (await FileSystemEntity.isLink(path)) {
          continue;
        }
        if (name.startsWith(_operationPrefix)) {
          final directory = Directory(path);
          if (_canReclaim(directory)) {
            await directory.deleteIfExists(recursive: true);
          }
        } else if (await Directory(path).exists()) {
          await for (var entry in Directory(path).list(followLinks: false)) {
            try {
              await entry.delete(recursive: true);
            } on FileSystemException catch (e) {
              Log.warning('Cache', 'Could not clear ${entry.path}: $e');
            }
          }
        } else if (await File(path).exists()) {
          await File(path).delete();
        }
      } on FileSystemException catch (e) {
        Log.warning('Cache', 'Could not clear $path: $e');
      }
    }
  }

  Future<int> totalSize() async {
    var total = 0;
    for (var cache in all) {
      total += await cache.size();
    }
    return total;
  }

  /// Clears every cache; one that fails does not keep the others.
  Future<void> clearAll() async {
    for (var cache in all) {
      try {
        await cache.clear();
      } catch (e) {
        Log.warning('Cache', 'Could not clear ${cache.name}: $e');
      }
    }
  }
}
