import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;

/// CI keys the root by toolchain and native inputs. Only release artifacts
/// are eligible. An unreadable or partial cache must never block a Rust build.
File? releaseCacheFile({
  required String? root,
  required bool release,
  required String crate,
  required String target,
  required String abi,
}) {
  if (root == null || root.isEmpty || !release || crate != 'rhttp') return null;
  final name = switch (target) {
    'aarch64-apple-ios' => 'librhttp.a',
    'x86_64-pc-windows-msvc' || 'aarch64-pc-windows-msvc' => 'rhttp.dll',
    _ when target.contains('linux') => 'librhttp.so',
    _ => null,
  };
  return name == null ? null : File(path.join(root, '$target$abi', name));
}

Future<String> _digest(File file) async =>
    (await sha256.bind(file.openRead()).first).toString();

Future<bool> validReleaseCache(File file) async {
  try {
    final checksum = File('${file.path}.sha256');
    if (!await checksum.exists() ||
        !await file.exists() ||
        await file.length() == 0) {
      return false;
    }
    final expected = (await checksum.readAsString()).trim();
    return expected == await _digest(file);
  } on IOException {
    return false;
  } on FormatException {
    return false;
  }
}

Future<bool> cacheRelease(File source, File destination) async {
  try {
    if (!await source.exists() || await source.length() == 0) return false;
    await destination.parent.create(recursive: true);
    final digest = await _digest(source);
    await source.copy(destination.path);
    await File('${destination.path}.sha256').writeAsString(digest, flush: true);
    return true;
  } on IOException {
    return false;
  }
}
