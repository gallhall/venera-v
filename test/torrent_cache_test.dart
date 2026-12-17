import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_caches.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/torrent/torrent_cache.dart';
import 'package:venera/foundation/torrent/torrent_streamer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late TorrentCache cache;
  setUp(() async {
    final temp = await Directory.systemTemp.createTemp('bt-budget-');
    addTearDown(() => temp.delete(recursive: true));
    App.cachePath = temp.path;
    root = await Directory('${temp.path}/torrent').create();
    cache = TorrentCache(root);
  });

  Future<Directory> entry(String name, int bytes) async {
    final dir = await Directory('${root.path}/$name').create();
    await File('${dir.path}/video').writeAsBytes(List.filled(bytes, 1));
    return dir;
  }

  test(
    'storage card and trimming count recorded pieces, not preallocation',
    () async {
      final dir = await entry('torrent-batch', 500);
      await DartTorrentStreamer.writeKeptRecord(dir, {'video': 75});
      final caches = AppCaches(root: App.cachePath);
      expect(await caches.btPlaybackCache.size(), 75);
      await cache.scan();
      await cache.trim(limit: 100, keep: true);
      expect(cache.used, 75);
      expect(dir.existsSync(), isTrue);
      await File('${dir.path}/.kept').writeAsString('{"video":-1}');
      await cache.scan();
      expect(cache.used, greaterThanOrEqualTo(500));
    },
  );

  test(
    'at the limit evict oldest first to 80%, excluding live sessions',
    () async {
      final oldest = await entry('torrent-old', 10);
      final next = await entry('torrent-next', 10);
      // Directory timestamps may only have second precision on Windows.
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      final recent = await entry('torrent-new', 50);
      final playing = await entry('torrent-playing', 300);
      final download = await entry('downloading', 500);
      await cache.scan(
        active: {'torrent-playing', 'downloading'},
        activeBytes: 30,
      );
      expect(cache.used, 100);
      await cache.trim(limit: 100, keep: true);
      expect(cache.used, 80);
      expect(oldest.existsSync(), isFalse);
      expect(next.existsSync(), isFalse);
      expect(recent.existsSync(), isTrue);
      expect(playing.existsSync(), isTrue);
      expect(download.existsSync(), isTrue);
    },
  );

  test(
    'one locked directory does not block the rest or a later retry',
    () async {
      final locked = await entry('torrent-locked', 110);
      final other = await entry('torrent-other', 10);
      await cache.scan();
      await cache.trim(
        limit: 100,
        keep: true,
        remove: (file) async {
          if (TorrentCache.name(file) == TorrentCache.name(locked)) {
            throw const FileSystemException('locked');
          }
          await file.delete(recursive: true);
        },
      );
      expect(cache.failed, isTrue);
      expect(cache.used, 110);
      expect(other.existsSync(), isFalse);
      await cache.scan();
      await cache.trim(limit: 100, keep: true);
      expect(cache.failed, isFalse);
      expect(locked.existsSync(), isFalse);
    },
  );

  test(
    'startup clears abandoned sessions and rechecks a lowered limit',
    () async {
      final oldLimit = appdata.settings.btCacheLimitMb;
      addTearDown(() => appdata.settings.btCacheLimitMb = oldLimit);
      final abandoned = await entry('abandoned', 2048);
      final kept = await entry('torrent-watched', 1024 * 1024);
      final streamer = TorrentStreamer.instance;
      appdata.settings.btCacheLimitMb = 2;
      await streamer.maintainCache();
      expect(abandoned.existsSync(), isFalse);
      expect(await AppCaches().btPlaybackCache.size(), 1024 * 1024);
      appdata.settings.btCacheLimitMb = 1;
      await Future.wait([streamer.maintainCache(), streamer.maintainCache()]);
      expect(kept.existsSync(), isFalse);
      expect(await streamer.cacheSize(), 0);
    },
  );

  test(
    'a zero budget or disabled retention never deletes active data',
    () async {
      final active = await entry('torrent-active', 40);
      for (final keep in [true, false]) {
        final idle = await entry('torrent-idle', 5);
        await cache.scan(active: {'torrent-active'}, activeBytes: 40);
        await cache.trim(limit: keep ? 0 : 100, keep: keep);
        expect(idle.existsSync(), isFalse);
        expect(active.existsSync(), isTrue);
      }
    },
  );
}
