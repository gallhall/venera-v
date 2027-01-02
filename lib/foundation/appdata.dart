import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:venera/foundation/source_repository.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/reader_settings.dart';
import 'package:venera/utils/backup_inputs.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/init.dart';
import 'package:venera/utils/io.dart';

import 'animeko/rss_preferences.dart';
import 'webdav_account.dart';

export 'package:venera/foundation/reader_settings.dart';

// Older releases persisted the default false even when the switch was untouched.
// Inspect the saved map before merging defaults. Save both values atomically.
bool migrateStartupUpdateCheck(Map<String, dynamic> saved) {
  if (saved['startupUpdateCheckMigrated'] == true) return false;
  saved['checkUpdateOnStart'] = true;
  saved['startupUpdateCheckMigrated'] = true;
  return true;
}

class Appdata with Init {
  Appdata._create();

  final Settings settings = Settings._create();

  var searchHistory = <String>[];

  Future<void>? _writeLock;

  Future<T> withDataWriteLock<T>(Future<T> Function() write) async {
    final prev = _writeLock;
    final completer = Completer<void>();
    _writeLock = completer.future;
    try {
      if (prev != null) {
        await prev.catchError((Object _) {});
      }
      return await write();
    } finally {
      completer.complete();
      if (identical(_writeLock, completer.future)) {
        _writeLock = null;
      }
    }
  }

  String? _backupNotificationBaseline;

  String _backupSettingsSignature() => backupSettingsJson(dataForWebDav(toJson()));

  Future<void> saveData([bool sync = true]) async {
    // Compare requests in order. A queued write may already include changes
    // from a later caller with a different notification policy.
    final requested = _backupSettingsSignature();
    await withDataWriteLock(() async {
      await persistCurrentSettings();
      final changed = requested != _backupNotificationBaseline;
      _backupNotificationBaseline = requested;
      if (sync && changed) {
        DataSync().onDataChanged(source: 'settings');
      }
    });
  }

  /// Writes settings while the caller holds the data write lock.
  Future<void> persistCurrentSettings() async {
    final data = toJson();
    final filtered = dataForWebDav(data);
    await Future.wait([
      writeStringAtomically(
        File(FilePath.join(App.dataPath, 'appdata.json')),
        jsonEncode(data),
      ),
      writeStringAtomically(
        File(FilePath.join(App.dataPath, 'syncdata.json')),
        jsonEncode(filtered),
      ),
    ]);
  }

  Map<String, dynamic> dataForWebDav(Map<String, dynamic> data) {
    final values = Map<String, dynamic>.from(data['settings'] as Map);
    final excluded = values['disableSyncFields'] as String;
    for (final key in [..._disableSync, ...splitField(excluded)]) {
      values.remove(key);
    }
    return {...data, 'settings': values};
  }

  void addSearchHistory(String keyword) {
    if (searchHistory.contains(keyword)) {
      searchHistory.remove(keyword);
    }
    searchHistory.insert(0, keyword);
    if (searchHistory.length > 50) {
      searchHistory.removeLast();
    }
    saveData();
  }

  void removeSearchHistory(String keyword) {
    searchHistory.remove(keyword);
    saveData();
  }

  void clearSearchHistory() {
    searchHistory.clear();
    saveData();
  }

  Map<String, dynamic> toJson() {
    return {'settings': settings._data, 'searchHistory': searchHistory};
  }

  List<String> splitField(String merged) {
    return merged
        .split(',')
        .map((field) => field.trim())
        .where((field) => field.isNotEmpty)
        .toList();
  }

  /// Following fields are related to device-specific data and should not be synced.
  static const _disableSync = [
    "proxy",
    "authorizationRequired",
    "customImageProcessing",
    "webdav",
    "disableSyncFields",
    "deviceId",
    "followUpdatesFolder",
    "readingStatisticsEnabled",
    "syncedVideoSearchMigrated",
    "startupUpdateCheckMigrated",
  ];

  Map<String, dynamic> backupSettingsSnapshot() => {
    'settings': Map<String, dynamic>.of(settings._data),
    'searchHistory': List<String>.of(searchHistory),
  };

  static const _retiredSettings = {'smartSortSearchSources', 'showSearchSourceSpeed'};

  /// Applies the existing per-device exclusions to the incoming settings.
  /// Retain the local version counter when deliberately restoring an older copy.
  Map<String, dynamic> prepareBackupSettings(Map<String, dynamic> data) {
    final values = Map<String, dynamic>.of(settings._data);
    final excluded = {
      ..._disableSync,
      ..._retiredSettings,
      ...splitField(settings['disableSyncFields'] as String),
    };
    if (data['settings'] case final Map incoming) {
      for (final entry in incoming.entries) {
        if (!excluded.contains(entry.key)) values[entry.key as String] = entry.value;
      }
    }
    final localVersion = settings['dataVersion'];
    final incomingVersion = values['dataVersion'];
    if (localVersion is int &&
        (incomingVersion is! int || incomingVersion < localVersion)) {
      values['dataVersion'] = localVersion;
    }
    return {
      'settings': values,
      'searchHistory': List<String>.from(data['searchHistory'] ?? searchHistory),
    };
  }

