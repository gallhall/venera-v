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
                key: _Item.enableDeviceSpecificSettings.key,
                title: Text(_Item.enableDeviceSpecificSettings.label),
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
              item: _Item.tapToTurnPages,
              settingKey: "enableTapToTurnPages",
              onChanged: () {
                widget.onChanged?.call("enableTapToTurnPages");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            _SwitchSetting(
              item: _Item.reverseTapToTurnPages,
              settingKey: "reverseTapToTurnPages",
              onChanged: () {
                widget.onChanged?.call("reverseTapToTurnPages");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            _SwitchSetting(
              item: _Item.pageAnimation,
              settingKey: "enablePageAnimation",
              onChanged: () {
                widget.onChanged?.call("enablePageAnimation");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            _SelectSetting(
              item: _Item.readingMode,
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
              visible: _Item.seamlessChapterTransition.visible(settings),
              child: _SwitchSetting(
                item: _Item.seamlessChapterTransition,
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
              item: _Item.autoPageTurningInterval,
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
              visible: _Item.landscapeCount.visible(settings),
              child: _SliderSetting(
                item: _Item.landscapeCount,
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
              visible: _Item.portraitCount.visible(settings),
              child: _SliderSetting(
                item: _Item.portraitCount,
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
              visible: _Item.showSingleImageOnFirstPage.visible(settings),
              child: _SwitchSetting(
                item: _Item.showSingleImageOnFirstPage,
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
              visible: _Item.mouseScrollSpeed.visible(settings),
              child: _SliderSetting(
                item: _Item.mouseScrollSpeed,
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
              item: _Item.doubleTapToZoom,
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
              item: _Item.longPressToZoom,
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
              visible: _Item.longPressZoomPosition.visible(settings),
              child: _SelectSetting(
                item: _Item.longPressZoomPosition,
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
              item: _Item.limitImageWidth,
              subtitle: 'When using Continuous(Top to Bottom) mode'.tl,
              settingKey: 'limitImageWidth',
              onChanged: () {
                widget.onChanged?.call('limitImageWidth');
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            if (_Item.turnPageByVolumeKeys.visible())
              _SwitchSetting(
                item: _Item.turnPageByVolumeKeys,
                settingKey: 'enableTurnPageByVolumeKey',
                onChanged: () {
                  widget.onChanged?.call('enableTurnPageByVolumeKey');
                },
                comicId: isEnabledSpecificSettings ? widget.comicId : null,
                comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
                useDeviceSettings: useDeviceSpecificSettings,
              ),
            _SwitchSetting(
              item: _Item.displayTimeBatteryInfoInReader,
              settingKey: "enableClockAndBatteryInfoInReader",
              onChanged: () {
                widget.onChanged?.call("enableClockAndBatteryInfoInReader");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            _SwitchSetting(
              item: _Item.showSystemStatusBar,
              settingKey: "showSystemStatusBar",
              onChanged: () {
                widget.onChanged?.call("showSystemStatusBar");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            _SelectSetting(
              item: _Item.quickCollectImage,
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
              item: _Item.customImageProcessing,
              callback: () => context.to(() => _CustomImageProcessing()),
              actionTitle: "Edit".tl,
            ),
            _SliderSetting(
              item: _Item.numberOfImagesPreloaded,
              settingsIndex: "preloadImageCount",
              interval: 1,
              min: 1,
              max: 16,
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            _SwitchSetting(
              item: _Item.showPageNumber,
              settingKey: "showPageNumberInReader",
              onChanged: () {
                widget.onChanged?.call("showPageNumberInReader");
              },
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            _SwitchSetting(
              item: _Item.showChapterComments,
              settingKey: "showChapterComments",
              onChanged: _onShowChapterCommentsChanged,
              comicId: isEnabledSpecificSettings ? widget.comicId : null,
              comicSource: isEnabledSpecificSettings ? widget.comicSource : null,
              useDeviceSettings: useDeviceSpecificSettings,
            ),
            _SettingsVisibility(
              visible: _Item.showCommentsAtChapterEnd.visible(settings),
              child: _SwitchSetting(
                item: _Item.showCommentsAtChapterEnd,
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
            item: _Item.enable,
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
