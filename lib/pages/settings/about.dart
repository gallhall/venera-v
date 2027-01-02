part of 'settings_page.dart';

class AboutSettings extends StatefulWidget {
  const AboutSettings({super.key});

  @override
  State<AboutSettings> createState() => _AboutSettingsState();
}

class _AboutSettingsState extends State<AboutSettings> {
  bool isCheckingUpdate = false;
  bool _hasUpdateTask = updateTask.update != null;

  @override
  void initState() {
    super.initState();
    updateTask.addListener(_syncTaskVisibility);
  }

  void _syncTaskVisibility() {
    final visible = updateTask.update != null;
    if (_hasUpdateTask != visible) {
      setState(() => _hasUpdateTask = visible);
    }
  }

  @override
  void dispose() {
    updateTask.removeListener(_syncTaskVisibility);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppContentWidth(
      maxWidth: 800,
      child: SmoothCustomScrollView(
        slivers: [
          SliverAppbar(title: Text("About".tl)),
          SliverToBoxAdapter(
            child: AppCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    child: ListenableBuilder(
                      listenable: launcherIcons,
                      builder: (_, _) => Image.asset(
                        launcherIcons.current.preview,
                        width: 72,
                        height: 72,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'venera-v',
                    style: ts.s18.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  AppBadge('V${App.version}'),
                  const SizedBox(height: 8),
                  Text(
                    'venera-v is a free and open-source app for comics and videos.'
                        .tl,
                    textAlign: TextAlign.center,
                    style: ts.s14.copyWith(
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          _SettingsGroup(
            children: [
              ListTile(
                key: _Item.checkForUpdates.key,
                title: Text(_Item.checkForUpdates.label),
                trailing: FilledButton(
                  onPressed: isCheckingUpdate
                      ? null
                      : () {
                          setState(() {
                            isCheckingUpdate = true;
                          });
                          checkUpdateUi().then((value) {
                            if (mounted) {
                              setState(() {
                                isCheckingUpdate = false;
                              });
                            }
                          });
                        },
                  child: LoadingButtonChild(
                    isLoading: isCheckingUpdate,
                    color: context.colorScheme.onPrimary,
                    child: Text("Check".tl),
                  ),
                ).minimumHeight(32),
              ),
              if (_hasUpdateTask) const UpdateTaskCard(),
              if (validMirror(mirrorBaseUrl))
                _SelectSetting(
                  item: _Item.updateSource,
                  settingKey: 'updateSource',
                  optionTranslation: {
                    'auto': 'Choose automatically'.tl,
                    'github': 'GitHub',
                    'cloudflare': 'Cloudflare',
                  },
                ),
              _SwitchSetting(
                item: _Item.checkForUpdatesOnStartup,
                settingKey: "checkUpdateOnStart",
              ),
              _SwitchSetting(
                item: _Item.restoreAfterUpdate,
                settingKey: 'restoreAfterUpdate',
              ),
              ListTile(
                leading: const AppIconBox(PhosphorIconsRegular.code, size: 36),
                title: const Text("Github"),
                trailing: const Icon(PhosphorIconsRegular.arrowSquareOut),
                onTap: () {
                  launchUrlString("https://github.com/gallhall/venera-v");
                },
              ),
              ListTile(
                leading: const AppIconBox(
                  PhosphorIconsRegular.paperPlaneTilt,
                  size: 36,
                ),
                title: const Text("Telegram"),
                trailing: const Icon(PhosphorIconsRegular.arrowSquareOut),
                onTap: () {
                  launchUrlString("https://t.me/VeneraV_Updates");
                },
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: SizedBox(height: context.padding.bottom + 16),
          ),
        ],
      ),
    );
  }
}

bool _showingUpdateDialog = false;
int _checkGeneration = 0;

Future<void> checkUpdateUi([
  bool showMessageIfNoUpdate = true,
  bool delay = false,
]) async {
  // Native Windows ARM64 builds are CI fixtures. Other platforms without
  // an installer still show the release notes and the release-page link.
  if (!showMessageIfNoUpdate && Abi.current() == Abi.windowsArm64) return;
  final generation = ++_checkGeneration;
  updateTask.invalidateRecovery();
  bool obsolete() => generation != _checkGeneration;
  if (showMessageIfNoUpdate) UpdateSession.pendingOffer = null;
  var cached = updateTask.update;
  bool changed() =>
      obsolete() ||
      updateTask.update != cached ||
      updateTask.installing ||
      updateTask.running ||
      updateTask._clearingPackages;
  try {
    if (cached != null && (updateTask.running || updateTask.installing)) {
      if (showMessageIfNoUpdate) await showUpdateStatus();
      return;
    }
    final pause = delay
        ? Future<void>.delayed(const Duration(seconds: 2))
        : null;
    final update = await AppUpdate.check(manual: showMessageIfNoUpdate);
    if (changed()) return;
    if (cached == null) {
      await updateTask.recover(latest: update, obsolete: obsolete);
      if (obsolete()) return;
      if (updateTask.ready) cached = updateTask.update;
    }
    if (changed()) return;
    if (cached != null &&
        (update == null || !compareVersion(update.version, cached.version))) {
      if (showMessageIfNoUpdate) await showUpdateStatus();
      return;
    }
    if (update == null) {
      if (showMessageIfNoUpdate) {
        App.rootContext.showMessage(message: 'No new version available'.tl);
      }
      return;
    }
    if (pause != null) await pause;
    if (_showingUpdateDialog || changed()) return;
    final packages = await update.devicePackages();
    if (_showingUpdateDialog || changed()) return;
    if (cached != null) {
      if (packages.isEmpty) {
        App.rootNavigatorKey.currentContext?.showMessage(
          message: 'An update package is unavailable for this device.'.tl,
        );
        return;
      }
      if (!updateTask.ready) updateTask.clear();
    }
    await _presentRelease(update, packages, automatic: !showMessageIfNoUpdate);
  } catch (e, s) {
    if (obsolete()) return;
    Log.error('Check Update', e, s);
    if (cached == null) {
      await updateTask.recover(obsolete: obsolete);
      if (obsolete()) return;
      if (showMessageIfNoUpdate && updateTask.ready) {
        await showUpdateStatus();
        return;
      }
    }
    if (showMessageIfNoUpdate && cached != null && !changed()) {
      await showUpdateStatus();
    }
    if (showMessageIfNoUpdate) {
      App.rootNavigatorKey.currentContext?.showMessage(
        message: 'Could not check for updates. Try again.'.tl,
      );
    }
  }
}

Future<void> _presentRelease(
  AppUpdate update,
  List<String> packages, {
  required bool automatic,
}) async {
  final current = updateTask.update;
  if (_showingUpdateDialog || updateTask.installing || updateTask.running ||
      (current != null &&
          (!updateTask.ready || !compareVersion(update.version, current.version)))) {
    return;
  }
  if (automatic && !UpdateSession.canPrompt) {
    UpdateSession.pendingOffer = () =>
        _presentRelease(update, packages, automatic: true);
    return;
  }
  final context = App.rootNavigatorKey.currentContext;
  if (context == null || !context.mounted) return;
  UpdateSession.pendingOffer = null;
  _showingUpdateDialog = true;
  try {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AppUpdateDialog(update, packages),
    );
  } finally {
    _showingUpdateDialog = false;
  }
}

class AppUpdateDialog extends StatefulWidget {
  const AppUpdateDialog(this.update, this.packages, {super.key});

  final AppUpdate update;
  final List<String> packages;

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  bool _busy = false;
  final _notesToken = CancelToken();
  late Future<String?> _notes = widget.update.loadReleaseNotes(_notesToken);
  String? _message;
  bool get _portable =>
      Platform.isWindows && _file?.path.endsWith('.zip') == true;
  File? get _file =>
      updateTask.update == widget.update ? updateTask.file : null;

  @override
  void dispose() {
    _notesToken.cancel();
    super.dispose();
  }

  Future<void> _update() async {
    final file = _file;
    if (_busy ||
        updateTask._clearingPackages ||
        updateTask.installing ||
        updateTask.running) {
      return;
    }
    if (file == null) {
      if (Navigator.canPop(context)) {
        Navigator.pop(context);
        App.rootNavigatorKey.currentContext?.showMessage(
          message: 'Downloading in the background. See Home for progress.'.tl,
        );
      }
      await updateTask.start(widget.update, widget.packages);
      return;
    }
    setState(() => _busy = true);
    updateTask._change(() {
      updateTask.installing = true;
      updateTask.message = null;
    });
    _message = null;
    try {
      final digest = updateTask.digest;
      if (digest == null ||
          !await file.exists() ||
          (await sha256.bind(file.openRead()).first).toString() != digest) {
        updateTask.file = null;
        updateTask._remember();
        _message = 'Could not download the update. Try again.'.tl;
        return;
      }
      if (!mounted) return;
      await UpdateSession.prepare(widget.update.version);
      if (!mounted) {
        UpdateSession.discard();
        return;
      }
      if (_portable) {
        if (!await restartPortable(file, digest, widget.update.version)) {
          UpdateSession.discard();
          _message = 'Wait for WebDAV to finish, then try again.'.tl;
        }
      } else {
        await _openPackage(file);
      }
    } catch (e, s) {
      UpdateSession.discard();
      Log.error('App Update', e, s);
      _message = _portable
          ? 'Automatic update failed. Open the folder to extract the ZIP manually.'
                .tl
          : 'Could not open the update package. Try again.'.tl;
    } finally {
      updateTask._change(() {
        updateTask.installing = false;
        updateTask.message = _message;
      });
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openPackage(File file) async {
    if (Platform.isAndroid) {
      final opened = await appUpdateChannel.invokeMethod<bool>(
        'installApk',
        file.path,
      );
      if (opened != true) UpdateSession.discard();
      _message = opened == true
          ? 'Complete the update in the system installer.'.tl
          : 'Allow this app to install updates in Android settings, then tap Install update again.'
                .tl;
      return;
    }
    if (Platform.isIOS) {
      final box = context.findRenderObject() as RenderBox;
      await share.SharePlus.instance.share(
        share.ShareParams(
          files: [share.XFile(file.path)],
          sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
        ),
      );
      _message = 'Use your signing tool to install the downloaded IPA.'.tl;
      return;
    }
    if (file.path.endsWith('.pkg.tar.zst') ||
        file.path.endsWith('.zip') ||
        !await _openExternal(file.uri)) {
      if (!await _openExternal(file.parent.uri)) {
        throw StateError('Could not open the package folder');
      }
      _message = 'The update package is in the opened folder.'.tl;
      return;
    }
    _message = Platform.isMacOS
        ? 'Quit venera-v, then drag the app from the disk image to Applications.'
              .tl
        : 'Complete the update in the system installer.'.tl;
  }

  Future<bool> _openExternal(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on PlatformException catch (e, s) {
      Log.error('App Update', e, s);
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: updateTask,
      builder: (context, _) => _dialog(context),
    );
  }

  Widget _dialog(BuildContext context) {
    final file = _file;
    final downloading = updateTask.running;
    final action = file == null
        ? 'Download update'
        : _portable
        ? 'Restart and update'
        : Platform.isIOS
        ? 'Share update package'
        : Platform.isAndroid
        ? 'Install update'
        : 'Open update package';

    return PopScope(
      canPop: !_busy,
      child: ContentDialog(
        title: file != null
            ? 'Update ready'.tl
            : downloading
            ? updateTask.status
            : 'New version available'.tl,
        dismissible: !_busy,
        pinHeader: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Version @v is available.'.tlParams({'v': widget.update.version}),
            ),
            if (!_busy && !downloading && file == null) ...[
              const SizedBox(height: 16),
              Text(
                'Release notes'.tl,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              _UpdateNotes(
                notes: _notes,
                retry: () => setState(() {
                  _notes = widget.update.loadReleaseNotes(_notesToken);
                }),
              ),
            ],
            if (widget.packages.isEmpty) ...[
              const SizedBox(height: 8),
              Text('An update package is unavailable for this device.'.tl),
            ] else if (Platform.isIOS && file == null && !_busy) ...[
              const SizedBox(height: 8),
              Text('Use your signing tool to install the downloaded IPA.'.tl),
            ],
            if (file != null && !_busy)
              Text(
                _portable
                    ? 'Restart to update. Active downloads will be paused.'.tl
                    : 'The update is verified. Install now?'.tl,
              ),
            if (_busy) const AppAnimatedProgress(),
            if (downloading) Text(updateTask._stats),
            if (_message == null &&
                updateTask.update == widget.update &&
                updateTask.message != null)
              Text(updateTask.message!),
            if (_message case final message?) ...[
              const SizedBox(height: 8),
              Text(message),
            ],
          ],
        ).paddingHorizontal(24),
        actions: [
          if (!_busy && (downloading || file != null))
            TextButton(
              onPressed: () => Navigator.maybePop(context),
              child: Text('Later'.tl),
            ),
          if (downloading)
            TextButton(
              onPressed: () {
                updateTask.clear();
                Navigator.maybePop(context);
              },
              child: Text('Cancel'.tl),
            ),
          if (!_busy && _portable)
            TextButton(
              onPressed: () => _openExternal(file!.parent.uri),
              child: Text('Open folder'.tl),
            )
          else if (!_busy && file == null && !downloading)
            TextButton(
              onPressed: () async {
                if (!await _openExternal(widget.update.releasePage) &&
                    context.mounted) {
                  context.showMessage(
                    message: 'Could not open the release page.'.tl,
                  );
                }
              },
              child: Text('Release page'.tl),
            ),
          if (widget.packages.isNotEmpty && !downloading)
            FilledButton(
              onPressed: _busy ? null : _update,
              child: Text(action.tl),
            ),
        ],
      ),
    );
  }
}

class _UpdateNotes extends StatelessWidget {
  const _UpdateNotes({required this.notes, required this.retry});

  final Future<String?> notes;
  final VoidCallback retry;

  static final _divider = RegExp(r'^\|(?:\s*:?-{3,}:?\s*\|)+$');

  String _withoutInstallTable(String body) {
    final lines = const LineSplitter().convert(body);
    final header = RegExp(
      r'^\|\s*(?:平台\s*\|\s*文件|Platform\s*\|\s*File)\s*\|$',
      caseSensitive: false,
    );
    final install = RegExp(
      r'^#{1,6} +(?:安装|Installation|Install)$',
      caseSensitive: false,
    );
    for (var i = 0; i + 1 < lines.length; i++) {
      if (!header.hasMatch(lines[i].trim()) ||
          !_divider.hasMatch(lines[i + 1].trim())) {
        continue;
      }
      var end = i + 2;
      while (end < lines.length && lines[end].trimLeft().startsWith('|')) {
        end++;
      }
      final after = lines.skip(end).join('\n').trimLeft();
      var before = lines.take(i).join('\n').trimRight();
      if (after.isEmpty || after.startsWith('#')) {
        final last = before.lastIndexOf('\n') + 1;
        if (install.hasMatch(before.substring(last).trim())) {
          before = before.substring(0, last).trimRight();
        }
      }
      return [before, after].where((part) => part.isNotEmpty).join('\n\n');
    }
    return body;
  }

  // Render locally, without opening links or fetching Markdown images.
  TextSpan _format(String body) {
    final spans = <TextSpan>[];
    final heading = RegExp(r'^#{1,6} +');
    final code = RegExp(r'`([^`]+)`');
    for (var line in const LineSplitter().convert(body)) {
      if (_divider.hasMatch(line.trim())) continue;
      final title = heading.hasMatch(line);
      line = line
          .replaceFirst(heading, '')
          .replaceFirst(RegExp(r'^[-*] '), '• ');
      line = line.replaceAllMapped(code, (match) => match[1]!);
      if (line.startsWith('|') && line.endsWith('|')) {
        line = line
            .substring(1, line.length - 1)
            .split('|')
            .map((cell) => cell.trim())
            .join('　');
      }
      spans.add(
        TextSpan(
          text: spans.isEmpty ? line : '\n$line',
          style: title ? const TextStyle(fontWeight: FontWeight.w700) : null,
        ),
      );
    }
    return TextSpan(children: spans);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: notes,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const LinearProgressIndicator(minHeight: 2);
        }
        if (snapshot.hasError) {
          return Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Could not load release notes.'.tl),
              TextButton(onPressed: retry, child: Text('Retry'.tl)),
            ],
          );
        }
        final body = _withoutInstallTable(snapshot.data ?? '');
        if (body.isEmpty) return Text('No release notes for this version.'.tl);
        return SelectableText.rich(
          _format(body),
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.55),
        );
      },
    );
  }
}
