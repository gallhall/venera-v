import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../.github/scripts/macos_rhttp.dart' as mac;
// Exercise the same standalone source as the CI entry point.
// ignore: avoid_relative_lib_imports
import '../packages/rhttp/cargokit/build_tool/lib/src/release_cache.dart';
// ignore: avoid_relative_lib_imports
import '../packages/rhttp/cargokit/build_tool/lib/src/target.dart';

void main() {
  test('Windows Flutter targets use separate native rhttp builds', () {
    for (final (arch, cpu) in [('x64', 'x86_64'), ('arm64', 'aarch64')]) {
      final target = Target.forFlutterName('windows-$arch')!;
      expect(target.rust, '$cpu-pc-windows-msvc');
      final file = releaseCacheFile(
        root: 'root', release: true, crate: 'rhttp', target: target.rust, abi: '',
      )!;
      expect(file.parent.path, 'root${Platform.pathSeparator}${target.rust}');
      expect(file.uri.pathSegments.last, 'rhttp.dll');
    }
  });

  test('only release rhttp uses a target and ABI specific cache', () {
    File? cache(bool release, String crate, String abi) => releaseCacheFile(
      root: 'root',
      release: release,
      crate: crate,
      target: 'aarch64-linux-android',
      abi: abi,
    );
    expect(cache(false, 'rhttp', ''), isNull);
    expect(cache(true, 'other', ''), isNull);
    expect(
      cache(true, 'rhttp', '-ndk-21')!.path,
      isNot(cache(true, 'rhttp', '-ndk-24')!.path),
    );
  });

  test(
    'partial, corrupt and non-universal artifacts are cache misses',
    () async {
      final dir = Directory.systemTemp.createTempSync();
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/librhttp.a');
      final source = File('${dir.path}/build')..writeAsStringSync('library');
      expect(await validReleaseCache(file), isFalse);
      file.writeAsStringSync('library');
      expect(await validReleaseCache(file), isFalse);
      expect(await cacheRelease(source, file), isTrue);
      expect(await validReleaseCache(file), isTrue);
      for (final architectures in [
        {'arm64'},
        {'x86_64'},
        {'arm64', 'x86_64'},
      ]) {
        final hit = await mac.universalCache(
          file,
          run: (tool, args) async {
            expect(tool, 'lipo');
            expect(args, [file.path, '-verify_arch', 'arm64', 'x86_64']);
            final universal = architectures.containsAll(args.skip(2));
            return ProcessResult(0, universal ? 0 : 1, '', '');
          },
        );
        expect(hit, architectures.length == 2);
      }
      file.writeAsStringSync('changed');
      expect(await validReleaseCache(file), isFalse);
      file.writeAsStringSync('');
      expect(await validReleaseCache(file), isFalse);
      File('${file.path}.sha256').writeAsBytesSync([255]);
      file.writeAsStringSync('library');
      expect(await validReleaseCache(file), isFalse);
    },
  );
}
