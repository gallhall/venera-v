part of 'settings_page.dart';

class ReaderSettingsPage extends StatefulWidget {
  const ReaderSettingsPage({
    super.key,
    this.onChanged,
    this.comicId,
    this.comicSource,
  });

  final void Function(String key)? onChanged;
  final String? comicId;
  final String? comicSource;

  @override
  State<ReaderSettingsPage> createState() => _ReaderSettingsState();
}

class _ReaderSettingsState extends State<ReaderSettingsPage> {
  ReaderSettings get settings =>
      appdata.settings.reader(widget.comicId, widget.comicSource);

  /// Setting [key] as the layer being edited sees it.
  dynamic shown(String key) => settings.valueAt(settings.editing, key);

  bool _isChapterCommentsAtEndSupported() {
    // Must have showChapterComments enabled and be in gallery mode
    if (shown('showChapterComments') != true) return false;
    var readerMode = shown('readerMode') as String?;
    return readerMode == 'galleryLeftToRight' ||
        readerMode == 'galleryRightToLeft';
  }

  void _onShowChapterCommentsChanged() {
    // When showChapterComments is turned off, also turn off showChapterCommentsAtEnd
    if (shown('showChapterComments') != true) {
      settings.set(settings.editing, 'showChapterCommentsAtEnd', false);
    }
    setState(() {});
    widget.onChanged?.call("showChapterComments");
  }

