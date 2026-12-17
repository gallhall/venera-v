import 'dart:io';

// Run with the Flutter app's package config before CargoKit is bootstrapped.
// ignore: avoid_relative_lib_imports
import '../../packages/rhttp/cargokit/build_tool/lib/src/release_cache.dart';

Future<bool> universalCache(
  File archive, {
  Future<ProcessResult> Function(String, List<String>) run = Process.run,
}) async {
  if (!await validReleaseCache(archive)) return false;
  try {
    final result = await run('lipo', [
      archive.path,
      '-verify_arch',
      'arm64',
      'x86_64',
    ]);
    return result.exitCode == 0;
  } on ProcessException {
    return false;
  }
}

Future<void> main(List<String> args) async {
  final archive = File(args[1]);
  final ok = switch (args.first) {
    'verify' => await universalCache(archive),
    'store' => await cacheRelease(File(args[2]), archive),
    _ => false,
  };
  if (!ok) exitCode = 1;
}
