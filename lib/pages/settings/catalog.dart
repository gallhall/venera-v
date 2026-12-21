part of 'settings_page.dart';

/// The row key survives translation changes. Null categories are nested controls.
enum _Item {
  tapToTurnPages(_SettingsCategory.reading, 'Tap to turn Pages'),
  reverseTapToTurnPages(_SettingsCategory.reading, 'Reverse tap to turn Pages'),
  pageAnimation(_SettingsCategory.reading, 'Page animation'),
  readingMode(_SettingsCategory.reading, 'Reading mode'),
  seamlessChapterTransition(
    _SettingsCategory.reading,
    'Seamless chapter transition',
  ),
  autoPageTurningInterval(
    _SettingsCategory.reading,
    'Auto page turning interval',
  ),
  landscapeCount(
    _SettingsCategory.reading,
    'The number of pic in screen for landscape (Only Gallery Mode)',
  ),
  portraitCount(
    _SettingsCategory.reading,
    'The number of pic in screen for portrait (Only Gallery Mode)',
  ),
  showSingleImageOnFirstPage(
    _SettingsCategory.reading,
    'Show single image on first page',
  ),
  mouseScrollSpeed(_SettingsCategory.reading, 'Mouse scroll speed'),
  doubleTapToZoom(_SettingsCategory.reading, 'Double tap to zoom'),
  longPressToZoom(_SettingsCategory.reading, 'Long press to zoom'),
  longPressZoomPosition(_SettingsCategory.reading, 'Long press zoom position'),
  limitImageWidth(_SettingsCategory.reading, 'Limit image width'),
  turnPageByVolumeKeys(_SettingsCategory.reading, 'Turn page by volume keys'),
  displayTimeBatteryInfoInReader(
    _SettingsCategory.reading,
    'Display time & battery info in reader',
  ),
  showSystemStatusBar(_SettingsCategory.reading, 'Show system status bar'),
  quickCollectImage(_SettingsCategory.reading, 'Quick collect image'),
  customImageProcessing(_SettingsCategory.reading, 'Custom Image Processing'),
  numberOfImagesPreloaded(
    _SettingsCategory.reading,
    'Number of images preloaded',
  ),
  showPageNumber(_SettingsCategory.reading, 'Show Page Number'),
  showChapterComments(_SettingsCategory.reading, 'Show Chapter Comments'),
  showCommentsAtChapterEnd(
    _SettingsCategory.reading,
    'Show Comments at Chapter End',
  ),
  enable(null, 'Enable'),
  enableDeviceSpecificSettings(
    _SettingsCategory.reading,
    'Enable device specific settings',
  ),
  displayModeOfComicTile(
    _SettingsCategory.explore,
    'Display mode of comic tile',
  ),
  sizeOfComicTile(_SettingsCategory.explore, 'Size of comic tile'),
  homeLayout(_SettingsCategory.explore, 'Home layout'),
  explorePages(_SettingsCategory.explore, 'Explore Pages'),
  categoryPages(_SettingsCategory.explore, 'Category Pages'),
  networkFavoritePages(_SettingsCategory.explore, 'Network Favorite Pages'),
  searchSources(_SettingsCategory.explore, 'Search Sources'),
  smartSortSearchSources(
    _SettingsCategory.explore,
    'Smart sort search sources by speed',
  ),
  showFavoriteStatusOnComicTile(
    _SettingsCategory.explore,
    'Show favorite status on comic tile',
  ),
  showHistoryOnComicTile(
    _SettingsCategory.explore,
    'Show history on comic tile',
  ),
  reverseDefaultChapterOrder(
    _SettingsCategory.explore,
    'Reverse default chapter order',
  ),
  keywordBlocking(_SettingsCategory.explore, 'Keyword blocking'),
  commentKeywordBlocking(_SettingsCategory.explore, 'Comment keyword blocking'),
  defaultSearchTarget(_SettingsCategory.explore, 'Default Search Target'),
  autoLanguageFilters(_SettingsCategory.explore, 'Auto Language Filters'),
  initialPage(_SettingsCategory.explore, 'Initial Page'),
  displayModeOfComicList(
    _SettingsCategory.explore,
    'Display mode of comic list',
  ),
  showLocalFavoritesBeforeNetworkFavorites(
    _SettingsCategory.favorites,
    'Show local favorites before network favorites',
  ),
  autoCloseFavoritePanelAfterOperation(
    _SettingsCategory.favorites,
    'Auto close favorite panel after operation',
  ),
  addNewFavoriteTo(_SettingsCategory.favorites, 'Add new favorite to'),
  moveFavoriteAfterReading(
    _SettingsCategory.favorites,
    'Move favorite after reading',
  ),
  quickFavorite(_SettingsCategory.favorites, 'Quick Favorite'),
  deleteAllUnavailableLocalFavoriteItems(
    _SettingsCategory.favorites,
    'Delete all unavailable local favorite items',
  ),
  clickFavorite(_SettingsCategory.favorites, 'Click favorite'),
  themeMode(_SettingsCategory.appearance, 'Theme Mode'),
  pureBlackDarkMode(_SettingsCategory.appearance, 'Pure black dark mode'),
  themeColor(_SettingsCategory.appearance, 'Theme Color'),
  fontSizeScale(_SettingsCategory.appearance, 'Font size'),
  motionMode(_SettingsCategory.appearance, 'Motion mode'),
  motionSpeed(_SettingsCategory.appearance, 'Motion speed'),
  pressFeedback(_SettingsCategory.appearance, 'Press feedback'),
  hoverFeedback(_SettingsCategory.appearance, 'Desktop hover effects'),
  hapticFeedback(_SettingsCategory.appearance, 'Touch vibrations'),
  chartMotion(_SettingsCategory.appearance, 'Chart animations'),
  smoothScrolling(_SettingsCategory.appearance, 'Smooth scrolling'),
  uiCornerRadius(_SettingsCategory.appearance, 'Corner radius'),
  launcherIcon(_SettingsCategory.appearance, 'App icon'),
  proxy(_SettingsCategory.network, 'Proxy'),
  dnsOverrides(_SettingsCategory.network, 'DNS Overrides'),
  enableDnsOverrides(null, 'Enable DNS Overrides'),
  serverNameIndication(null, 'Server Name Indication'),
  reloadConfigs(_SettingsCategory.debug, 'Reload Configs'),
  openLog(_SettingsCategory.debug, 'Open Log'),
  videoPlayerTest(_SettingsCategory.debug, 'Video Player Test'),
  ignoreCertificateErrors(_SettingsCategory.debug, 'Ignore Certificate Errors'),
  restoreAfterUpdate(_SettingsCategory.about, 'Restore last page after update'),
  checkForUpdatesOnStartup(
    _SettingsCategory.about,
    'Check for updates on startup',
  ),
  updateSource(_SettingsCategory.about, 'Update download source'),
  checkForUpdates(_SettingsCategory.about, 'Check for updates'),
  preferredDanmakuSource(_SettingsCategory.danmaku, 'Preferred danmaku source'),
  downloadBtOnlyOnWiFi(
    _SettingsCategory.downloads,
    'Download BT only on Wi-Fi',
  ),
  downloadThreads(_SettingsCategory.downloads, 'Download Threads'),
  downloadAutoRetry(_SettingsCategory.downloads, 'Auto retry failed downloads'),
  closingWindowDuringDownloads(
    _SettingsCategory.downloads,
    'Closing window during downloads',
  ),
  setNewStoragePath(_SettingsCategory.storage, 'Set New Storage Path'),
  storageAndCache(_SettingsCategory.storage, 'Storage and cache'),
  exportAppData(_SettingsCategory.transfer, 'Export App Data'),
  importAppData(_SettingsCategory.transfer, 'Import App Data'),
  syncProgressAutomatically(
    _SettingsCategory.bangumi,
    'Sync progress automatically',
  ),
  showAiringScheduleOnHomePage(
    _SettingsCategory.bangumi,
    'Show airing schedule on home page',
  ),
  bangumiUpdateReminders(
    _SettingsCategory.bangumi,
    'Watching airing reminders',
  ),
  bangumiEchMode(_SettingsCategory.bangumiNetwork, 'Bangumi ECH mode'),
  bangumiEchDohUrl(_SettingsCategory.bangumiNetwork, 'Bangumi ECH DoH URL'),
  bangumiManualEchConfig(
    _SettingsCategory.bangumiNetwork,
    'Bangumi manual ECH config',
  ),
  bangumiImageReverseProxy(
    _SettingsCategory.bangumiNetwork,
    'Bangumi image reverse proxy',
  ),
  bangumiApiAddress(_SettingsCategory.bangumiNetwork, 'Bangumi API address'),
  bangumiNextApiAddress(
    _SettingsCategory.bangumiNetwork,
    'Bangumi next API address',
  ),
  btPreferredReleaseGroups(
    _SettingsCategory.video,
    'BT preferred release groups',
  ),
  btPreferredResolution(_SettingsCategory.video, 'BT preferred resolution'),
  btPreferredSubtitles(_SettingsCategory.video, 'BT preferred subtitles'),
  showReleasesWithoutChineseSubtitles(
    _SettingsCategory.video,
    'Show releases without Chinese subtitles',
  ),
  blockUploadsToLeechingClients(
    _SettingsCategory.video,
    'Block uploads to leeching clients',
  ),
  keepDownloadedTorrents(_SettingsCategory.video, 'Keep downloaded torrents'),
  language(_SettingsCategory.language, 'Language'),
  authorizationRequired(_SettingsCategory.privacy, 'Authorization Required'),
  btDownloadLimit(_SettingsCategory.video, 'BT download limit'),
  btUploadLimit(_SettingsCategory.video, 'BT upload limit'),
  btMeteredUploadLimit(_SettingsCategory.video, 'BT metered upload limit'),
  storagePathForLocalComics(
    _SettingsCategory.storage,
    'Storage Path for local comics',
  );

