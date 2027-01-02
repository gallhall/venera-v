import 'package:venera/foundation/source_repository.dart';
import 'package:venera/foundation/comic_source/source_installation.dart';
import 'dart:async';
import 'dart:io' show Platform;

import 'package:display_mode/display_mode.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_saf/flutter_saf.dart';
import 'package:rhttp/rhttp.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/torrent/torrent_streamer.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/platform/platform_capabilities.dart';
import 'package:venera/foundation/sync/source_vault/app_local.dart';
import 'package:venera/foundation/sync/sync_service.dart';
import 'package:venera/network/cookie_jar.dart';
import 'package:venera/foundation/platform/app_channel.dart';
import 'package:venera/network/download_notification.dart';
import 'package:venera/pages/follow_updates_page.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/app_links.dart';
import 'package:venera/utils/backup_restore.dart';
import 'package:venera/utils/handle_text_share.dart';
import 'package:venera/utils/opencc.dart';
import 'package:venera/utils/tags_translation.dart';
import 'package:venera/utils/translations.dart';
import 'foundation/appdata.dart';

extension _FutureInit<T> on Future<T> {
  /// Prevent unhandled exception
  ///
  /// A unhandled exception occurred in init() will cause the app to crash.
  Future<void> wait() async {
    try {
      await this;
    } catch (e, s) {
      Log.error("init", "$e\n$s");
    }
  }
}

/// Runs a step of the startup, logged when it starts and ends. The log is
/// on disk at once: if the app dies while starting, the log of that run,
/// kept as the previous run's, tells in which step.
Future<T> _step<T>(String name, Future<T> Function() step) async {
  var watch = Stopwatch()..start();
  Log.info("Startup", "$name...");
  var result = await step();
  Log.info("Startup", "$name done in ${watch.elapsedMilliseconds} ms");
  return result;
}

Future<void> init() async {
  await App.init().wait();
  Log.startRun();
  Log.info(
    "Startup",
    "venera-v ${App.version} on ${Platform.operatingSystem} "
        "${Platform.operatingSystemVersion}",
  );
  BackupRestoreFiles(App.dataPath).recover();
  await _step("Cookies", SingleInstanceCookieJar.createInstance);
  try {
    var futures = [
      _step("Network", Rhttp.init),
      _step("Databases", App.initComponents),
      _step("SAF", SAFTaskWorker().init).wait(),
      _step("Translations", AppTranslation.init).wait(),
      _step("Tag translations", TagsTranslation.readData).wait(),
      _step("JavaScript engine", JsEngine().init).wait(),
      _step("Comic sources", ComicSourceManager().init).wait(),
      _step("OpenCC", OpenCC.init),
    ];
    await Future.wait(futures);
  } catch (e, s) {
    Log.error("init", "$e\n$s");
  }
  // After the databases and the sources: finishes a sync a crash stopped.
  await _step("Sync", SyncService.init).wait();
  CacheManager().setLimitSize(appdata.settings['cacheSize']);
  unawaited(TorrentStreamer.instance.maintainCache());
  _checkOldConfigs();
  await _step(
    'Synced video search',
    AppVaultLocal.migrateSyncedVideoSearch,
  ).wait();
  if (App.isAndroid) {
    handleLinks();
  }
  if (PlatformCapabilities.instance.sharedText.isSupported) {
    handleTextShare();
  }
  DownloadNotification.init().wait();
  if (App.isAndroid) {
    try {
      await FlutterDisplayMode.setHighRefreshRate();
    } catch (e) {
      Log.error("Display Mode", "Failed to set high refresh rate: $e");
    }
  }
  FlutterError.onError = (details) {
    Log.error("Unhandled Exception", "${details.exception}\n${details.stack}");
  };
  if (App.isWindows) {
    // Report to the monitor thread that the app is running
    // https://github.com/venera-app/venera/issues/343
    Timer.periodic(const Duration(seconds: 1), (_) {
      AppChannel.heartBeat();
    });
  }
}

void _checkOldConfigs() {
  if (appdata.settings['searchSources'] == null) {
    appdata.settings['searchSources'] = ComicSource.all()
        .where((e) => e.searchPageData != null)
        .map((e) => e.key)
        .toList();
  }

  if (appdata.implicitData['webdavAutoSync'] == null) {
    var webdavConfig = appdata.settings['webdav'];
    if (webdavConfig is List &&
        webdavConfig.length == 3 &&
        webdavConfig.whereType<String>().length == 3) {
      appdata.implicitData['webdavAutoSync'] = true;
    } else {
      appdata.implicitData['webdavAutoSync'] = false;
    }
    appdata.writeImplicitData();
  }

  var sourceListUrl = appdata.settings['comicSourceListUrl'].toString();
  // Old defaults: venera on git.nyne.dev, then venera on jsdelivr. The list
  // of venera-v has the sources of venera too.
  if (sourceListUrl.contains("git.nyne.dev") ||
      (sourceListUrl != defaultSourceListUrl &&
          SourceRepository.isDefault(sourceListUrl))) {
    appdata.settings['comicSourceListUrl'] = defaultSourceListUrl;
    appdata.saveData(false);
  }
}

({bool app, bool sources}) startupUpdateChecks(int now) {
  // Keep the existing timestamp so upgrading preserves the source cooldown.
  final lastCheck = appdata.implicitData['lastCheckUpdate'];
  return (
    app: appdata.settings['checkUpdateOnStart'] == true,
    sources:
        lastCheck is! int || now - lastCheck >= Duration.millisecondsPerDay,
  );
}

/// Called once by MyApp.initState. Resuming the app does not run these checks.
void checkUpdates() {
  final now = DateTime.now().millisecondsSinceEpoch;
  final checks = startupUpdateChecks(now);
  // Resolve the latest snapshot once and share it with pending recovery.
  unawaited(checks.app ? checkUpdateUi(false, true) : updateTask.recover());
  if (checks.sources) {
    appdata.implicitData['lastCheckUpdate'] = now;
    appdata.writeImplicitData();
    unawaited(SourceInstallation.checkUpdates());
  }
  FollowUpdatesService.initChecker();
}
