part of 'settings_page.dart';

final updateTask = AppUpdateController();

/// One transfer for every entry point. Closing a dialog only detaches its view.
class AppUpdateController extends ChangeNotifier {
  AppUpdate? update;
  List<String> packages = const [];
  CancelToken? _download;
  File? file;
  String? digest;
  String? message;
  int? _percent;
  String? _source;
  bool _probing = false;
  String _stats = '';
  bool installing = false;
  bool _clearingPackages = false;

  Future<bool> clearPackages(AppCaches caches) async {
    if (_clearingPackages || running || installing) return false;
    _clearingPackages = true;
    try {
      await caches.packages.clear(includePending: true);
      final current = file;
      if (current != null && !current.existsSync()) clear();
      return true;
    } finally {
      _clearingPackages = false;
    }
  }

  bool _needsOffer = false;
  bool get running => _download != null;
  bool get ready => file != null;
  String get status => installing
      ? 'Preparing update'.tl
      : ready
      ? 'Update ready'.tl
      : running
      ? (_probing
            ? 'Selecting the fastest download source…'.tl
            : _percent == 100
            ? 'Verifying update'.tl
            : 'Downloading update'.tl)
      : 'Update failed'.tl;
  void _change(VoidCallback fn) {
    fn();
    notifyListeners();
  }

  Future<void> _notifyAndroid() async {
    if (!Platform.isAndroid || !identical(this, updateTask)) return;
    try {
      await appUpdateChannel.invokeMethod<void>(
        'updateProgress',
        running
            ? {
                'title': '$status · v${update!.version}',
                'detail': _stats,
                'percent': _percent ?? -1,
              }
            : null,
      );
    } on PlatformException catch (e, s) {
      Log.error('Update notification', e, s);
    } on MissingPluginException {
      /* widget tests */
    }
  }

  File get _pending => File('${App.cachePath}/pending-update.json');
  void _remember() {
    if (!App.isInitialized || !identical(this, updateTask)) return;
    try {
      if (!ready) {
        if (_pending.existsSync()) _pending.deleteSync();
      } else {
        _pending.writeAsStringSync(
          jsonEncode({
            'version': '${update!.version}+${update!.buildNumber}',
            'needsOffer': _needsOffer,
          }),
          flush: true,
        );
      }
    } catch (e, s) {
      Log.error('Remember update', e, s);
    }
  }

  int _recoveryGeneration = 0;

  void invalidateRecovery() => _recoveryGeneration++;

  /// Never execute a path or digest read from local task preferences.
  /// Resolve the device package again and verify against release metadata.
  Future<void> recover({AppUpdate? latest, bool Function()? obsolete}) async {
    // The test build must leave a pending x64 installation alone.
    if (Abi.current() == Abi.windowsArm64) return;
    final generation = ++_recoveryGeneration;
    bool stale() => generation != _recoveryGeneration || obsolete?.call() == true;
    if (!App.isInitialized || update != null || stale()) return;
    try {
      if (!_pending.existsSync()) return;
      final data = jsonDecode(_pending.readAsStringSync());
      final value = data['version'];
      if (value is! String ||
          !RegExp(r'^\d+\.\d+\.\d+\+\d+$').hasMatch(value)) {
        return;
      }
      final pending = AppUpdate.fromPubspec('version: $value', App.version);
      if (pending == null) {
        _remember();
        return;
      }
      final superseded = latest != null &&
          compareVersion(latest.version, pending.version) &&
          (await latest.devicePackages()).isNotEmpty;
      if (stale() || update != null) return;
      final release = latest?.version == pending.version ? latest! : pending;
      final names = await release.devicePackages();
      if (stale() || update != null) return;
      if (!names.any(
        (name) => File('${App.cachePath}/app_updates/$name').existsSync(),
      )) {
        _remember();
        return;
      }
      final cached = await release.verifiedCache(names);
      if (stale() ||
          _clearingPackages ||
          update != null ||
          cached == null ||
          !cached.file.existsSync()) {
        return;
      }
      update = release;
      packages = names;
      file = cached.file;
      digest = cached.digest;
      _needsOffer = !superseded && data['needsOffer'] == true;
      notifyListeners();
      if (_needsOffer) unawaited(_offerInstall(release));
    } catch (e, s) {
      Log.error('Recover update', e, s);
    }
  }

  final _elapsed = Stopwatch();
  int _lastRefresh = 0;

  void _sourceChanged(UpdateSource? source) {
    if (_download?.isCancelled != false) return;
    _change(() {
      if (_source != null || source == null || !_probing) {
        _elapsed
          ..reset()
          ..start();
      }
      _probing = source == null;
      _source = switch (source) {
        UpdateSource.github => 'GitHub',
        UpdateSource.cloudflare => 'Cloudflare',
        null => null,
      };
      _percent = null;
      _stats = '';
      _lastRefresh = -250;
    });
    unawaited(_notifyAndroid());
  }

  void _progress(int received, int total) {
    final ms = _elapsed.elapsedMilliseconds;
    if (_download?.isCancelled != false ||
        (ms - _lastRefresh < 250 && received != total)) {
      return;
    }
    _lastRefresh = ms;
    String mb(int bytes) => (bytes / 1000000).toStringAsFixed(1);
    _change(() {
      _percent = total > 0 ? (received * 100 ~/ total).clamp(0, 100) : null;
      _stats = total > 0
          ? '${mb(received)} / ${mb(total)} MB'
          : '${mb(received)} MB';
      if (ms > 0) _stats += '  ·  ${mb(received * 1000 ~/ ms)} MB/s';
    });
    unawaited(_notifyAndroid());
  }

