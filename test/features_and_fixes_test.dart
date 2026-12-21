import 'dart:ffi' show DynamicLibrary;
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'helpers/settings_writes.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/animeko/rss_preferences.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_caches.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/bangumi/bangumi_models.dart';
import 'package:venera/foundation/bangumi/bangumi_reminders.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_source/source_speed.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/follow_updates.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/home_layout.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/foundation/theme_colors.dart';
import 'package:venera/network/download.dart';
import 'package:venera/network/download_queue.dart';
import 'package:venera/pages/bangumi/bangumi_calendar_page.dart';
import 'package:venera/pages/home_page.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/pages/settings/storage_cache_page.dart';
import 'package:venera/pages/source_health_page.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/translations.dart';

class _TestSource implements ComicSource {
  _TestSource(
    this.key, {
    this.searchHandler,
    this.isVideoSource = false,
  });

  @override
  final String key;

  @override
  String get name => key;

  @override
  bool get isEnabled => true;

  @override
  final bool isVideoSource;

  @override
  bool get supportsGeneralSearch => searchHandler != null;

  final Future<Res<List<Comic>>> Function(String, int, List<String>)?
  searchHandler;

  @override
  List<ExplorePageData> get explorePages => const [];

  @override
  SearchPageData? get searchPageData => searchHandler == null
      ? null
      : SearchPageData(null, searchHandler, null);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RetryFakeTask extends DownloadTask {
  _RetryFakeTask(this.id);

  @override
  final String id;

  bool running = false;
  bool error = false;
  int resumeCalls = 0;

  @override
  ComicType get comicType => ComicType.local;
  @override
  double get progress => 0;
  @override
  bool get isError => error;
  @override
  bool get isPaused => !running;
  @override
  int get speed => 0;
  @override
  String get title => id;
  @override
  String? get cover => null;
  @override
  String get message => error ? 'failed' : '';

  @override
  void cancel() {}

  @override
  void pause() => running = false;

  @override
  void resume() {
    resumeCalls++;
    error = false;
    running = true;
    notifyListeners();
  }

  void fail() {
    running = false;
    error = true;
    notifyListeners();
  }

  @override
  Map<String, dynamic> toJson() => {'id': id};
  @override
  LocalComic toLocalComic() => throw UnimplementedError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  test('source speed registry sorts succeeded fastest first and supports smart sort', () async {
    final dir = Directory.systemTemp.createTempSync('speed-registry-');
    App.dataPath = App.cachePath = dir.path;
    final snapshot = appdata.backupSettingsSnapshot();
    addTearDown(() async {
      appdata.applyBackupSettings(snapshot);
      SourceSpeedRegistry().clear();
      await appdata.pendingImplicitWrites;
      if (dir.existsSync()) {
        try {
          dir.deleteSync(recursive: true);
        } on FileSystemException catch (_) {}
      }
    });

    final slow = _TestSource('slow', searchHandler: (_, _, _) async => const Res([]));
    final fast = _TestSource('fast', searchHandler: (_, _, _) async => const Res([]));
    final untested = _TestSource('untested', searchHandler: (_, _, _) async => const Res([]));
    final broken = _TestSource('broken', searchHandler: (_, _, _) async => const Res.error('down'));
    final manager = ComicSourceManager()
      ..add(slow)
      ..add(fast)
      ..add(untested)
      ..add(broken);
    addTearDown(() {
      manager
        ..remove('slow')
        ..remove('fast')
        ..remove('untested')
        ..remove('broken');
    });

    appdata.settings['searchSources'] = ['slow', 'broken', 'untested', 'fast'];
    appdata.settings['smartSortSearchSources'] = false;
    expect(
      ComicSource.configuredSearchSources().map((s) => s.key),
      ['slow', 'broken', 'untested', 'fast'],
    );

    SourceSpeedRegistry()
      ..record('slow', elapsedMs: 600, ok: true)
      ..record('fast', elapsedMs: 120, ok: true)
      ..record('broken', elapsedMs: 50, ok: false);

    appdata.settings['smartSortSearchSources'] = true;
    expect(
      ComicSource.configuredSearchSources().map((s) => s.key),
      ['fast', 'slow', 'untested', 'broken'],
    );
  });

  test('mixed source health starts at the same page as explore', () async {
    final page = ExplorePageData(
      'Mixed', ExplorePageType.mixed, null, null, null,
      (index) async => index == 1
          ? const Res(<Object>[])
          : const Res.error('Invalid page'),
    );
    expect((await checkExploreFallback(page)).error, isNull);
  });

  test('explore-only source health check works for browse fallback', () async {
    final page = ExplorePageData(
      'Latest',
      ExplorePageType.multiPageComicList,
      (page) async => const Res([
        Comic('Demo', '', '1', null, null, '', 'demo', null, null),
      ]),
      null,
      null,
      null,
    );
    final res = await checkExploreFallback(page);
    expect(res.error, isNull);
    expect(res.count, 1);
  });

  test('bangumi airing reminders only notify once per subject per day', () {
    final storage = <String, dynamic>{};
    const subjectA = BangumiSubject(
      id: 101,
      type: BangumiSubjectType.anime,
      name: 'Anime A',
      nameCn: '番剧A',
    );
    const subjectB = BangumiSubject(
      id: 202,
      type: BangumiSubjectType.anime,
      name: 'Anime B',
      nameCn: '番剧B',
    );
    final day1 = DateTime(2026, 12, 18, 9);
    final first = BangumiAiringReminder.takeNewTodayReminders(
      todayAiring: [subjectA, subjectB],
      watchingIds: {101},
      now: day1,
      storage: storage,
    );
    expect(first.map((s) => s.id), [101]);

    final repeat = BangumiAiringReminder.takeNewTodayReminders(
      todayAiring: [subjectA, subjectB],
      watchingIds: {101},
      now: day1,
      storage: storage,
    );
    expect(repeat, isEmpty);

    final day2 = DateTime(2026, 12, 19, 9);
    final nextDay = BangumiAiringReminder.takeNewTodayReminders(
      todayAiring: [subjectA, subjectB],
      watchingIds: {101},
      now: day2,
      storage: storage,
    );
    expect(nextDay.map((s) => s.id), [101]);
  });

  test('bangumi favorite update checker records latest aired episode', () async {
    final dir = Directory.systemTemp.createTempSync('bangumi-follow-');
    addTearDown(() async {
      await appdata.pendingImplicitWrites;
      await appdata.withDataWriteLock(() async {});
      await dir.delete(recursive: true);
    });
    App.dataPath = App.cachePath = dir.path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => dir.path,
        );
    await appdata.init();
    final favs = LocalFavoritesManager();
    await favs.init();
    addTearDown(favs.close);
    favs.createFolder('anime_follow');
    favs.prepareTableForFollowUpdates('anime_follow');
    final item = FavoriteItem(
      id: 'bangumi:77',
      name: 'Show',
      coverPath: '',
      author: '',
      type: ComicType.bangumi,
      tags: [],
    );
    favs.addComic('anime_follow', item);
    final info = favs.getComicsWithUpdatesInfo('anime_follow').single;
    final res = await updateBangumiFavorite(
      info,
      'anime_follow',
      now: DateTime(2026, 12, 18),
      loadEpisodes: (_) async => const [
        BangumiEpisode(id: 1, ep: 1, sort: 1, airdate: '2026-12-10'),
        BangumiEpisode(id: 2, ep: 2, sort: 2, airdate: '2026-12-17'),
        BangumiEpisode(id: 3, ep: 3, sort: 3, airdate: '2026-12-24'),
      ],
    );
    expect(res.updated, isTrue);
    expect(
      favs.getComicsWithUpdatesInfo('anime_follow').single.updateTime,
      '2026-12-17-2',
    );
  });

