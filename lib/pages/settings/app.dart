part of 'settings_page.dart';

class AppSettings extends StatefulWidget {
  const AppSettings._(this._category);

  final _SettingsCategory _category;

  @override
  State<AppSettings> createState() => _AppSettingsState();
}

class _AppSettingsState extends State<AppSettings> {
  Future<void> editBtGroups() async {
    var draft = appdata.settings['btPreferredGroups'] as String;
    var value = await showDialog<String>(
      context: context,
      builder: (context) => ContentDialog(
        title: 'BT preferred release groups'.tl,
        content: TextFormField(
          initialValue: draft,
          onChanged: (value) => draft = value,
          minLines: 3,
          maxLines: 6,
          decoration: InputDecoration(
            hintText:
                'Groups in priority order, separated by commas or newlines; /regex/ supported'
                    .tl,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel'.tl),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, draft),
            child: Text('Confirm'.tl),
          ),
        ],
      ),
    );
    if (value != null) {
      appdata.settings['btPreferredGroups'] = value;
      appdata.saveData();
      if (mounted) {
        setState(() {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppContentWidth(
      maxWidth: 800,
      child: SmoothCustomScrollView(
        slivers: [
          SliverAppbar(title: Text(widget._category.title.tl)),
          _SettingsGroup(
            icon: widget._category == _SettingsCategory.video ? PhosphorIconsRegular.videoCamera : null,
            title: widget._category == _SettingsCategory.video
                ? 'BT playback'.tl
                : null,
            children: switch (widget._category) {
              _SettingsCategory.downloads => [
                if (_Item.downloadBtOnlyOnWiFi.visible())
                  _SwitchSetting(
                    item: _Item.downloadBtOnlyOnWiFi,
                    settingKey: 'btDownloadWifiOnly',
                  ),
                _SliderSetting(
                  item: _Item.downloadThreads,
                  settingsIndex: 'downloadThreads',
                  interval: 1,
                  min: 1,
                  max: 16,
                ),
                _SwitchSetting(
                  item: _Item.downloadAutoRetry,
                  subtitle: 'Retry failed downloads automatically up to 3 times'.tl,
                  settingKey: 'downloadAutoRetry',
                ),
                if (_Item.closingWindowDuringDownloads.visible())
                  _SelectSetting(
                    item: _Item.closingWindowDuringDownloads,
                    settingKey: 'desktopDownloadClose',
                    optionTranslation: {
                      'ask': 'Ask'.tl,
                      'minimize': 'Minimize to tray'.tl,
                      'quit': 'Quit (pause downloads)'.tl,
                    },
                  ),
              ],
              _SettingsCategory.storage => [
                ListTile(
                  key: _Item.storagePathForLocalComics.key,
                  title: Text(_Item.storagePathForLocalComics.label),
                  subtitle: Text(LocalManager().path, softWrap: false),
                  trailing: IconButton(
                    tooltip: 'Copy'.tl,
                    icon: const Icon(PhosphorIconsRegular.copy),
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(text: LocalManager().path),
                      );
                      context.showMessage(
                        kind: ToastKind.success,
                        message: "Path copied to clipboard".tl,
                      );
                    },
                  ),
                ),
                _CallbackSetting(
                  item: _Item.setNewStoragePath,
                  actionTitle: "Set".tl,
                  callback: () async {
                    var result = await pickStorageDirectory();
                    if (result == null) return;
                    var loadingDialog = showLoadingDialog(
                      App.rootContext,
                      barrierDismissible: false,
                      allowCancel: false,
                    );
                    var res = await LocalManager().setNewPath(result);
                    loadingDialog.close();
                    if (res != null) {
                      context.showMessage(message: res);
                    } else {
                      context.showMessage(kind: ToastKind.success, message: "Path set successfully".tl);
                      setState(() {});
                    }
                  },
                ),
                _CallbackSetting(
                  item: _Item.storageAndCache,
                  subtitle: "View and clear every cache in one place".tl,
                  actionTitle: "Open".tl,
                  callback: () =>
                      showSubPage(context, const StorageCachePage()),
                ),
              ],
              _SettingsCategory.transfer => [
                _CallbackSetting(
                  item: _Item.exportAppData,
                  callback: () async {
                    final controller = showLoadingDialog(context);
                    try {
                      await exportAppData(
                        (file) => saveFile(filename: 'data.venera', file: file),
                        sync: false,
                      );
                    } catch (error, stack) {
                      Log.error('Export data', error, stack);
                      if (context.mounted) {
                        context.showMessage(
                          kind: ToastKind.error,
                          message: 'Failed to export data'.tl,
                        );
                      }
                    } finally {
                      controller.close();
                    }
                  },
                  actionTitle: 'Export'.tl,
                ),
                _CallbackSetting(
                  item: _Item.importAppData,
                  callback: () async {
                    final file = await selectFile(ext: ['venera', 'picadata']);
                    if (file == null || !context.mounted) return;
                    final isPica = file.name.toLowerCase().endsWith(
                      '.picadata',
                    );
                    if (!isPica) {
                      var confirmed = false;
                      await showConfirmDialog(
                        context: context,
                        title: 'Restore Full Backup'.tl,
                        content:
                            'Replace the data on this device with this full backup?'
                                .tl,
                        onConfirm: () => confirmed = true,
                      );
                      if (!confirmed || !context.mounted) return;
                    }
                    final controller = showLoadingDialog(context);
                    try {
                      await AppCaches().withTemporaryDirectory((
                        temporary,
                      ) async {
                        final cacheFile = temporary.joinFile('backup');
                        await file.saveTo(cacheFile.path);
                        if (isPica) {
                          await importPicaData(cacheFile);
                        } else {
                          await importAppData(cacheFile);
                        }
                      });
                      if (context.mounted) {
                        context.showMessage(kind: ToastKind.success, message: 'Done'.tl);
                      }
                    } catch (e, s) {
                      Log.error('Import data', e.toString(), s);
                      if (context.mounted) {
                        context.showMessage(
                          kind: ToastKind.error,
                          message: 'Failed to import data'.tl,
                        );
                      }
                    } finally {
                      controller.close();
                      App.forceRebuild();
                    }
                  },
                  actionTitle: 'Import'.tl,
                ),
              ],
              _SettingsCategory.bangumi => [
                ListenableBuilder(
                  listenable: BangumiManager(),
                  builder: (context, _) {
                    var user = BangumiManager().isLoggedIn
                        ? BangumiManager().user
                        : null;
                    return AppAccountTile(
                      title: "Bangumi Account".tl,
                      status: user?.displayName ?? "Not logged in".tl,
                      actionLabel: (user == null ? "Log in" : "Log out").tl,
                      onAction: user == null
                          ? () => showBangumiLoginDialog(context)
                          : () => showConfirmDialog(
                              context: context,
                              title: "Log out".tl,
                              content: "Log out of Bangumi?".tl,
                              onConfirm: BangumiManager().logout,
                            ),
                    );
                  },
                ),
                _SwitchSetting(
                  item: _Item.syncProgressAutomatically,
                  subtitle:
                      "Mark episodes and chapters on Bangumi once they are finished"
                          .tl,
                  settingKey: "bangumiAutoSync",
                ),
                _SwitchSetting(
                  item: _Item.showAiringScheduleOnHomePage,
                  subtitle: "Only when a video source is installed".tl,
                  settingKey: "showBangumiCalendar",
                ),
                _SwitchSetting(
                  item: _Item.bangumiUpdateReminders,
                  subtitle: "Remind in-app when anime you are watching air today".tl,
                  settingKey: "bangumiUpdateReminders",
                ),
                ListTile(
                  title: Text('Advanced network settings'.tl),
                  subtitle: const Text('ECH · DNS · API'),
                  trailing: const Icon(PhosphorIconsRegular.caretRight),
                  onTap: () => context.to(
                    () => const Material(
                      child: AppSettings._(_SettingsCategory.bangumiNetwork),
                    ),
                  ),
                ),
              ],
              _SettingsCategory.bangumiNetwork => [
                _SelectSetting(
                  item: _Item.bangumiEchMode,
                  settingKey: 'bangumiEchMode',
                  optionTranslation: {
                    'off': 'Off'.tl,
                    'doh': 'DNS over HTTPS'.tl,
                    'manual': 'Manual ECH config'.tl,
                  },
                  help:
                      "Encrypted access to resist targeted blocking; automatically falls back on failure"
                          .tl,
                ),
                _CallbackSetting(
                  item: _Item.bangumiEchDohUrl,
                  actionTitle: "Edit".tl,
                  callback: () => showInputDialog(
                    context: context,
                    title: "Bangumi ECH DoH URL".tl,
                    hintText: "https://dns.alidns.com/resolve",
                    initialValue:
                        appdata.settings['bangumiEchDohUrl'] as String? ?? '',
                    onConfirm: (value) {
                      var uri = Uri.tryParse(value.trim());
                      if (uri == null ||
                          !uri.hasAuthority ||
                          !['http', 'https'].contains(uri.scheme) ||
                          uri.userInfo.isNotEmpty) {
                        return "Invalid API address".tl;
                      }
                      appdata.settings['bangumiEchDohUrl'] = value.trim();
                      appdata.saveData();
                      return null;
                    },
                  ),
                ),
                _CallbackSetting(
                  item: _Item.bangumiManualEchConfig,
                  actionTitle: "Edit".tl,
                  callback: () => showInputDialog(
                    context: context,
                    title: "Bangumi manual ECH config".tl,
                    hintText: "Base64 ECHConfigList".tl,
                    initialValue:
                        appdata.settings['bangumiEchConfig'] as String? ?? '',
                    onConfirm: (value) {
                      appdata.settings['bangumiEchConfig'] = value.trim();
                      appdata.saveData();
                      return null;
                    },
                  ),
                ),
                _CallbackSetting(
                  item: _Item.bangumiImageReverseProxy,
                  actionTitle: "Edit".tl,
                  callback: () => showInputDialog(
                    context: context,
                    title: "Bangumi image reverse proxy".tl,
                    hintText: "Empty uses official images".tl,
                    initialValue:
                        appdata.settings['bangumiImageBase'] as String? ?? '',
                    onConfirm: (value) {
                      var uri = Uri.tryParse(value.trim());
                      if (value.trim().isNotEmpty &&
                          (uri == null ||
                              !uri.hasAuthority ||
                              !['http', 'https'].contains(uri.scheme) ||
                              uri.userInfo.isNotEmpty)) {
                        return "Invalid API address".tl;
                      }
                      appdata.settings['bangumiImageBase'] = value.trim();
                      appdata.saveData();
                      return null;
                    },
                  ),
                ),
                _CallbackSetting(
                  item: _Item.bangumiApiAddress,
                  actionTitle: "Edit".tl,
                  callback: () => showInputDialog(
                    context: context,
                    title: "Bangumi API address".tl,
                    initialValue:
                        appdata.settings['bangumiApiBase'] as String? ?? '',
                    onConfirm: (value) {
                      var uri = Uri.tryParse(value.trim());
                      if (uri == null ||
                          !uri.hasAuthority ||
                          !['http', 'https'].contains(uri.scheme)) {
                        return "Invalid API address".tl;
                      }
                      appdata.settings['bangumiApiBase'] = value.trim();
                      appdata.saveData();
                      BangumiManager().resetApi();
                      return null;
                    },
                  ),
                ),
                _CallbackSetting(
                  item: _Item.bangumiNextApiAddress,
                  actionTitle: "Edit".tl,
                  callback: () => showInputDialog(
                    context: context,
                    title: "Bangumi next API address".tl,
                    initialValue:
                        appdata.settings['bangumiNextApiBase'] as String? ?? '',
                    onConfirm: (value) {
                      var uri = Uri.tryParse(value.trim());
                      if (uri == null ||
                          !uri.hasAuthority ||
                          !['http', 'https'].contains(uri.scheme)) {
                        return "Invalid API address".tl;
                      }
                      appdata.settings['bangumiNextApiBase'] = value.trim();
                      appdata.saveData();
                      BangumiManager().resetApi();
                      return null;
                    },
                  ),
                ),
              ],
              _SettingsCategory.bilibili => [
                const BilibiliAccountButton.settings(),
              ],
              _SettingsCategory.video => [
                for (var entry in {
                  'btDownloadLimitKB': _Item.btDownloadLimit,
                  'btUploadLimitKB': _Item.btUploadLimit,
                  if (_Item.btMeteredUploadLimit.visible())
                    'btMeteredUploadLimitKB': _Item.btMeteredUploadLimit,
                }.entries)
                  _SelectSetting(
                    item: entry.value,
                    settingKey: entry.key,
                    optionTranslation: {
                      if (entry.key == 'btMeteredUploadLimitKB')
                        '10': '10 KB/s',
                      '0': 'Unlimited'.tl,
                      '128': '128 KB/s',
                      '512': '512 KB/s',
                      '1024': '1 MB/s',
                      '2048': '2 MB/s',
                      '5120': '5 MB/s',
                      '10240': '10 MB/s',
                    },
                  ),
                _CallbackSetting(
                  item: _Item.btPreferredReleaseGroups,
                  subtitle: appdata.settings['btPreferredGroups'] as String,
                  callback: editBtGroups,
                  actionTitle: 'Edit'.tl,
                ),
                _SelectSetting(
                  item: _Item.btPreferredResolution,
                  settingKey: 'btPreferredResolution',
                  optionTranslation: {
                    'any': 'Any'.tl,
                    '2160': '2160P',
                    '1080': '1080P',
                    '720': '720P',
                  },
                ),
                _SelectSetting(
                  item: _Item.btPreferredSubtitles,
                  settingKey: 'btPreferredSubtitles',
                  optionTranslation: {
                    'any': 'Any'.tl,
                    'simplified': 'Simplified Chinese'.tl,
                    'traditional': 'Traditional Chinese'.tl,
                    'both': 'Simplified and traditional Chinese'.tl,
                  },
                ),
                _SwitchSetting(
                  item: _Item.showReleasesWithoutChineseSubtitles,
                  settingKey: 'btShowRaw',
                ),
                _SwitchSetting(
                  item: _Item.blockUploadsToLeechingClients,
                  settingKey: 'btBlockLeechers',
                ),
                _SwitchSetting(
                  item: _Item.keepDownloadedTorrents,
                  settingKey: 'btKeepFiles',
                ),
              ],
              _SettingsCategory.language => [
                _SelectSetting(
                  item: _Item.language,
                  settingKey: "language",
                  optionTranslation: {
                    "system": "Follow system".tl,
                    "zh-CN": "简体中文",
                    "zh-TW": "繁體中文",
                    "en-US": "English",
                  },
                  onChanged: () {
                    App.forceRebuild();
                  },
                ),
              ],
              _SettingsCategory.privacy => [
                _SwitchSetting(
                  item: _Item.authorizationRequired,
                  settingKey: "authorizationRequired",
                  onChanged: () async {
                    var current = appdata.settings['authorizationRequired'];
                    if (current) {
                      final auth = LocalAuthentication();
                      final bool canAuthenticateWithBiometrics =
                          await auth.canCheckBiometrics;
                      final bool canAuthenticate =
                          canAuthenticateWithBiometrics ||
                          await auth.isDeviceSupported();
                      if (!canAuthenticate) {
                        context.showMessage(
                          message: "Biometrics not supported".tl,
                        );
                        setState(() {
                          appdata.settings['authorizationRequired'] = false;
                        });
                        appdata.saveData();
                        return;
                      }
                    }
                  },
                ),
              ],
              _ => throw StateError(
                'Unexpected settings page: ${widget._category}',
              ),
            },
          ),
          SliverToBoxAdapter(
            child: SizedBox(height: context.padding.bottom + 16),
          ),
        ],
      ),
    );
  }
}

class LogsPage extends StatefulWidget {
  const LogsPage({super.key});

  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  String logLevelToShow = "all";

  @override
  Widget build(BuildContext context) {
    var logToShow = logLevelToShow == "all"
        ? Log.logs
        : Log.logs.where((log) => log.level.name == logLevelToShow).toList();
    return Scaffold(
      appBar: Appbar(
        title: Text("Logs".tl),
        actions: [
          IconButton(
            tooltip: 'Filter'.tl,
              onPressed: () => setState(() {
                    showMenuX(context,
                      Offset(context.width, context.padding.top + kToolbarHeight), [
                        for (final level in ['all', 'info', 'warning', 'error'])
                          MenuEntry(text: level.tl,
                            onClick: () => setState(() => logLevelToShow = level)),
                      ]);
              }),
              icon: const Icon(PhosphorIconsRegular.funnelSimple)
          ),
          IconButton(
            tooltip: 'More'.tl,
              onPressed: () => setState(() {
                    showMenuX(context,
                      Offset(context.width, context.padding.top + kToolbarHeight), [
                        MenuEntry(text: "Clear".tl,
                          onClick: () => setState(() => Log.clear())),
                        MenuEntry(text: "Disable Length Limitation".tl,
                          onClick: () {
                            Log.ignoreLimitation = true;
                            context.showMessage(message: "Only valid for this run".tl);
                          }),
                        MenuEntry(text: "Export".tl,
                          onClick: () => saveLog(Log().toString())),
                        MenuEntry(text: "Previous Run".tl,
                          onClick: () => context.to(() => const _PreviousRunLogPage())),
                      ]);
                  }),
              icon: const Icon(PhosphorIconsRegular.dotsThree))
        ],
      ),
      body: ListView.builder(
        reverse: true,
        controller: ScrollController(),
        itemCount: logToShow.length,
        itemBuilder: (context, index) {
          index = logToShow.length - index - 1;
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SelectionArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          borderRadius:
                              const BorderRadius.all(Radius.circular(AppRadius.lg)),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(5, 0, 5, 1),
                          child: Text(logToShow[index].title),
                        ),
                      ),
                      const SizedBox(
                        width: 3,
                      ),
                      Container(
                        decoration: BoxDecoration(
                          color: [
                            Theme.of(context).colorScheme.error,
                            Theme.of(context).colorScheme.errorContainer,
                            Theme.of(context).colorScheme.primaryContainer
                          ][logToShow[index].level.index],
                          borderRadius:
                              const BorderRadius.all(Radius.circular(AppRadius.lg)),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(5, 0, 5, 1),
                          child: Text(
                            logToShow[index].level.name,
                            style: TextStyle(
                                color: logToShow[index].level.index == 0
                                    ? Colors.white
                                    : Colors.black),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(logToShow[index].content),
                  Text(logToShow[index].time
                      .toString()
                      .replaceAll(RegExp(r"\.\w+"), "")),
                  TextButton(
                    onPressed: () {
                      Clipboard.setData(
                          ClipboardData(text: logToShow[index].content));
                    },
                    child: Text("Copy".tl),
                  ),
                  const Divider(),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void saveLog(String log) async {
    saveFile(data: utf8.encode(log), filename: 'log.txt');
  }
}

/// The log of the previous run, e.g. of one that died while starting: its
/// end, the whole of it once exported.
class _PreviousRunLogPage extends StatelessWidget {
  const _PreviousRunLogPage();

  static const _shownBytes = 256 * 1024;

  @override
  Widget build(BuildContext context) {
    var file = Log.previousRunFile;
    var length = file.existsSync() ? file.lengthSync() : 0;
    String? text;
    if (length > 0) {
      var raf = file.openSync();
      try {
        raf.setPositionSync(length > _shownBytes ? length - _shownBytes : 0);
        text = utf8.decode(raf.readSync(_shownBytes), allowMalformed: true);
      } finally {
        raf.closeSync();
      }
    }
    return Scaffold(
      appBar: Appbar(
        title: Text("Previous Run".tl),
        actions: [
          if (text != null)
            IconButton(
              icon: const Icon(PhosphorIconsRegular.fileArrowDown),
              tooltip: "Export".tl,
              onPressed: () => saveFile(
                data: file.readAsBytesSync(),
                filename: 'log_previous_run.txt',
              ),
            ),
        ],
      ),
      body: text == null
          ? Center(child: Text("No log of a previous run".tl))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (length > _shownBytes)
                    Text(
                      "Only the end of the log is shown, export it for all of it"
                          .tl,
                      style: ts.s12,
                    ).paddingBottom(8),
                  SelectableText(text),
                ],
              ),
            ),
    );
  }
}

class WebdavSettings extends StatefulWidget {
  const WebdavSettings({super.key});

  @override
  State<WebdavSettings> createState() => _WebdavSettingsState();
}

class _WebdavSettingsState extends State<WebdavSettings> {
  String url = "";
  String user = "";
  String pass = "";
  String disableSync = "";

  bool autoSync = false;

  bool working = false;

  bool get hasAccount =>
      url.trim().isNotEmpty && user.trim().isNotEmpty && pass.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (appdata.settings['webdav'] is! List) {
      appdata.settings['webdav'] = [];
    }
    if (appdata.settings['disableSyncFields'].trim().isNotEmpty) {
      disableSync = appdata.settings['disableSyncFields'];
    }
    var configs = appdata.settings['webdav'] as List;
    if (configs.whereType<String>().length != 3) {
      return;
    }
    url = configs[0];
    user = configs[1];
    pass = configs[2];
    autoSync = appdata.implicitData['webdavAutoSync'] == true;
  }

  /// Turning two-way sync on saves the account first, then explains the
  /// first sync (spec §7.1) before creating `sync.db`.
  Future<void> onTwoWaySyncChanged(bool value) async {
    if (!value) {
      SyncController().disable();
      setState(() {});
      return;
    }
    if (!hasAccount) {
      context.showMessage(message: "Fill in the WebDAV account first".tl);
      return;
    }
    if (!await showFirstSyncDialog(context)) return;
    await _saveConnection();
    if (!mounted) return;
    SyncController().enable();
    setState(() {});
    showSubPage(context, const SyncPage());
  }

  void onAutoSyncChanged(bool value) {
    setState(() {
      autoSync = value;
      appdata.implicitData['webdavAutoSync'] = value;
      DataSync().configurationChanged();
      appdata.writeImplicitData();
    });
  }

  Future<void> _saveConnection() async {
    final config = hasAccount ? [url, user, pass] : <String>[];
    final automatic = hasAccount && autoSync;
    final saved = appdata.settings['webdav'];
    if (saved is List &&
        listEquals(saved, config) &&
        appdata.settings['disableSyncFields'] == disableSync &&
        appdata.implicitData['webdavAutoSync'] == automatic) {
      return;
    }
    SyncController().setConnection(config);
    appdata.settings['disableSyncFields'] = disableSync;
    appdata.implicitData['webdavAutoSync'] = automatic;
    DataSync().configurationChanged();
    appdata.writeImplicitData();
    await appdata.saveData(false);
  }

  Future<void> _browseBackups() async {
    if (working) return;
    if (!hasAccount) {
      context.showMessage(message: 'Fill in the WebDAV account first'.tl);
      return;
    }
    setState(() => working = true);
    try {
      await _saveConnection();
      var entries = await DataSync().listBackups();
      if (!mounted) return;
      if (entries.isEmpty) {
        context.showMessage(message: 'No backups found'.tl);
        return;
      }
      var busy = false;
      final selected = await showDialog<BackupChoice>(
        context: context,
        builder: (dialog) => StatefulBuilder(
          builder: (dialog, setDialogState) => ContentDialog(
            title: 'Backup history'.tl,
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 400),
              child: entries.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(child: Text('No backups found'.tl)),
                    )
                  : SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final entry in entries)
                            ListTile(
                              leading: const Icon(
                                PhosphorIconsRegular.clockCounterClockwise,
                              ),
                              title: Text(entry.file.name),
                              subtitle: Text(
                                [
                                  if (entry.file.modified case final time?)
                                    time.toLocal().toString().split('.').first,
                                  if (entry.file.size case final size?)
                                    bytesToReadableString(size),
                                ].join(' · '),
                              ),
                              trailing: IconButton(
                                tooltip: 'Delete'.tl,
                                color: dialog.colorScheme.error,
                                icon: const Icon(PhosphorIconsRegular.trash),
                                onPressed: busy
                                    ? null
                                    : () => showConfirmDialog(
                                        context: dialog,
                                        title: 'Delete'.tl,
                                        confirmText: 'Delete',
                                        content:
                                            '${entry.file.name}\n\n${'Delete this backup from WebDAV?'.tl}',
                                        btnColor: dialog.colorScheme.error,
                                        onConfirm: () async {
                                          setDialogState(() => busy = true);
                                          try {
                                            await DataSync().deleteBackup(
                                              entry,
                                            );
                                            entries = await DataSync()
                                                .listBackups();
                                            if (dialog.mounted) {
                                              setDialogState(() {});
                                            }
                                          } catch (error) {
                                            if (mounted) {
                                              context.showMessage(
                                                message: error.toString(),
                                              );
                                            }
                                          } finally {
                                            if (dialog.mounted) {
                                              setDialogState(() => busy = false);
                                            }
                                          }
                                        },
                                      ),
                              ),
                              onTap: busy
                                  ? null
                                  : () => Navigator.pop(dialog, entry),
                            ),
                        ],
                      ),
                    ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(dialog),
                child: Text('Cancel'.tl),
              ),
            ],
          ),
        ),
      );
      if (!mounted || selected == null) return;
      setState(() => working = false);
      showConfirmDialog(
        context: context,
        title: 'Restore Full Backup'.tl,
        content:
            '${selected.file.name}\n\n${'Replace the data on this device with this full backup?'.tl}',
        btnColor: context.colorScheme.error,
        confirmText: 'Restore Full Backup',
        onConfirm: () => _runBackup(restore: true, selected: selected),
      );
    } catch (error) {
      if (mounted) context.showMessage(message: error.toString());
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  void _runBackup({required bool restore, BackupChoice? selected}) async {
    if (!mounted || working) return;
    if (!hasAccount) {
      context.showMessage(message: "Fill in the WebDAV account first".tl);
      return;
    }
    setState(() => working = true);
    try {
      await _saveConnection();
      final backup = DataSync();
      final result = selected != null
          ? await backup.downloadData(allowOlder: true, selected: selected)
          : restore ? await backup.restore() : await backup.backup();
      if (!mounted) return;
      context.showMessage(
        message: result.errorMessage ??
            (result.data ? 'Done'.tl : 'No backup operation was completed'.tl),
      );
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  bool showPassword = false;

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: 'WebDAV',
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    _accountFields(),
                    _syncSettings(),
                    _backupSettings(),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: working
                      ? null
                      : () async {
                          if (!hasAccount &&
                              (url.trim().isNotEmpty ||
                                  user.trim().isNotEmpty ||
                                  pass.isNotEmpty)) {
                            context.showMessage(
                              message: "Fill in the WebDAV account first".tl,
                            );
                            return;
                          }
                          await _saveConnection();
                          if (!mounted) return;
                          context.showMessage(message: "Saved".tl);
                          App.rootPop();
                        },
                  child: LoadingButtonChild(
                    isLoading: working,
                    color: context.colorScheme.onPrimary,
                    child: Text("Save".tl),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _accountFields() {
    const border = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(AppRadius.md)),
    );
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            decoration: InputDecoration(
              labelText: "URL",
              prefixIcon: const Icon(PhosphorIconsRegular.link),
              hintText: "A valid WebDav directory URL".tl,
              border: border,
            ),
            keyboardType: TextInputType.url,
            autocorrect: false,
            textInputAction: TextInputAction.next,
            initialValue: url,
            onChanged: (value) => url = value,
          ),
          const SizedBox(height: 12),
          TextFormField(
            decoration: InputDecoration(
              labelText: "Username".tl,
              prefixIcon: const Icon(PhosphorIconsRegular.user),
              border: border,
            ),
            textInputAction: TextInputAction.next,
            initialValue: user,
            onChanged: (value) => user = value,
          ),
          const SizedBox(height: 12),
          TextFormField(
            decoration: InputDecoration(
              labelText: "Password".tl,
              prefixIcon: const Icon(PhosphorIconsRegular.lock),
              suffixIcon: IconButton(
                tooltip: (showPassword ? 'Hide password' : 'Show password').tl,
                icon: Icon(showPassword ? PhosphorIconsRegular.eyeSlash : PhosphorIconsRegular.eye),
                onPressed: () => setState(() => showPassword = !showPassword),
              ),
              border: border,
            ),
            obscureText: !showPassword,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.next,
            initialValue: pass,
            onChanged: (value) => pass = value,
          ),
          const SizedBox(height: 12),
          TextFormField(
            decoration: InputDecoration(
              labelText: "Skip Setting Fields (Optional)".tl,
              prefixIcon: const Icon(PhosphorIconsRegular.checks),
              hintText: "field0, field1, field2, ...",
              hintStyle: TextStyle(color: Theme.of(context).hintColor),
              border: border,
              suffixIcon: IconButton(
                tooltip: 'Help'.tl,
                icon: Icon(PhosphorIconsRegular.question),
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (_) => ContentDialog(
                      title: "Skip Setting Fields".tl,
                      content: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "When sync data, skip certain setting fields, which means these won't be uploaded / override."
                                .tl,
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  "See source code for available fields.".tl,
                                ),
                              ),
                              Align(
                                alignment: Alignment.centerRight,
                                child: IconButton(
                                  tooltip: 'Open in browser'.tl,
                                  icon: const Icon(PhosphorIconsRegular.arrowSquareOut),
                                  onPressed: () {
                                    launchUrlString(
                                      "https://github.com/gallhall/venera-v/blob/15450cc57130c09879ecd08fbbc7fc77de83ff6a/lib/foundation/appdata.dart#L174",
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            initialValue: disableSync,
            onChanged: (value) => disableSync = value,
          ),
        ],
      ),
    );
  }

  Widget _syncSettings() {
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Two-way sync is separate from the full backup (spec §2).
          ListTile(
            leading: const Icon(PhosphorIconsRegular.arrowsHorizontal),
            title: Text("Two-way Sync".tl),
            subtitle: Text(
              "Merge History, Watch Later, and local favorites with your other devices"
                  .tl,
            ),
            contentPadding: EdgeInsets.zero,
            trailing: Switch(
              value: SyncController().enabled,
              onChanged: working ? null : onTwoWaySyncChanged,
            ),
          ),
          if (SyncController().enabled)
            ListTile(
              leading: const Icon(PhosphorIconsRegular.clockCountdown),
              title: Text("Sync settings".tl),
              contentPadding: EdgeInsets.zero,
              trailing: const Icon(PhosphorIconsRegular.caretRight),
              onTap: working ? null : () => showSubPage(context, const SyncPage()),
            ),
        ],
      ),
    );
  }

  Widget _backupSettings() {
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: const Icon(PhosphorIconsRegular.cloudArrowUp),
            title: Text("Upload Full Backup Automatically".tl),
            contentPadding: EdgeInsets.zero,
            trailing: Switch(
              value: autoSync,
              onChanged: working ? null : onAutoSyncChanged,
            ),
          ),
          AnimatedSize(
            duration: AppDuration.motion(context, AppDuration.standard),
            child: autoSync
                ? Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Row(
                      children: [
                        const Icon(PhosphorIconsRegular.info, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            "Changes are combined for up to 60 seconds. Unchanged backups are skipped. Manual backups start immediately."
                                .tl,
                          ),
                        ),
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.start,
            children: [
              OutlinedButton(
                onPressed: working ? null : () => _runBackup(restore: false),
                child: Text("Upload Full Backup".tl),
              ),
              OutlinedButton(
                onPressed: working
                    ? null
                    : () {
                        if (!hasAccount) {
                          context.showMessage(
                            message: "Fill in the WebDAV account first".tl,
                          );
                          return;
                        }
                        showConfirmDialog(
                          context: context,
                          title: "Restore Full Backup".tl,
                          content:
                              "Replace the data on this device with the full backup on WebDAV?"
                                  .tl,
                          onConfirm: () => _runBackup(restore: true),
                        );
                      },
                child: Text("Restore Full Backup".tl),
              ),
              OutlinedButton.icon(
                icon: const Icon(PhosphorIconsRegular.clockCounterClockwise),
                onPressed: working ? null : _browseBackups,
                label: Text('Backup history'.tl),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