  void applyBackupSettings(Map<String, dynamic> snapshot) {
    settings._data
      ..clear()
      ..addAll(snapshot['settings'] as Map<String, dynamic>);
    searchHistory = snapshot['searchHistory'] as List<String>;
    _backupNotificationBaseline = _backupSettingsSignature();
  }

  void notifyBackupSettingsChanged() => settings._backupRestored();

  var implicitData = <String, dynamic>{};

  Future<void> _pendingImplicitWrites = Future.value();

  Future<void> get pendingImplicitWrites => _pendingImplicitWrites;

  void writeImplicitData() {
    final file = File(FilePath.join(App.dataPath, 'implicitData.json'));
    _pendingImplicitWrites = withDataWriteLock(() async {
      try {
        await writeStringAtomically(file, jsonEncode(implicitData));
      } catch (error, stack) {
        Log.error('Appdata', 'Could not save implicit data: $error', stack);
      }
    });
  }

  @override
  Future<void> doInit() async {
    var dataPath = (await getApplicationSupportDirectory()).path;
    var file = File(FilePath.join(dataPath, 'appdata.json'));
    if (!await file.exists()) {
      migrateRssRawFilter(implicitData, (key, value) => settings[key] = value);
      migrateKeptTorrents(implicitData, (key, value) => settings[key] = value);
      _backupNotificationBaseline = _backupSettingsSignature();
      writeImplicitData();
      return;
    }
    var needsSave = false;
    try {
      var json = jsonDecode(await file.readAsString());
      final saved = json['settings'] as Map<String, dynamic>;
      needsSave = migrateStartupUpdateCheck(saved);
      if (saved['updateSource'] == 'gitee') {
        saved['updateSource'] = 'auto';
        needsSave = true;
      }
      for (var key in saved.keys) {
        if (saved[key] != null && !_retiredSettings.contains(key)) {
          settings[key] = saved[key];
        }
      }
      searchHistory = List.from(json['searchHistory'] ?? const []);
    } catch (e) {
      Log.error("Appdata", "Failed to load appdata", e);
      Log.info("Appdata", "Resetting appdata");
      await setAsideUnreadable(file);
    }
    if ((settings["deviceId"] as String).isEmpty) {
      settings._data["deviceId"] = const Uuid().v4();
      needsSave = true;
    }
    try {
      var implicitDataFile = File(FilePath.join(dataPath, 'implicitData.json'));
      if (await implicitDataFile.exists()) {
        implicitData = jsonDecode(await implicitDataFile.readAsString());
      }
    } catch (e) {
      Log.error("Appdata", "Failed to load implicit data", e);
      Log.info("Appdata", "Resetting implicit data");
      var implicitDataFile = File(FilePath.join(dataPath, 'implicitData.json'));
      await setAsideUnreadable(implicitDataFile);
    }
    var rss = migrateRssRawFilter(
        implicitData, (key, value) => settings[key] = value);
    var kept = migrateKeptTorrents(
        implicitData, (key, value) => settings[key] = value);
    _backupNotificationBaseline = _backupSettingsSignature();
    if (needsSave || rss || kept) {
      await saveData(false);
    }
    final migrated = migrateWebDavAccount(
      settings['webdav'], implicitData, directory: dataPath,
    );
    if (rss || kept || migrated) {
      writeImplicitData();
    }
  }
}

/// Keeping torrent data was off by default while what was kept was never
/// opened again; now that it is gone on from, it is on, once, also where the
/// old default was saved. Returns whether settings need saving. The switch
/// is respected afterwards.
bool migrateKeptTorrents(Map<String, dynamic> implicitData,
    void Function(String, Object) setSetting) {
  if (implicitData['btKeepFilesMigrated'] == true) {
    return false;
  }
  setSetting('btKeepFiles', true);
  implicitData['btKeepFilesMigrated'] = true;
  return true;
}

final appdata = Appdata._create();

class Settings with ChangeNotifier {
  Settings._create();

  static const _defaultBtCacheLimitMb = 2 * 1024;

  int get btCacheLimitMb =>
      parseCacheLimitMb('${this['btMaxCacheGB']}') ?? _defaultBtCacheLimitMb;

  set btCacheLimitMb(int value) =>
      this['btMaxCacheGB'] = formatCacheLimitGb(value);