  testWidgets('source health page enables one-click start with default query', (tester) async {
    final dir = Directory.systemTemp.createTempSync('health-page-');
    App.dataPath = App.cachePath = dir.path;
    final snapshot = appdata.backupSettingsSnapshot();
    addTearDown(() {
      appdata.applyBackupSettings(snapshot);
      if (dir.existsSync()) {
        try {
          dir.deleteSync(recursive: true);
        } on FileSystemException catch (_) {}
      }
    });
    appdata.settings['language'] = 'en-US';
    final source = _TestSource(
      'health-demo',
      searchHandler: (_, _, _) async => const Res([
        Comic('Hit', '', '1', null, null, '', 'health-demo', null, null),
      ]),
    );
    final manager = ComicSourceManager()..add(source);
    addTearDown(() => manager.remove('health-demo'));

    await tester.pumpWidget(const MaterialApp(home: SourceHealthPage()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Start check'));
    await tester.pumpAndSettle();

    expect(find.text('1 results'), findsOneWidget);
    expect(find.textContaining('Available 1'), findsOneWidget);
    SourceSpeedRegistry().clear();
    await waitForSettingsWrites(tester);
  });

  testWidgets('appearance settings support custom theme color, font size, and corner radius', (tester) async {
    final dir = Directory.systemTemp.createTempSync('appearance-ext-');
    App.dataPath = App.cachePath = dir.path;
    final sync = DataSync.instance;
    DataSync.instance = DataSync.forTest(
      upload: () async => const Res(true),
      download: () async => const Res(true),
    );
    final snapshot = appdata.backupSettingsSnapshot();
    addTearDown(() {
      DataSync.instance = sync;
      appdata.applyBackupSettings(snapshot);
      if (dir.existsSync()) {
        try {
          dir.deleteSync(recursive: true);
        } on FileSystemException catch (_) {}
      }
    });
    appdata.settings['language'] = 'en-US';

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AppearanceSettings())),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Custom'));
    await tester.pumpAndSettle();
    expect(find.text('Custom theme color'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '009688');
    await tester.pump();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(appdata.settings['color'], 'custom');
    expect(appdata.settings['customThemeColor'], 0xFF009688);

    await tester.ensureVisible(find.text('Font size'));
    await tester.tap(find.text('Font size'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Large').last);
    await tester.pumpAndSettle();
    expect(appdata.settings['fontSizeScale'], 1.1);

    await tester.ensureVisible(find.text('Corner radius'));
    await tester.tap(find.text('Corner radius'));
    await tester.pumpAndSettle();
    final corners=find.widgetWithText(InlineSelectTile<String>, 'Corner radius');
    for (final label in ['Sharp', 'Standard', 'Rounded']) {
      final option=find.descendant(of:corners, matching:find.widgetWithText(TextButton,label));
      await tester.tap(option);
      await tester.pumpAndSettle();
      final button = tester.widget<TextButton>(option);
      expect(button.style!.overlayColor!.resolve({WidgetState.pressed}), Colors.transparent);
      expect(button.style!.splashFactory, NoSplash.splashFactory);
      final track = tester.widgetList<Container>(find.ancestor(
        of: option,
        matching: find.byType(Container),
      )).firstWhere((widget) => widget.padding == const EdgeInsets.all(4));
      expect((track.decoration! as BoxDecoration).borderRadius,
          BorderRadius.circular(12 * radiusScaleOf(label.toLowerCase())));
      expect(find.descendant(
        of: corners,
        matching: find.byType(AnimatedAlign),
      ), findsOneWidget);
    }
    await tester.pumpAndSettle();
    expect(appdata.settings['uiCornerRadius'], 'rounded');

    await waitForSettingsWrites(tester);
    expect(File('${dir.path}/appdata.json').readAsStringSync(),
        contains('"uiCornerRadius":"rounded"'));
  });

  test('download queue auto-retries failed tasks up to max attempts and stops when paused', () async {
    final snapshot = appdata.backupSettingsSnapshot();
    addTearDown(() => appdata.applyBackupSettings(snapshot));
    appdata.settings['downloadAutoRetry'] = true;

    final q = DownloadQueue.custom(
      read: () => null,
      write: (_) async {},
      discard: () {},
      decode: (_) => null,
      completed: (_) {},
      parallel: (_) => false,
      autoRetryDelay: (_) => const Duration(milliseconds: 20),
      maxAutoRetries: 2,
    );
    final task = _RetryFakeTask('comic-1');
    q.add(task);
    expect(task.resumeCalls, 1);

    task.fail();
    expect(q.hasActiveDownloads, isTrue);
    appdata.settings['downloadAutoRetry'] = false;
    await Future<void>.delayed(const Duration(milliseconds: 45));
    expect(task.resumeCalls, 1);
    expect(q.hasActiveDownloads, isFalse);
    appdata.settings['downloadAutoRetry'] = true;
    task.fail();
    expect(q.hasPendingRetry(task), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 45));
    expect(task.resumeCalls, 2);

    task.fail();
    await Future<void>.delayed(const Duration(milliseconds: 45));
    expect(task.resumeCalls, 3);

    // Exhausted maxAutoRetries=2 -> stays failed without scheduling another retry.
    task.fail();
    expect(q.hasPendingRetry(task), isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 45));
    expect(task.resumeCalls, 3);

    // Manual pause cancels pending retry.
    q.retryFailedComics();
    expect(task.resumeCalls, 4);
    task.fail();
    expect(q.hasPendingRetry(task), isTrue);
    q.pauseTask(task);
    expect(q.hasPendingRetry(task), isFalse);
  });

  test('per-anime playback memory persists rate, subtitle and stream per key', () {
    final store = <String, dynamic>{};
    AnimePlaybackMemory.rememberRate(store, 'bangumi:10', 1.5);
    AnimePlaybackMemory.rememberSubtitle(store, 'bangumi:10', 'CHS');
    AnimePlaybackMemory.rememberStream(store, 'src:1', 'Line B');

    expect(AnimePlaybackMemory.readRate(store, 'bangumi:10'), 1.5);
    expect(AnimePlaybackMemory.readSubtitle(store, 'bangumi:10'), 'CHS');
    expect(AnimePlaybackMemory.readStream(store, 'src:1'), 'Line B');
    expect(AnimePlaybackMemory.readRate(store, 'bangumi:99'), isNull);
  });

  test('theme helpers resolve custom seed, font scale, and corner radius', () {
    final snapshot = appdata.backupSettingsSnapshot();
    addTearDown(() => appdata.applyBackupSettings(snapshot));

    appdata.settings['color'] = 'custom';
    appdata.settings['customThemeColor'] = 0xFF009688;
    expect(resolveThemeSeed(appdata.settings, Colors.red), const Color(0xFF009688));
    expect(radiusScaleOf('sharp'), lessThan(1.0));
    expect(radiusScaleOf('rounded'), greaterThan(1.0));
    expect(fontScaleOf(1.2), 1.2);
    expect(fontScaleOf(5.0), 1.25);
  });

  testWidgets('storage cache page shows total storage breakdown', (tester) async {
    final root = Directory.systemTemp.createTempSync('venera-storage-');
    addTearDown(() => root.delete(recursive: true));
    App.dataPath = App.cachePath = root.path;
    final snapshot = appdata.backupSettingsSnapshot();
    addTearDown(() => appdata.applyBackupSettings(snapshot));
    appdata.settings['language'] = 'en-US';

    await tester.pumpWidget(
      MaterialApp(
        home: StorageCachePage(
          caches: AppCaches(root: root.path, imageSize: () async => 512),
          localSize: () async => 2048,
          videoSize: () async => 4096,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Total storage used'), findsOneWidget);
    expect(find.textContaining('Local comics'), findsOneWidget);
    expect(find.textContaining('Downloaded anime'), findsOneWidget);
    expect(find.textContaining('Total cache'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home counts and touch/mouse reordering respect hidden sections', (tester) async {
    try {
      sqlite3.version;
      DynamicLibrary.open('flutter_qjs_plugin.dll');
    } catch (_) {
      return;
    }
    final dir = Directory.systemTemp.createTempSync('venera-home-shortcut-');
    App.dataPath = App.cachePath = dir.path;
    final history = HistoryManager();
    await tester.runAsync(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => dir.path,
          );
      await history.init();
      JsEngine.cacheJsInit(File('assets/init.js').readAsBytesSync());
      await JsEngine().init();
      await ComicSourceManager().init();
      await LocalManager().init();
    });
    addTearDown(() {
      LocalManager().dispose();
      JsEngine().dispose();
      history.close();
      if (dir.existsSync()) {
        try {
          dir.deleteSync(recursive: true);
        } on FileSystemException catch (_) {}
      }
    });
    final snapshot = appdata.backupSettingsSnapshot();
    addTearDown(() => appdata.applyBackupSettings(snapshot));
    appdata.settings['language'] = 'en-US';
    HomeSection.apply(
      appdata.settings,
      ['shortcuts'],
      {'shortcuts'},
    );
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: HomePage())));
    await tester.pump();
    expect(find.text('Follow Updates'), findsOneWidget);
    expect(find.text('…'), findsNothing);

    HomeSection.apply(
      appdata.settings,
      ['shortcuts', 'calendar', 'local'],
      {'shortcuts', 'local'},
    );
    await tester.pumpAndSettle();
    final header = find.descendant(
      of: find.byKey(const ValueKey(HomeSection.local)),
      matching: find.text('Local'),
    );
    final start = tester.getCenter(header);
    final target = tester.getTopLeft(find.byKey(const ValueKey(HomeSection.shortcuts)));
    final drag = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 600));
    for (var y = start.dy; y > target.dy + 44; y -= 12) {
      await drag.moveTo(Offset(start.dx, y));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    await drag.up();
    await tester.pumpAndSettle();
    expect(HomeSection.ordered(appdata.settings).take(3), [
      HomeSection.local,
      HomeSection.calendar,
      HomeSection.shortcuts,
    ]);
    expect(HomeSection.calendar.visible(appdata.settings), isFalse);
    expect(tester.getCenter(header).dy, lessThan(start.dy));

    final origin = tester.getCenter(header);
    final mouse = await tester.startGesture(
      tester.getCenter(header),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 600));
    for (var y = origin.dy; y < start.dy; y += 12) {
      await mouse.moveTo(Offset(start.dx, y));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await mouse.up();
    await tester.pumpAndSettle();
    expect(HomeSection.ordered(appdata.settings).take(3), [
      HomeSection.shortcuts,
      HomeSection.calendar,
      HomeSection.local,
    ]);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  });