  @override
  Widget build(BuildContext context) {
    final comicId = widget.comicId;
    final sourceKey = widget.comicSource;
    final settings = this.settings;

    bool isEnabledSpecificSettings = comicId != null && settings.comicEnabled;
    bool useDeviceSpecificSettings =
        !isEnabledSpecificSettings && settings.deviceEnabled;

    return AppContentWidth(maxWidth: 800, child: SmoothCustomScrollView(
      slivers: [
        SliverAppbar(title: Text("Comic reader".tl)),
        _SettingsGroup(
          children: [
            if (comicId != null && sourceKey != null) ...[
              SwitchListTile(
                title: Text("Enable comic specific settings".tl),
                value: isEnabledSpecificSettings,
                onChanged: (b) {
                  setState(() {
                    settings.comicEnabled = b;
                  });
                },
              ),
              if (isEnabledSpecificSettings)
                Center(
                  child: TextButton(
                    onPressed: () {
                      setState(() {
                        settings.reset(ReaderSettingLayer.comic);
                      });
                    },
                    child: Text(
                      "Clear specific reader settings for this comic".tl,
                    ),
                  ),
                ),
            ],
            if (comicId == null) ...[
              SwitchListTile(
                title: Text("Enable device specific settings".tl),
                value: useDeviceSpecificSettings,
                onChanged: (b) {
                  setState(() {
                    settings.deviceEnabled = b;
                  });
                  appdata.saveData();
                },
              ),
              if (useDeviceSpecificSettings)
                Center(
                  child: TextButton(
                    onPressed: () {
                      setState(() {
                        settings.reset(ReaderSettingLayer.device);
                      });
                      appdata.saveData();
                    },
                    child: Text(
                      "Clear specific reader settings for this device".tl,
                    ),
                  ),
                ),
            ],
            _SwitchSetting(
              title: "Tap to turn Pages".tl,
              settingKey: "enableTapToTurnPages",
              onChanged: () {
                widget.onChanged?.call("enableTapToTurnPages");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            _SwitchSetting(
              title: "Reverse tap to turn Pages".tl,
              settingKey: "reverseTapToTurnPages",
              onChanged: () {
                widget.onChanged?.call("reverseTapToTurnPages");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            _SwitchSetting(
              title: "Page animation".tl,
              settingKey: "enablePageAnimation",
              onChanged: () {
                widget.onChanged?.call("enablePageAnimation");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            SelectSetting(
              title: "Reading mode".tl,
              settingKey: "readerMode",
              optionTranslation: {
                "galleryLeftToRight": "Gallery (Left to Right)".tl,
                "galleryRightToLeft": "Gallery (Right to Left)".tl,
                "galleryTopToBottom": "Gallery (Top to Bottom)".tl,
                "continuousLeftToRight": "Continuous (Left to Right)".tl,
                "continuousRightToLeft": "Continuous (Right to Left)".tl,
                "continuousTopToBottom": "Continuous (Top to Bottom)".tl,
              },
              onChanged: () {
                setState(() {});
                var readerMode = shown('readerMode') as String?;
                if (readerMode?.toLowerCase().startsWith('continuous') ?? false) {
                  settings.set(settings.editing, 'readerScreenPicNumberForLandscape', 1);
                  widget.onChanged?.call('readerScreenPicNumberForLandscape');
                  settings.set(settings.editing, 'readerScreenPicNumberForPortrait', 1);
                  widget.onChanged?.call('readerScreenPicNumberForPortrait');
                }
                widget.onChanged?.call("readerMode");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            _SettingsVisibility(
              visible: (shown('readerMode') as String).startsWith('continuous'),
              child: _SwitchSetting(
                title: 'Seamless chapter transition'.tl,
                settingKey: 'seamlessChapters',
                onChanged: () {
                  widget.onChanged?.call('seamlessChapters');
                },
                comicId: isEnabledSpecificSettings ? comicId : null,
                comicSource: isEnabledSpecificSettings ? sourceKey : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
            _SliderSetting(
              title: "Auto page turning interval".tl,
              settingsIndex: "autoPageTurningInterval",
              interval: 1,
              min: 1,
              max: 20,
              onChanged: () {
                setState(() {});
                widget.onChanged?.call("autoPageTurningInterval");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            _SettingsVisibility(
              visible: (shown('readerMode') as String).startsWith('gallery'),
              child: _SliderSetting(
                title:
                    "The number of pic in screen for landscape (Only Gallery Mode)"
                        .tl,
                settingsIndex: "readerScreenPicNumberForLandscape",
                interval: 1,
                min: 1,
                max: 5,
                onChanged: () {
                  setState(() {});
                  widget.onChanged?.call("readerScreenPicNumberForLandscape");
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
            _SettingsVisibility(
              visible: (shown('readerMode') as String).startsWith('gallery'),
              child: _SliderSetting(
                title:
                    "The number of pic in screen for portrait (Only Gallery Mode)"
                        .tl,
                settingsIndex: "readerScreenPicNumberForPortrait",
                interval: 1,
                min: 1,
                max: 5,
                onChanged: () {
                  widget.onChanged?.call("readerScreenPicNumberForPortrait");
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
            _SettingsVisibility(
              visible:
                  (shown('readerMode') as String).startsWith('gallery') &&
                  (shown('readerScreenPicNumberForLandscape') > 1 ||
                      shown('readerScreenPicNumberForPortrait') > 1),
              child: _SwitchSetting(
                title: "Show single image on first page".tl,
                settingKey: "showSingleImageOnFirstPage",
                onChanged: () {
                  widget.onChanged?.call("showSingleImageOnFirstPage");
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
            _SettingsVisibility(
              visible: (shown('readerMode') as String).startsWith('continuous'),
              child: _SliderSetting(
                title: "Mouse scroll speed".tl,
                settingsIndex: "readerScrollSpeed",
                interval: 0.1,
                min: 0.5,
                max: 3,
                onChanged: () {
                  widget.onChanged?.call("readerScrollSpeed");
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
            _SwitchSetting(
              title: 'Double tap to zoom'.tl,
              settingKey: 'enableDoubleTapToZoom',
              onChanged: () {
                setState(() {});
                widget.onChanged?.call('enableDoubleTapToZoom');
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            _SwitchSetting(
              title: 'Long press to zoom'.tl,
              settingKey: 'enableLongPressToZoom',
              onChanged: () {
                setState(() {});
                widget.onChanged?.call('enableLongPressToZoom');
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            _SettingsVisibility(
              visible: shown('enableLongPressToZoom') == true,
              child: SelectSetting(
                title: "Long press zoom position".tl,
                settingKey: "longPressZoomPosition",
                optionTranslation: {
                  "press": "Press position".tl,
                  "center": "Screen center".tl,
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
            _SwitchSetting(
              title: 'Limit image width'.tl,
              subtitle: 'When using Continuous(Top to Bottom) mode'.tl,
              settingKey: 'limitImageWidth',
              onChanged: () {
                widget.onChanged?.call('limitImageWidth');
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            if (PlatformCapabilities.instance.volumeKeys.isSupported)
              _SwitchSetting(
                title: 'Turn page by volume keys'.tl,
                settingKey: 'enableTurnPageByVolumeKey',
                onChanged: () {
                  widget.onChanged?.call('enableTurnPageByVolumeKey');
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            _SwitchSetting(
              title: "Display time & battery info in reader".tl,
              settingKey: "enableClockAndBatteryInfoInReader",
              onChanged: () {
                widget.onChanged?.call("enableClockAndBatteryInfoInReader");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            _SwitchSetting(
              title: "Show system status bar".tl,
              settingKey: "showSystemStatusBar",
              onChanged: () {
                widget.onChanged?.call("showSystemStatusBar");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            SelectSetting(
              title: "Quick collect image".tl,
              settingKey: "quickCollectImage",
              optionTranslation: {
                "No": "Not enable".tl,
                "DoubleTap": "Double Tap".tl,
                "Swipe": "Swipe".tl,
              },
              onChanged: () {
                widget.onChanged?.call("quickCollectImage");
              },
              help:
                  "On the image browsing page, you can quickly collect images by sliding horizontally or vertically according to your reading mode"
                      .tl,
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            _CallbackSetting(
              title: "Custom Image Processing".tl,
              callback: () => context.to(() => _CustomImageProcessing()),
              actionTitle: "Edit".tl,
            ),
            _SliderSetting(
              title: "Number of images preloaded".tl,
              settingsIndex: "preloadImageCount",
              interval: 1,
              min: 1,
              max: 16,
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            _SwitchSetting(
              title: "Show Page Number".tl,
              settingKey: "showPageNumberInReader",
              onChanged: () {
                widget.onChanged?.call("showPageNumberInReader");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            _SwitchSetting(
              title: "Show Chapter Comments".tl,
              settingKey: "showChapterComments",
              onChanged: _onShowChapterCommentsChanged,
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            _SettingsVisibility(
              visible: _isChapterCommentsAtEndSupported(),
              child: _SwitchSetting(
                title: "Show Comments at Chapter End".tl,
                settingKey: "showChapterCommentsAtEnd",
                onChanged: () {
                  widget.onChanged?.call("showChapterCommentsAtEnd");
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            ),
          ],
        ),
        SliverToBoxAdapter(
          child: SizedBox(height: context.padding.bottom + 16),
        ),
      ],
    ));
  }
}

class _CustomImageProcessing extends StatefulWidget {
  const _CustomImageProcessing();

  @override
  State<_CustomImageProcessing> createState() => __CustomImageProcessingState();
}

class __CustomImageProcessingState extends State<_CustomImageProcessing> {
  var current = '';

  @override
  void initState() {
    super.initState();
    current = appdata.settings['customImageProcessing'];
  }

  @override
  void dispose() {
    appdata.settings['customImageProcessing'] = current;
    appdata.saveData();
    super.dispose();
  }

  int resetKey = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: Appbar(
        title: Text("Custom Image Processing".tl),
        actions: [
          TextButton(
            onPressed: () {
              current = defaultCustomImageProcessing;
              appdata.settings['customImageProcessing'] = current;
              resetKey++;
              setState(() {});
            },
            child: Text("Reset".tl),
          ),
        ],
      ),
      body: Column(
        children: [
          _SwitchSetting(
            title: "Enable".tl,
            settingKey: "enableCustomImageProcessing",
          ),
          Expanded(
            child: Container(
              margin: EdgeInsets.all(8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadius.xs),
                border: Border.all(color: context.colorScheme.outlineVariant),
              ),
              child: SizedBox.expand(
                child: CodeEditor(
                  key: ValueKey(resetKey),
                  initialValue: appdata.settings['customImageProcessing'],
                  onChanged: (value) {
                    current = value;
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
