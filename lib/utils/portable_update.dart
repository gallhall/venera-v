import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/sync/sync_controller.dart';
import 'package:venera/network/download_queue.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/io.dart' show isWindowsInstallerBuild;

bool get _syncing => DataSync().busy || SyncController().running;

/// Prepare while the application is still running. The helper requires both
/// an explicit install marker and the original process to have exited.
Future<bool> restartPortable(File zip, String digest, String version) async {
  if (!Platform.isWindows || await isWindowsInstallerBuild()) {
    throw StateError('Not a portable installation');
  }
  if (_syncing) return false;
  final executable = File(Platform.resolvedExecutable);
  final helper = File(p.join(executable.parent.path, 'portable-update.exe'));
  final work = await zip.parent.createTemp('portable-$version-');
  final copy = await helper.copy(p.join(work.path, 'portable-update.exe'));
  final ready = File(p.join(work.path, 'ready'));
  final error = File(p.join(work.path, 'error'));
  final install = File(p.join(work.path, 'install'));
  await Process.start(
    copy.path,
    ['$pid', zip.path, digest, version],
    workingDirectory: work.path,
    mode: ProcessStartMode.detached,
  );
  final timer = Stopwatch()..start();
  try {
    while (!await ready.exists()) {
      if (await error.exists()) {
        final reason = await error.readAsString();
        if (reason == 'invalid') throw const FormatException('Invalid ZIP');
        throw StateError(reason);
      }
      if (timer.elapsed > const Duration(minutes: 2)) {
        throw StateError('Portable update preparation timed out');
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    if (_syncing) return false;
    await appdata.saveData(false);
    final queue = DownloadQueue();
    if (queue.hasActiveDownloads) {
      queue.pauseAll();
      await queue.save();
    }
    // Preserve pending backups for automatic retry after restart.
    await appdata.pendingImplicitWrites;
    if (_syncing) return false;
    install.createSync(exclusive: true);
    exit(0);
  } finally {
    if (!install.existsSync()) {
      File(p.join(work.path, 'cancel')).createSync();
    }
  }
}

/// A running process alone does not prove that Flutter initialized.
void confirmPortableStartup() {
  final stage = Platform.environment['VENERA_UPDATE_STAGE'];
  if (stage == null ||
      !RegExp(r'^\.venera-update-[0-9a-f]{16}$').hasMatch(stage)) {
    return;
  }
  final root = File(Platform.resolvedExecutable).parent.path;
  try {
    File(p.join(root, stage, 'first-frame')).createSync(exclusive: true);
  } on FileSystemException {
    // Without confirmation the helper keeps the previous files for recovery.
  }
}