  final _data = <String, dynamic>{
    'comicDisplayMode': 'detailed', // detailed, brief
    'comicTileScale': 1.00, // 0.75-1.25
    'color': 'system', // red, pink, purple, green, orange, blue, custom
    'customThemeColor': 0xFF2196F3,
    'fontSizeScale': 1.0, // 0.85 - 1.15
    'restoreAfterUpdate': true,
    'motionMode': 'system',
    'motionSpeed': 'standard',
    'pressFeedback': true,
    'hoverFeedback': true,
    'hapticFeedback': true,
    'chartMotion': true,
    'smoothScrolling': true,
    'uiCornerRadius': 'standard', // sharp, standard, rounded
    'pureBlackDarkMode': false,
    'theme_mode': 'system', // light, dark, system
    'newFavoriteAddTo': 'end', // start, end
    'moveFavoriteAfterRead': 'none', // none, end, start
    'proxy': 'system', // direct, system, proxy string
    'explore_pages': [],
    'explorePageOrder': [],
    'showBangumiTrendingInExplore': true,
    'homeSectionOrder': <String>[],
    'hiddenHomeSections': <String>[],
    'categories': [],
    'categoryPageOrder': [],
    'favorites': [],
    'favoritePageOrder': [],
    'searchSourceOrder': [],
    'searchSources': null,
    'syncedVideoSearchMigrated': false,
    'showFavoriteStatusOnTile': true,
    'showHistoryStatusOnTile': false,
    'readingStatisticsEnabled': true,
    'blockedWords': [],
    'blockedCommentWords': [],
    'defaultSearchTarget': null,
    'autoPageTurningInterval': 5, // in seconds
    'readerMode': 'galleryLeftToRight', // values of [ReaderMode]
    'seamlessChapters': true,
    'readerScreenPicNumberForLandscape': 1, // 1 - 5
    'readerScreenPicNumberForPortrait': 1, // 1 - 5
    'enableTapToTurnPages': true,
    'reverseTapToTurnPages': false,
    'enablePageAnimation': true,
    'language': 'system', // system, zh-CN, zh-TW, en-US
    'cacheSize': 2048, // in MB
    'downloadThreads': 5,
    'downloadAutoRetry': true,
    'desktopDownloadClose': 'ask', // unset choice: ask, minimize, quit
    'videoDownloadQuality': 'highest', // last picked, [VideoQuality.options]
    'enableLongPressToZoom': true,
    'longPressZoomPosition': "press", // press, center
    'checkUpdateOnStart': true,
    'updateSource': 'auto',
    'startupUpdateCheckMigrated': true,
    'limitImageWidth': true,
    'webdav': [], // empty means not configured
    "disableSyncFields": "", // "field1, field2, ..."
    'dataVersion': 0,
    'quickFavorite': null,
    'enableTurnPageByVolumeKey': true,
    'enableClockAndBatteryInfoInReader': true,
    'quickCollectImage': 'No', // No, DoubleTap, Swipe
    'authorizationRequired': false,
    'onClickFavorite': 'viewDetail', // viewDetail, read
    'enableDnsOverrides': false,
    'dnsOverrides': {},
    'enableCustomImageProcessing': false,
    'customImageProcessing': defaultCustomImageProcessing,
    'sni': true,
    'autoAddLanguageFilter': 'none', // none, chinese, english, japanese
    'comicSourceListUrl': defaultSourceListUrl,
    'animekoSubscriptionUrl': '', // empty for AnimekoSource.defaultSubscriptionUrl
    'kazumiRuleRepoUrl': '', // empty for KazumiSource.defaultRepoUrl
    'preloadImageCount': 4,
    'followUpdatesFolder': null,
    'followUpdateReminders': false,
    'bangumiUpdateReminders': true,
    'initialPage': '0',
    'comicListDisplayMode': 'paging', // paging, continuous
    'showPageNumberInReader': true,
    'showSingleImageOnFirstPage': false,
    'enableDoubleTapToZoom': true,
    'reverseChapterOrder': false,
    'showSystemStatusBar': false,
    'comicSpecificSettings': <String, Map<String, dynamic>>{},
    'deviceSpecificSettings': <String, Map<String, dynamic>>{},
    'deviceId': '',
    'ignoreBadCertificate': false,
    'readerScrollSpeed': 1.0, // 0.5 - 3.0
    'localFavoritesFirst': true,
    'autoCloseFavoritePanel': false,
    'showChapterComments': true, // show chapter comments in reader
    'showChapterCommentsAtEnd':
        false, // show chapter comments at end of chapter
    'videoSeekSeconds': 10,
    'videoHoldSpeed': 2.0,
    'videoHideSeconds': 3,
    'videoPlaybackRate': 1.0, // last speed picked in the player
    'videoFit': 'contain', // contain, cover, fill
    'videoAutoSwitch': true,
    'videoAutoSwitchTimeout': 20,
    'videoAutoSkip': false, // skip the ranges a video source marks
    'videoAnime4kHalfPrecision': true,
    'videoAnime4k': 'off', // default for media_kit playback
    'videoSubtitle': 'auto', // auto, no, or the title of the chosen track
    'btDownloadWifiOnly': false,
    'btConcurrentDownloads': 2,
    'btMaxCacheGB': formatCacheLimitGb(_defaultBtCacheLimitMb),
    'btDownloadLimitKB': '0',
    'btUploadLimitKB': '0',
    'btMeteredUploadLimitKB': '10',
    'btBlockLeechers': true,
    'btPreferredGroups': '',
    'btPreferredResolution': '1080',
    'btPreferredSubtitles': 'any',
    'btShowRaw': false,
    'btKeepFiles': true,
    'disabledComicSources': <String>[],
    'bangumiEchMode': 'doh',
    'bangumiEchDohUrl': 'https://dns.alidns.com/resolve',
    'bangumiEchConfig': '',
    'bangumiImageBase': '',
    'bangumiApiBase': 'https://api.bgm.tv',
    'bangumiNextApiBase': 'https://next.bgm.tv',
    'bangumiSearchHistory': <String>[],
    'bangumiSubjectProgress': <String, dynamic>{},
    'bangumiSourceChoices': <String, dynamic>{},
    'bangumiSourceKeywords': <String, dynamic>{},
    'bangumiCustomAliases': <String, dynamic>{},
    'bangumiManualSourceChoices': <String, dynamic>{},
    'dandanplayAppId': '',
    'dandanplayAppSecret': '',
    'danmakuEnabled': false,
    'danmakuAirborneTaps': true,
    'danmakuSource': 'bilibili',
    'danmakuOpacity': 0.8,
    'danmakuFontSize': 24.0,
    'danmakuArea': 0.5,
    'danmakuDuration': 8.0,
    'danmakuOffset': 0.0,
    'danmakuHideScroll': false,
    'danmakuHideTop': false,
    'danmakuHideBottom': false,
    'bangumiToken': '', // access token of the Bangumi user
    'bangumiUser': null, // the token's user, [BangumiUser.toJson]
    'bangumiAutoSync': true, // mark finished episodes and chapters
    'bangumiBindings': <String, dynamic>{}, // "<id>@<source key>": subject
    'showBangumiCalendar': true, // today's anime on the home page
  };

