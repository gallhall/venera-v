import 'dart:async';

import 'package:venera/foundation/log.dart';

import 'backup_restore.dart';

typedef RestoreOwner = ({
  String name,
  void Function() close,
  FutureOr<void> Function() open,
});

/// Runs inside BackupRestoreFiles.prepare and the app's write locks.
/// Database owners may migrate data while opening, before the journal commits.
Future<void> restoreBackupTransaction({
  required BackupRestoreFiles files,
  required List<RestoreOwner> owners,
  required void Function()? applySettings,
  required void Function() restoreSettings,
  required Future<void> Function() persistSettings,
  required void Function() notifySettings,
  required Future<void> Function()? reload,
  required void Function() markRestore,
  required void Function() prepareRejoin,
}) async {
  final names = [
    for (final owner in owners) owner.name,
    if (applySettings != null) ...['appdata.json', 'syncdata.json'],
    if (reload != null) 'comic_source',
  ];
  final closed = <RestoreOwner>[];
  final reopening = <RestoreOwner>[];
  var reloadSources = false;
  try {
    for (final owner in owners) {
      owner.close();
      closed.add(owner);
    }
    files.apply(names);
    applySettings?.call();
    for (final owner in closed) {
      reopening.add(owner);
      await owner.open();
    }
    if (reload != null) {
      reloadSources = true;
      await reload();
    }
    // Reopen/migration may have adjusted settings, e.g. a missing follow folder.
    if (applySettings != null) {
      await persistSettings();
    }
    // A crash before commit can cause an extra rejoin, but never leaves
    // restored databases paired with stale sync metadata.
    markRestore();
    if (owners.any(
      (owner) =>
          owner.name == 'history.db' || owner.name == 'local_favorite.db',
    )) {
      prepareRejoin();
    }
    files.commit();
  } catch (error, stack) {
    try {
      for (final owner in reopening.reversed) {
        owner.close();
      }
      files.rollback();
      restoreSettings();
      for (final owner in closed) {
        await owner.open();
      }
      if (reloadSources) await reload!();
    } catch (rollbackError, rollbackStack) {
      Log.error('Backup restore', rollbackError, rollbackStack);
      throw StateError(
        'Could not complete backup rollback. Restart the app to retry recovery.',
      );
    }
    Error.throwWithStackTrace(error, stack);
  } finally {
    if (applySettings != null) notifySettings();
  }
}
