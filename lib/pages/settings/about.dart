part of 'settings_page.dart';

class AboutSettings extends StatefulWidget {
  const AboutSettings({super.key});

  @override
  State<AboutSettings> createState() => _AboutSettingsState();
}

class _AboutSettingsState extends State<AboutSettings> {
  bool isCheckingUpdate = false;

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
              ListTile(
                leading: const AppIconBox(PhosphorIconsRegular.code, size: 36),
                title: const Text("Github"),
                trailing: const Icon(PhosphorIconsRegular.arrowSquareOut),
                onTap: () {
                  launchUrlString("https://github.com/gallhall/venera-v");
                },
              ),
              ListTile(
                leading: const AppIconBox(PhosphorIconsRegular.paperPlaneTilt, size: 36),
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

Future<void> checkUpdateUi([
  bool showMessageIfNoUpdate = true,
  bool delay = false,
]) async {
  try {
    final update = await AppUpdate.check();
    if (update == null) {
      if (showMessageIfNoUpdate) {
        App.rootContext.showMessage(message: 'No new version available'.tl);
      }
      return;
    }
    if (delay) await Future<void>.delayed(const Duration(seconds: 2));
    if (_showingUpdateDialog) return;
    final packages = await update.devicePackages();
    final context = App.rootNavigatorKey.currentContext;
    if (context == null || !context.mounted || _showingUpdateDialog) return;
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
  } catch (e, s) {
    Log.error('Check Update', e, s);
    if (showMessageIfNoUpdate) {
      App.rootNavigatorKey.currentContext?.showMessage(
        message: 'Could not check for updates. Try again.'.tl,
      );
    }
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
  CancelToken? _download;
  final _notesToken = CancelToken();
  late Future<String?> _notes = widget.update.loadReleaseNotes(_notesToken);
  int? _percent;
  bool _probing = false;
  String? _source;
  String _stats = '';
  final _elapsed = Stopwatch();
  int _lastRefresh = 0;

  void _sourceChanged(UpdateSource? source) {
    if (!mounted || _download?.isCancelled != false) return;
    setState(() {
      if (_source != null || source == null || !_probing) {
        _elapsed..reset()..start();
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
  }

  void _progress(int received, int total) {
    final ms = _elapsed.elapsedMilliseconds;
    if (!mounted || _download?.isCancelled != false ||
        (ms - _lastRefresh < 250 && received != total)) {
      return;
    }
    _lastRefresh = ms;
    String mb(int bytes) => (bytes / 1000000).toStringAsFixed(1);
    setState(() {
      _percent = (received * 100 ~/ total).clamp(0, 100);
      _stats = '${mb(received)} / ${mb(total)} MB';
      if (ms > 0) _stats += '  ·  ${mb(received * 1000 ~/ ms)} MB/s';
    });
  }

  File? _file;
  String? _digest;
  String? _message;

  bool get _portable =>
      Platform.isWindows && _file?.path.endsWith('.zip') == true;

  @override
  void dispose() {
    _notesToken.cancel();
    _download?.cancel();
    super.dispose();
  }

  Future<void> _update() async {
    final needsDownload = _file?.existsSync() != true;
    final token = needsDownload ? CancelToken() : null;
    setState(() {
      if (needsDownload) {
        _file = null;
        _digest = null;
      }
      _busy = true;
      _source = null;
      _probing = false;
      _download = token;
      _percent = null;
      _message = null;
    });
    try {
      if (token != null) {
        _file = await widget.update.download(
          packageNames: widget.packages,
          cancelToken: token,
          preference: normalizeUpdateSource(appdata.settings['updateSource']),
          onSource: _sourceChanged,
          onDigest: (digest) => _digest = digest,
          onProgress: _progress,
        );
        if (!mounted || token.isCancelled) return;
        setState(() => _download = null);
        if (_portable) {
          _message = 'Restart to update. Active downloads will be paused.'.tl;
          return;
        }
      }
      if (_file case final file?) {
        if (_portable) {
          if (!await restartPortable(file, _digest!, widget.update.version)) {
            _message = 'Wait for WebDAV to finish, then try again.'.tl;
          }
        } else {
          await _openPackage(file);
        }
      } else {
        _message = 'An update package is unavailable for this device.'.tl;
      }
    } catch (e, s) {
      if (token?.isCancelled != true || token?.cancelError?.error != null) {
        Log.error('App Update', e, s);
        if (_portable && token == null) {
          if (e is FormatException) {
            _file = null;
            _message = 'Could not download the update. Try again.'.tl;
          } else {
            _message =
                'Automatic update failed. Open the folder to extract the ZIP manually.'
                    .tl;
          }
          return;
        }
        _message = token != null && _download != null
            ? 'Could not download the update. Try again.'.tl
            : 'Could not open the update package. Try again.'.tl;
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _download = null;
        });
      }
    }
  }

  Future<void> _openPackage(File file) async {
    if (Platform.isAndroid) {
      final opened = await appUpdateChannel.invokeMethod<bool>(
        'installApk',
        file.path,
      );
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
    final file = _file;
    final downloading = _download != null;
    final percent = _percent;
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
        title: 'New version available'.tl,
        dismissible: !_busy,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Version @v is available.'.tlParams({'v': widget.update.version}),
            ),
            if (!_busy && file == null) ...[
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
            if (_busy) ...[
              const SizedBox(height: 12),
              if (!downloading && _portable)
                Text('Verifying and extracting the update…'.tl),
              if (downloading && _probing)
                Text('Selecting the fastest download source…'.tl),
              if (downloading && _source != null)
                Text("${'Downloading update'.tl} · $_source"),
              LinearProgressIndicator(
                value: downloading && percent != null ? percent / 100 : null,
              ),
              if (downloading && percent != null) Text('$percent%  ·  $_stats'),
            ],
            if (_message case final message?) ...[
              const SizedBox(height: 8),
              Text(message),
            ],
          ],
        ).paddingHorizontal(24),
        actions: [
          if (downloading)
            TextButton(
              onPressed: _download?.isCancelled == true
                  ? null
                  : () {
                      setState(() => _download?.cancel());
                    },
              child: Text('Cancel'.tl),
            ),
          if (!_busy && _portable)
            TextButton(
              onPressed: () => _openExternal(file!.parent.uri),
              child: Text('Open folder'.tl),
            )
          else if (!_busy)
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
          if (widget.packages.isNotEmpty)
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
