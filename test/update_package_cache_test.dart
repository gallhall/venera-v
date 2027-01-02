import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app_caches.dart';
import 'package:venera/utils/app_update.dart';
import 'package:venera/utils/update_package_cache.dart';

void main() {
  late Directory root;
  late UpdatePackageCache cache;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('package-cache-');
    cache = UpdatePackageCache(root.path, '3.6.10');
  });
  tearDown(() => root.delete(recursive: true));

  Future<File> put(String name) async {
    final file = File('${cache.directory.path}/$name');
    await file.create(recursive: true);
    return file.writeAsString('123');
  }

  test(
    'installed releases on all platforms are reclaimed, future packages stay',
    () async {
      final release = AppUpdate.fromPubspec('version: 3.6.10+3610', '3.6.9')!;
      final names = {
        for (final abi in Abi.values) ...release.packageNames(abi),
        ...release.packageNames(Abi.windowsX64, portable: true),
        ...release.packageNames(Abi.windowsArm64, portable: true),
        ...release.packageNames(Abi.linuxX64, arch: true),
      };
      expect(names.length, 13);
      final installed = await Future.wait(names.map(put));
      final older = await put('venera-v-3.6.9.apk');
      final future = await put('venera-v-3.6.11.apk');
      final other = await put('my-copy.apk');
      expect(await cache.size(), 3 * (names.length + 2));
      await cache.clear();
      expect(installed.any((f) => f.existsSync()), isFalse);
      expect(older.existsSync(), isFalse);
      expect(future.existsSync(), isTrue);
      expect(await cache.size(), 3);
      await cache.clear(includePending: true);
      expect(future.existsSync(), isFalse);
      expect(other.existsSync(), isTrue);
    },
  );

  test(
    'portable cleanup removes only the finished helper and its markers',
    () async {
      final exe = await put('portable-3.6.10-abc/portable-update.exe');
      final marker = await put('portable-3.6.10-abc/ready');
      final unknown = await put('portable-3.6.10-abc/notes.txt');
      final pending = await put('portable-3.7.0-abc/portable-update.exe');
      await cache.clear();
      expect(exe.existsSync(), isFalse);
      expect(marker.existsSync(), isFalse);
      expect(unknown.existsSync(), isTrue);
      expect(pending.existsSync(), isTrue);
    },
  );

  test('clearing all caches retains a newer installer', () async {
    final pending = await put('venera-v-99.0.0.apk');
    final caches = AppCaches(root: root.path);
    expect(await caches.updatePackages.size(), 3);
    await caches.updatePackages.clear();
    expect(pending.existsSync(), isTrue);
  });

  test(
    'a redirected cache cannot delete an external package',
    () async {
      final external = await Directory('${root.path}/outside').create();
      final file = await File('${external.path}/venera-v-3.6.9.apk').create();
      await Link(cache.directory.path).create(external.path);
      await cache.clear(includePending: true);
      expect(file.existsSync(), isTrue);
    },
    skip: Platform.isWindows,
  );
}