  // Keep the previously verified task on disk until its replacement succeeds.
  ({AppUpdate release, List<String> names, File file, String? digest})? _fallback;

  void _restoreFallback() {
    final old = _fallback;
    _fallback = null;
    if (old == null || !old.file.existsSync()) return;
    final failedVersion = update?.version;
    update = old.release;
    packages = old.names;
    file = old.file;
    digest = old.digest;
    if (message != null && failedVersion != null) {
      message = 'Could not download v@new. The verified v@old package is still available.'
          .tlParams({'new': failedVersion, 'old': old.release.version});
    }
  }

  void clear() {
    invalidateRecovery();
    if (installing) return;
    if (identical(this, updateTask)) {
      UpdateSession.pendingOffer = null;
      UpdateSession.discard();
    }
    _needsOffer = false;
    _download?.cancel();
    _download = null;
    file = null;
    digest = null;
    message = null;
    update = null;
    _restoreFallback();
    _remember();
    unawaited(_notifyAndroid());
    notifyListeners();
  }

  Future<void> start(AppUpdate release, List<String> names) async {
    invalidateRecovery();
    if (_clearingPackages || running || installing) return;
    if (ready) {
      if (names.isEmpty || !compareVersion(release.version, update!.version)) {
        return;
      }
      _fallback = (release: update!, names: packages, file: file!, digest: digest);
      file = null;
    }
    update = release;
    packages = names;
    final token = _download = CancelToken();
    message = null;
    digest = null;
    _sourceChanged(null);
    bool current() => identical(_download, token) && !token.isCancelled;
    try {
      final result = await release.download(
        packageNames: names,
        cancelToken: token,
        preference: normalizeUpdateSource(appdata.settings['updateSource']),
        onSource: (source) {
          if (current()) _sourceChanged(source);
        },
        onDigest: (value) {
          if (current()) digest = value;
        },
        onProgress: (n, total) {
          if (current()) _progress(n, total);
        },
      );
      if (!current()) return;
      if (_fallback != null && result != null &&
          (digest == null || !result.existsSync())) {
        throw StateError('Missing verified replacement package');
      }
      file = result;
      if (result == null) {
        message = 'An update package is unavailable for this device.'.tl;
      }
    } catch (e, s) {
      if (!current()) return;
      Log.error('App Update', e, s);
      message = 'Could not download the update. Try again.'.tl;
    } finally {
      if (current()) {
        _download = null;
        _needsOffer = ready && !_showingUpdateDialog;
        if (ready) {
          _fallback = null;
        } else {
          _restoreFallback();
        }
        _remember();
        unawaited(_notifyAndroid());
        notifyListeners();
        if (_needsOffer &&
            identical(this, updateTask) &&
            App.rootNavigatorKey.currentContext != null) {
          _offerInstall(release);
        }
      }
    }
  }
}

Future<void> _offerInstall(AppUpdate release) async {
  // Never stack a confirmation over a picker, a lock screen or an installer.
  await Future<void>.delayed(const Duration(milliseconds: 450));
  if (_showingUpdateDialog ||
      !updateTask._needsOffer ||
      updateTask.update != release ||
      !updateTask.ready ||
      updateTask._clearingPackages ||
      updateTask.installing) {
    return;
  }
  if (!UpdateSession.canPrompt) {
    UpdateSession.pendingOffer = () => _offerInstall(release);
    return;
  }
  await showUpdateStatus();
}

Future<void> showUpdateStatus() async {
  final update = updateTask.update;
  final context = App.rootNavigatorKey.currentContext;
  if (update == null ||
      context == null ||
      _showingUpdateDialog ||
      updateTask.installing) {
    return;
  }
  if (updateTask._needsOffer) {
    updateTask._needsOffer = false;
    updateTask._remember();
  }
  UpdateSession.pendingOffer = null;
  _showingUpdateDialog = true;
  try {
    await showDialog<void>(
      context: context,
      builder: (_) => AppUpdateDialog(update, updateTask.packages),
    );
  } finally {
    _showingUpdateDialog = false;
  }
}

class UpdateTaskCard extends StatelessWidget {
  const UpdateTaskCard({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updateTask,
    builder: (context, _) {
      final task = updateTask;
      final release = task.update;
      if (release == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: AppTaskCard(
          title: '${task.status} · v${release.version}',
          detail: task.running
              ? [
                  if (task._source != null) task._source!,
                  if (task._percent != null) '${task._percent}%',
                  task._stats,
                ].where((s) => s.isNotEmpty).join('  ·  ')
              : task.message,
          running: task.running || task.installing,
          progress: task.running
              ? (task._percent == null ? null : task._percent! / 100)
              : null,
          onCancel: task.installing ? null : task.clear,
          action: task.installing || task.running
              ? null
              : TextButton(
                  onPressed: task.ready
                      ? showUpdateStatus
                      : () => task.start(release, task.packages),
                  child: Text(task.ready ? 'Install update'.tl : 'Retry'.tl),
                ),
        ),
      );
    },
  );
}

/// A ready package is reachable from immersive controls without pausing media.
class UpdateReadyAction extends StatelessWidget {
  const UpdateReadyAction({super.key, this.color});
  final Color? color;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updateTask,
    builder: (_, _) => !updateTask.ready
        ? const SizedBox.shrink()
        : IconButton(
            tooltip: 'Update ready'.tl,
            color: color ?? context.colorScheme.primary,
            onPressed: showUpdateStatus,
            icon: const Icon(PhosphorIconsRegular.downloadSimple),
          ),
  );
}