  const _Item(this.category, this.title);
  final _SettingsCategory? category;
  final String title;
  String get label => title.tl;
  ValueKey<_Item> get key => ValueKey(this);

  bool visible([ReaderSettings? reader]) {
    late final settings = reader ?? appdata.settings.reader(null, null);
    dynamic shown(String key) => settings.valueAt(settings.editing, key);
    late final mode = shown('readerMode') as String;
    return switch (this) {
      updateSource => validMirror(mirrorBaseUrl),
      downloadBtOnlyOnWiFi || btMeteredUploadLimit =>
        PlatformCapabilities.instance.networkType.isSupported,
      closingWindowDuringDownloads => App.isDesktop,
      turnPageByVolumeKeys =>
        PlatformCapabilities.instance.volumeKeys.isSupported,
      seamlessChapterTransition ||
      mouseScrollSpeed => mode.startsWith('continuous'),
      landscapeCount || portraitCount => mode.startsWith('gallery'),
      showSingleImageOnFirstPage =>
        mode.startsWith('gallery') &&
            (shown('readerScreenPicNumberForLandscape') > 1 ||
                shown('readerScreenPicNumberForPortrait') > 1),
      longPressZoomPosition => shown('enableLongPressToZoom') == true,
      showCommentsAtChapterEnd =>
        shown('showChapterComments') == true &&
            (mode == 'galleryLeftToRight' || mode == 'galleryRightToLeft'),
      _ => true,
    };
  }
}