  testWidgets('AppCard scales corner radius with uiCornerRadius setting', (tester) async {
    final snapshot = appdata.backupSettingsSnapshot();
    addTearDown(() => appdata.applyBackupSettings(snapshot));

    appdata.settings['uiCornerRadius'] = 'sharp';
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AppCard(child: Text('Sharp')))),
    );
    var card = tester.widget<Card>(find.byType(Card));
    var shape = card.shape! as RoundedRectangleBorder;
    expect(
      shape.borderRadius,
      BorderRadius.circular(16 * radiusScaleOf('sharp')),
    );

    appdata.settings['uiCornerRadius'] = 'rounded';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AppCard(key: ValueKey('r'), child: Text('Rounded'))),
      ),
    );
    card = tester.widget<Card>(find.byType(Card));
    shape = card.shape! as RoundedRectangleBorder;
    expect(
      shape.borderRadius,
      BorderRadius.circular(16 * radiusScaleOf('rounded')),
    );
  });

  testWidgets('BangumiCalendarWidget renders PageStorage cached subjects on frame 1', (tester) async {
    final snapshot = appdata.backupSettingsSnapshot();
    addTearDown(() => appdata.applyBackupSettings(snapshot));
    appdata.settings['language'] = 'en-US';
    appdata.settings['showBangumiCalendar'] = true;

    final videoSource = _TestSource('video-cal', isVideoSource: true);
    ComicSourceManager().add(videoSource);
    addTearDown(() => ComicSourceManager().remove('video-cal'));

    final now = DateUtils.dateOnly(DateTime.now());
    final bucket = PageStorageBucket();
    const cachedSubject = BangumiSubject(
      id: 901,
      type: BangumiSubjectType.anime,
      name: 'Show901',
    );
    final key = 'home.bangumiCalendar.today.${now.year}-${now.month}-${now.day}';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PageStorage(
            bucket: bucket,
            child: Builder(
              builder: (context) {
                bucket.writeState(context, const [cachedSubject], identifier: key);
                return CustomScrollView(
                  slivers: [
                    BangumiCalendarWidget(
                      loadCalendar: () async => List.generate(
                        7,
                        (_) => const [cachedSubject],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    expect(find.text('Show901'), findsOneWidget);
    expect(find.byType(AppLoadingView), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
