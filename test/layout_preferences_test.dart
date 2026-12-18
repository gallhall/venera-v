import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/home_layout.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/explore_page.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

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
      for (final editor in [setHomeLayoutWidget, setExplorePagesWidget]) {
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
        expect(find.byType(Switch), findsWidgets);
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
}
