import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_source/source_installation.dart';
import 'package:venera/foundation/home_layout.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/explore_page.dart';
import 'package:venera/pages/home_page.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

class _NamedSource implements ComicSource {
  _NamedSource(
    this.key, {
    required this.name,
    required this.exploreTitle,
    this.isEnabled = true,
  });

  @override
  final String key;
  @override
  final String name;
  final String exploreTitle;
  @override
  final bool isEnabled;
  @override
  bool get isVideoSource => false;
  @override
  Map<String, Map<String, String>>? get translations => null;
  @override
  SearchPageData? get searchPageData => const SearchPageData(null, null, null);
  @override
  CategoryData get categoryData => CategoryData(
    title: name,
    key: 'cat_$key',
    categories: const [],
    enableRankingPage: false,
  );
  @override
  FavoriteData get favoriteData => FavoriteData(
    key: 'fav_$key',
    title: name,
    multiFolder: false,
    loadComic: null,
    loadNext: null,
    loadFolders: null,
    addOrDelFavorite: null,
  );
  @override
  late final explorePages = [
    ExplorePageData(
      exploreTitle,
      ExplorePageType.multiPageComicList,
      null,
      null,
      null,
      null,
    ),
  ];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Source implements ComicSource {
  @override
  CategoryData get categoryData => const CategoryData(
    title: 'Genres', key: 'genres', categories: [], enableRankingPage: false,
  );
  @override
  String get name => 'Video source';
  @override
  String get key => 'video';
  @override
  bool get isEnabled => true;
  @override
  bool get isVideoSource => true;
  @override
  Map<String, Map<String, String>>? get translations => null;
  @override
  final explorePages = [
    ExplorePageData(
      'New',
      ExplorePageType.multiPageComicList,
      null,
      null,
      null,
      null,
    ),
  ];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await AppTranslation.init();
    final temp = Directory.systemTemp.createTempSync('layout-');
    App.dataPath = App.cachePath = temp.path;
    addTearDown(() async {
      await appdata.withDataWriteLock(() async {});
      await temp.delete(recursive: true);
    });
  });
  setUp(() {
    final snapshot = appdata.backupSettingsSnapshot();
    addTearDown(() => appdata.applyBackupSettings(snapshot));
    appdata.settings['language'] = 'en-US';
  });
  testWidgets('section header separates the count and action', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 320,
          child: SectionCard(
            icon: Icons.folder,
            title: 'Local',
            actions: [
              AppBadge('12'),
              FilledButton.tonal(onPressed: () {}, child: const Text('Import')),
            ],
            body: const SizedBox(),
          ),
        ),
      ),
    ));
    final button = tester.getTopLeft(find.byType(FilledButton)).dx;
    final badge = tester.getTopRight(find.byType(AppBadge)).dx;
    expect(button - badge, greaterThanOrEqualTo(8));
  });

  testWidgets('switch hover is inset but the full row accepts taps', (tester) async {
    const key = ValueKey('switch row');
    var enabled = false;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(hoverColor: Colors.blue.withValues(alpha: 0.06)),
      home: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: key,
          child: Material(
            color: Colors.white,
            child: SizedBox(
              width: 320,
              height: 64,
              child: AppSwitchTile(
                title: const Text('Row'),
                value: enabled,
                onChanged: (value) => enabled = value,
              ),
            ),
          ),
        ),
      ),
    ));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(600, 400));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(const Offset(150, 32));
    await tester.pumpAndSettle();
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
    final pixels = await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return bytes!;
    });
    int pixel(int x, int y) => pixels!.getUint32((320 * y + x) * 4);
    expect(pixel(150, 32), isNot(0xffffffff));
    expect(pixel(2, 32), 0xffffffff);
    expect(pixel(150, 0), 0xffffffff);
    expect(pixel(8, 2), 0xffffffff);
    await tester.tapAt(const Offset(2, 32));
    expect(enabled, isTrue);
  });

  test(
    'home settings preserve order, ignore unknown ids and share the calendar switch',
    () {
      final settings = appdata.settings;
      HomeSection.apply(
        settings,
        ['later', 'older', 'later', 'sync'],
        {'sync', 'later'},
      );
      final all = HomeSection.ordered(settings);
      expect(all.take(2), [HomeSection.later, HomeSection.sync]);
      expect(all.toSet(), HomeSection.values.toSet());
      expect(all.where((s) => s.visible(settings)), [
        HomeSection.later,
        HomeSection.sync,
      ]);
      expect(settings['showBangumiCalendar'], isFalse);
      settings['showBangumiCalendar'] = true;
      expect(HomeSection.calendar.visible(settings), isTrue);
    },
  );

  test(
    'trending selection survives source removal and legacy titles still work',
    () {
      final source = _Source();
      final catalog = ExploreCatalog([source]);
      final key = ExploreCatalog.id(source.key, 'New');
      final settings = appdata.settings;
      settings['explore_pages'] = ['New', ExploreCatalog.trending];
      ComicSourceManager().add(source);
      addTearDown(() => ComicSourceManager().remove(source.key));
      expect(catalog.configured(settings), [key, ExploreCatalog.trending]);
      settings['showBangumiTrendingInExplore'] = false;
      expect(catalog.configured(settings), [key]);
      settings['showBangumiTrendingInExplore'] = true;
      settings['explore_pages'] = ['New'];
      expect(catalog.configured(settings), [ExploreCatalog.trending, key]);
      ComicSourceManager().remove(source.key);
      expect(ExploreCatalog([]).configured(settings), isEmpty);
    },
  );

  testWidgets(
    'wheel tabs keep diagonal gestures out of smooth vertical scrolling',
    (tester) async {
      final tabs = TabController(length: 2, vsync: const TestVSync());
      final scroll = ScrollController();
      addTearDown(tabs.dispose);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: WheelTabBarView(
            controller: tabs,
            children: [
              SmoothCustomScrollView(
                controller: scroll,
                slivers: const [
                  SliverToBoxAdapter(child: SizedBox(height: 2400)),
                ],
              ),
              const SizedBox(),
            ],
          ),
        ),
      );
      final pointer = TestPointer(11, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(const Offset(200, 200)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(2, 100)));
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
      final before = scroll.offset;
      await tester.sendEventToBinding(pointer.scroll(const Offset(100, 20)));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(scroll.offset, before);
      expect(tabs.index, 1);
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'desktop horizontal wheel switches explore tabs once per gesture',
    (tester) async {
      final source = _Source();
      source.explorePages.clear();
      for (final name in ['New', 'Old', 'Popular']) {
        source.explorePages.add(
          ExplorePageData(
            name,
            ExplorePageType.multiPageComicList,
            (page) async => const Res([], subData: 1),
            null,
            null,
            null,
          ),
        );
      }
      appdata.settings['explore_pages'] = ['New', 'Old', 'Popular'];
      appdata.settings['showBangumiTrendingInExplore'] = false;
      ComicSourceManager().add(source);
      addTearDown(() => ComicSourceManager().remove(source.key));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NaviPane(
              paneItems: [
                PaneItemEntry(
                  label: 'Explore',
                  icon: Icons.home,
                  activeIcon: Icons.home,
                ),
              ],
              paneActions: const [],
              pageBuilder: (_) => const ExplorePage(),
              observer: NaviObserver(),
              navigatorKey: GlobalKey<NavigatorState>(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final view = find.byType(TabBarView);
      final tabs = tester.widget<TabBarView>(view).controller!;
      expect(tabs.length, 3);
      final pointer = TestPointer(10, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(tester.getCenter(view)));
      Future<void> wheel(double dx, double dy, int ms) async {
        await tester.sendEventToBinding(
          pointer.scroll(Offset(dx, dy), timeStamp: Duration(milliseconds: ms)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }

      await wheel(100, 0, 100);
      expect(tabs.index, 1);
      await wheel(60, 0, 120);
      await wheel(40, 0, 140);
      await tester.pumpAndSettle();
      expect(tabs.index, 1);
      await wheel(12, 100, 600);
      expect(tabs.offset, 0);
      expect(tabs.index, 1);
      await wheel(-100, 2, 1000);
      await tester.pumpAndSettle();
      expect(tabs.index, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('replacing an explore definition with the same title reloads its pager', (tester) async {
    final requests = <int>[];
    _Source source(int version) {
      final item = _Source();
      item.explorePages[0] = ExplorePageData('New', ExplorePageType.multiPageComicList,
        (page) async {
          requests.add(version);
          return const Res([], subData: 1);
        }, null,null,null);
      return item;
    }
    appdata.settings['explore_pages'] = ['New'];
    appdata.settings['showBangumiTrendingInExplore'] = false;
    final manager = ComicSourceManager()..add(source(1));
    addTearDown(() => manager.remove('video'));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: NaviPane(
      paneItems: [PaneItemEntry(label:'Explore',icon:Icons.home,activeIcon:Icons.home)],
      paneActions: const [], pageBuilder: (_) => const ExplorePage(),
      observer: NaviObserver(), navigatorKey: GlobalKey<NavigatorState>(),
    ))));
    await tester.pumpAndSettle();
    expect(requests,[1]);
    manager.notifyStateChange();
    await tester.pumpAndSettle();
    expect(requests,[1]);
    manager.replaceInstalledSource(source(2));
    await tester.pumpAndSettle();
    expect(requests,[1,2]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('category management preserves hidden positions', (tester) async {
    final source = _Source();
    ComicSourceManager().add(source);
    addTearDown(() => ComicSourceManager().remove(source.key));
    appdata.settings['categories'] = ['genres', 'missing'];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: setCategoryPagesWidget())));
    await tester.pumpAndSettle();
    expect(find.byType(ReorderableDragStartListener), findsWidgets);
    Future<void> toggle() async {
      await tester.runAsync(() async {
        final toggle = tester.widget<Switch>(find.byType(Switch));
        toggle.onChanged!(!toggle.value);
        await appdata.withDataWriteLock(() async {});
      });
    }
    await toggle();
    await tester.pumpAndSettle();
    expect(appdata.settings['categories'], ['missing']);
    expect(appdata.settings['categoryPageOrder'], ['genres', 'missing']);
    await toggle();
    await tester.pumpAndSettle();
    expect(appdata.settings['categories'], ['genres', 'missing']);
  });

  testWidgets('home search bar opens the shared layout editor directly', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
      body: CustomScrollView(slivers: [HomeSearchBar()]),
    )));
    await tester.tap(find.byTooltip('Home layout'));
    await tester.pumpAndSettle();
    expect(find.byType(AppLayoutEditor), findsOneWidget);
    expect(find.byType(ReorderableDragStartListener), findsWidgets);
  });

  testWidgets('sorting moves only measured active rows', (tester) async {
    List<String>? saved;
    await tester.pumpWidget(MaterialApp(home: AppLayoutEditor(
      title: 'Sources',
      rows: {
        for (final id in ['a', 'b', 'c', 'd'])
          id: (title: id, subtitle: null, icon: Icons.search),
      },
      order: const ['a', 'b', 'c', 'd', 'missing'],
      visible: const {'a', 'c', 'd', 'missing'},
      sort: (ids, cancelled, refresh) async {
        expect(ids, ['a', 'c', 'd']);
        return ['d', 'a'];
      },
      apply: (order, visible) => saved = List.of(order),
    )));
    await tester.tap(find.byType(AppSpeedTestButton));
    await tester.pumpAndSettle();
    expect(saved, ['d', 'b', 'c', 'a', 'missing']);
  });

  test('list feedback stays inside a rounded inset without shrinking hit targets', () {
    final path = AppListTileShape().getOuterPath(const Rect.fromLTWH(0, 0, 320, 56));
    expect(path.getBounds(), const Rect.fromLTRB(8, 2, 312, 54));
    expect(path.contains(const Offset(8, 2)), isFalse);
    expect(path.contains(const Offset(160, 28)), isTrue);
  });

  testWidgets('layout editors fit narrow screens with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final lang in ['zh-CN', 'en-US']) {
      appdata.settings['language'] = lang;
      appdata.settings['explore_pages'] = ['old page'];
      appdata.settings['favorites'] = ['unavailable'];
      appdata.settings['searchSources'] = ['unavailable'];
      for (final editor in [
        setHomeLayoutWidget,
        setExplorePagesWidget,
        setFavoritesPagesWidget,
        () => setSearchSourcesWidget(),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
                child: KeyedSubtree(key: UniqueKey(), child: editor()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AppLayoutEditor), findsOneWidget);
        if (editor == setHomeLayoutWidget || editor == setExplorePagesWidget) {
          expect(find.byType(Switch), findsWidgets);
        }
        expect(find.byType(ReorderableDragStartListener), findsWidgets);
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets(
    'hidden explore pages keep their position and unavailable pages can be cleared',
    (tester) async {
      final source = _Source();
      ComicSourceManager().add(source);
      addTearDown(() => ComicSourceManager().remove(source.key));
      final id = ExploreCatalog.id(source.key, 'New');
      final settings = appdata.settings;
      settings['explore_pages'] = [id, 'missing'];
      Future<void> open() => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KeyedSubtree(
              key: UniqueKey(),
              child: setExplorePagesWidget(),
            ),
          ),
        ),
      );
      Future<void> change(VoidCallback action) async {
        await tester.runAsync(() async {
          action();
          await appdata.withDataWriteLock(() async {});
        });
        await tester.pumpAndSettle();
      }

      await open();
      await change(
        () => tester
            .widget<ReorderableListView>(find.byType(ReorderableListView))
            .onReorder(1, 0),
      );
      await change(
        () =>
            tester.widget<Switch>(find.byType(Switch).first).onChanged!(false),
      );
      await open();
      expect(tester.widget<Switch>(find.byType(Switch).first).value, isFalse);
      expect(settings['explore_pages'], [ExploreCatalog.trending, 'missing']);
      await change(
        () => tester.widget<Switch>(find.byType(Switch).first).onChanged!(true),
      );
      await change(
        () => tester
            .widget<TextButton>(
              find.widgetWithText(TextButton, 'Remove unavailable pages (1)'),
            )
            .onPressed!(),
      );
      expect(settings['explore_pages'], [id, ExploreCatalog.trending]);
      expect(settings['explorePageOrder'], [id, ExploreCatalog.trending]);
    },
  );

  testWidgets('selected tab follows stable key across reordering and removal', (
    tester,
  ) async {
    final bucket = PageStorageBucket();
    Future<TabController> show(List<String> ids) async {
      final controller = TabController(
        length: ids.length,
        vsync: const TestVSync(),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PageStorage(
              bucket: bucket,
              child: AppTabBar(
                key: const PageStorageKey('tabs'),
                rememberTabByKey: true,
                controller: controller,
                tabs: [for (final id in ids) Tab(text: id, key: Key(id))],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return controller;
    }

    final first = await show(['a', 'b', 'c']);
    first.index = 1;
    await tester.pumpAndSettle();
    expect((await show(['c', 'a', 'b'])).index, 2);
    expect((await show(['a', 'c'])).index, 0);
  });

  testWidgets(
    'deleting and reinstalling a source moves its pages to the end in editors',
    (tester) async {
      final alpha = _NamedSource('alpha', name: 'Alpha', exploreTitle: 'A');
      final beta = _NamedSource(
        'beta',
        name: 'Beta',
        exploreTitle: 'B',
        isEnabled: false,
      );
      final alphaExplore = ExploreCatalog.id(alpha.key, alpha.exploreTitle);
      final betaExplore = ExploreCatalog.id(beta.key, beta.exploreTitle);
      final manager = ComicSourceManager()
        ..add(alpha)
        ..add(beta);
      addTearDown(() {
        manager.remove(alpha.key);
        manager.remove(beta.key);
      });

      final settings = appdata.settings;
      settings.updateLayout({
        'explore_pages': [ExploreCatalog.trending, alphaExplore, betaExplore],
        'explorePageOrder': [ExploreCatalog.trending, alphaExplore, betaExplore],
        'categories': ['cat_alpha', 'cat_beta'],
        'categoryPageOrder': ['cat_alpha', 'cat_beta'],
        'favorites': ['fav_alpha', 'fav_beta'],
        'favoritePageOrder': ['fav_alpha', 'fav_beta'],
      });

      settings.updateLayout({
        'searchSources': ['alpha', 'beta'],
        'searchSourceOrder': ['alpha', 'beta'],
      });
      manager.remove(alpha.key);
      await tester.runAsync(() async {
        SourceInstallation.validatePages();
        await appdata.withDataWriteLock(() async {});
      });

      expect(settings['explore_pages'], [ExploreCatalog.trending, betaExplore]);
      expect(settings['explorePageOrder'], [ExploreCatalog.trending, betaExplore]);
      expect(settings['categories'], ['cat_beta']);
      expect(settings['categoryPageOrder'], ['cat_beta']);
      expect(settings['favorites'], ['fav_beta']);
      expect(settings['favoritePageOrder'], ['fav_beta']);

      expect(settings['searchSources'], ['beta']);
      expect(settings['searchSourceOrder'], ['beta']);

      // Simulate a stale saved order left over from an older version before reinstalling.
      settings.updateLayout({
        'explorePageOrder': [ExploreCatalog.trending, alphaExplore, betaExplore],
        'categoryPageOrder': ['cat_alpha', 'cat_beta'],
        'favoritePageOrder': ['fav_alpha', 'fav_beta'],
      });

      settings.updateLayout({
        'searchSources': ['alpha', 'beta'],
        'searchSourceOrder': ['alpha', 'beta'],
      });
      SourceInstallation.includePages(alpha);
      expect(settings['searchSources'], ['beta', 'alpha']);
      expect(settings['searchSourceOrder'], ['beta']);
      manager.add(alpha);

      expect(settings['explore_pages'], [ExploreCatalog.trending, betaExplore, alphaExplore]);
      expect(settings['explorePageOrder'], [ExploreCatalog.trending, betaExplore]);
      expect(settings['categories'], ['cat_beta', 'cat_alpha']);
      expect(settings['categoryPageOrder'], ['cat_beta']);
      expect(settings['favorites'], ['fav_beta', 'fav_alpha']);
      expect(settings['favoritePageOrder'], ['fav_beta']);

      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: setExplorePagesWidget())),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<AppLayoutEditor>(find.byType(AppLayoutEditor)).order,
        [ExploreCatalog.trending, betaExplore, alphaExplore],
      );
    },
  );
}