  void _backupRestored() => notifyListeners();

  operator [](String key) {
    return _data[key];
  }

  operator []=(String key, dynamic value) {
    _data[key] = value;
    if (key != "dataVersion") {
      notifyListeners();
    }
  }

  /// Publish a reordered list and its visibility flags in one notification.
  void updateLayout(Map<String, Object> values) {
    _data.addAll(values);
    notifyListeners();
  }

  /// Registers newly installed sources with this device's search selection.
  /// An uninitialized selection defaults to all searchable sources at startup.
  void includeSearchSources(Iterable<String> keys) {
    final current = this['searchSources'];
    if (current is! List) return;
    final updated = {...current, ...keys}.toList();
    if (!listEquals(current, updated)) this['searchSources'] = updated;
  }

  /// The 阅读器设置 of comic [comicId] of [sourceKey], or with neither
  /// the device and global ones.
  ReaderSettings reader([String? comicId, String? sourceKey]) =>
      ReaderSettings(_data, comicId: comicId, sourceKey: sourceKey,
          deviceId: _getOrCreateDeviceId, changed: notifyListeners);

  String _getOrCreateDeviceId() {
    var deviceId = _data['deviceId'] as String;
    if (deviceId.isNotEmpty) {
      return deviceId;
    }
    var id = const Uuid().v4();
    _data['deviceId'] = id;
    return id;
  }

  @override
  String toString() {
    return _data.toString();
  }
}

const defaultCustomImageProcessing = '''
/**
 * Process an image
 * @param image {ArrayBuffer} - The image to process
 * @param cid {string} - The comic ID
 * @param eid {string} - The episode ID
 * @param page {number} - The page number
 * @param sourceKey {string} - The source key
 * @returns {Promise<ArrayBuffer> | {image: Promise<ArrayBuffer>, onCancel: () => void}} - The processed image
 */
async function processImage(image, cid, eid, page, sourceKey) {
    let futureImage = new Promise((resolve, reject) => {
        resolve(image);
    });
    return futureImage;
}
''';

const defaultSourceListUrl = SourceRepository.indexUrl;
