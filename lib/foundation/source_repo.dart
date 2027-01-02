/// The current install state of a repository entry.
class SourceRepoStatus {
  final bool isSupported;
  final bool isInstalled;
  final bool hasUpdate;

  const SourceRepoStatus({
    this.isSupported = true,
    this.isInstalled = false,
    this.hasUpdate = false,
  });

  bool get canInstall => isSupported && !isInstalled;
  bool get canUpdate => isSupported && isInstalled && hasUpdate;
}

/// Snapshot only the displayed candidates, keeping repository order.
List<T> sourceRepoCandidates<T>(
  Iterable<T> entries,
  SourceRepoStatus Function(T) status, {
  bool update = false,
}) {
  return entries.where((entry) {
    var state = status(entry);
    return update ? state.canUpdate : state.canInstall;
  }).toList();
}

/// The repository listed an update but the source did not change.
class SourceUnchanged implements Exception {
  const SourceUnchanged();
}

/// Run entries sequentially; a failed entry must not stop the batch.
Future<({int succeeded, int failed, int skipped})> runSourceRepoBatch<T>(
  Iterable<T> entries,
  Future<void> Function(T) perform, {
  required bool Function() shouldContinue,
}) async {
  var succeeded = 0;
  var failed = 0;
  var skipped = 0;
  for (var entry in entries) {
    if (!shouldContinue()) {
      break;
    }
    try {
      await perform(entry);
      succeeded++;
    } on SourceUnchanged {
      skipped++;
    } catch (_) {
      failed++;
    }
  }
  return (succeeded: succeeded, failed: failed, skipped: skipped);
}

/// Load repository entries into memory before they can be installed.
Future<Map<T, String>> prefetchSourceRepoFiles<T>(
  Iterable<T> entries,
  Future<String> Function(T) download, {
  required bool Function() shouldContinue,
  required void Function(T, Object, StackTrace) onFailure,
}) async {
  const batchSize = 3;
  final pending = entries.iterator;
  final files = <T, String>{};
  while (shouldContinue()) {
    final batch = <Future<void>>[];
    while (batch.length < batchSize && pending.moveNext()) {
      final entry = pending.current;
      batch.add(() async {
        try {
          files[entry] = await download(entry);
        } catch (error, stack) {
          onFailure(entry, error, stack);
        }
      }());
    }
    if (batch.isEmpty) break;
    await Future.wait(batch);
  }
  return files;
}
