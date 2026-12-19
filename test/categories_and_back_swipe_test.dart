import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app_page_route.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/pages/categories_page.dart';
import 'package:venera/utils/translations.dart';

class _FakeCategorySource implements ComicSource {
  _FakeCategorySource(this.key, this.name, {this.sections = 1});

  final int sections;

  @override
  final String key;

  @override
  final String name;

  @override
  bool get isEnabled => true;

  @override
  Map<String, Map<String, String>>? get translations => null;

  @override
  CategoryData get categoryData => CategoryData(
    title: name,
    key: key,
    enableRankingPage: false,
    buttons: [CategoryButtonData(label: 'Action $name', onTap: () {})],
    categories: [
      for (var i = 0; i < sections; i++)
        FixedCategoryPart('$name Tags', const []),
    ],
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(AppTranslation.init);

  group('HorizontalWheelTabSwitcher', () {
    test('detects horizontal dominance strictly over vertical scroll', () {
      expect(
        HorizontalWheelTabSwitcher.isHorizontalScroll(const Offset(100, 0)),
        isTrue,
      );
      expect(
        HorizontalWheelTabSwitcher.isHorizontalScroll(const Offset(-18, 4)),
        isTrue,
      );
      expect(
        HorizontalWheelTabSwitcher.isHorizontalScroll(const Offset(0, 100)),
        isFalse,
      );
      expect(
        HorizontalWheelTabSwitcher.isHorizontalScroll(const Offset(3, 20)),
        isFalse,
      );
      expect(
        HorizontalWheelTabSwitcher.isHorizontalScroll(const Offset(20, 20)),
        isFalse,
      );
    });

    test('switches once per continuous inertia stream and respects cooldown', () {
      var now = Duration.zero;
      final switcher = HorizontalWheelTabSwitcher(clock: () => now);

      // Accumulates small high-precision deltas until threshold.
      expect(switcher.handleScroll(dx: 12), 0);
      now += const Duration(milliseconds: 16);
      expect(switcher.handleScroll(dx: 10), 0);
      now += const Duration(milliseconds: 16);
      expect(switcher.handleScroll(dx: 10), 1);

      // Decaying inertia tail lasts past cooldown without triggering a second switch.
      for (final dx in [40.0, 35.0, 30.0, 25.0, 20.0, 18.0, 15.0, 12.0, 10.0]) {
        now += const Duration(milliseconds: 50);
        expect(switcher.handleScroll(dx: dx), 0);
      }

      // Pause ends the gesture; next scroll switches once more.
      now += const Duration(milliseconds: 200);
      expect(switcher.handleScroll(dx: 60), 1);
    });

    test('a small reversal does not unlock the same inertia stream', () {
      final switcher = HorizontalWheelTabSwitcher();
      var t = 0;
      expect(
        [
          for (final dx in [100.0, 40.0, -1.0, 20.0, 12.0])
            switcher.handleScroll(
              dx: dx,
              timestamp: Duration(milliseconds: 100 * t++),
            ),
        ],
        [1, 0, 0, 0, 0],
      );
    });

    test('sustained opposite motion can switch back without a pause', () {
      final switcher = HorizontalWheelTabSwitcher();
      var t = 0;
      expect(
        [
          for (final dx in [50.0, 20.0, 10.0, -15.0, -15.0])
            switcher.handleScroll(
              dx: dx,
              timestamp: Duration(milliseconds: 100 * t++),
            ),
        ],
        [1, 0, 0, 0, -1],
      );
    });

    test('allows reversal and fresh strong impulse after cooldown', () {
      var now = Duration.zero;
      final switcher = HorizontalWheelTabSwitcher(clock: () => now);

      expect(switcher.handleScroll(dx: 100), 1);
      // Explicit reversal during cooldown waits for cooldown.
      now += const Duration(milliseconds: 50);
      expect(switcher.handleScroll(dx: -100), 0);
      now += const Duration(milliseconds: 350);
      expect(switcher.handleScroll(dx: -100), -1);

      // Distinct strong impulse after cooldown without a long pause.
      now += const Duration(milliseconds: 100);
      expect(switcher.handleScroll(dx: -10), 0);
      now += const Duration(milliseconds: 130);
      expect(switcher.handleScroll(dx: -8), 0);
      now += const Duration(milliseconds: 130);
      expect(switcher.handleScroll(dx: -100), -1);
    });

    test('flips direction under RTL', () {
      var now = Duration.zero;
      final switcher = HorizontalWheelTabSwitcher(clock: () => now);
      expect(
        switcher.handleScroll(dx: 100, textDirection: TextDirection.rtl),
        -1,
      );
      now += const Duration(milliseconds: 400);
      expect(
        switcher.handleScroll(dx: -100, textDirection: TextDirection.rtl),
        1,
      );
    });
  });

  group('CategoriesPage interactions', () {
    late Map<String, dynamic> originalSettings;
    final addedKeys = <String>[];

    setUp(() {
      originalSettings = appdata.backupSettingsSnapshot();
      addedKeys.clear();
      for (final source in [
        _FakeCategorySource('hanime', 'Hanime1'),
        _FakeCategorySource('jm', 'JM'),
        _FakeCategorySource('pixiv', 'Pixiv'),
      ]) {
        ComicSourceManager().add(source);
        addedKeys.add(source.key);
      }
      appdata.settings['categories'] = ['hanime', 'jm', 'pixiv'];
    });

    tearDown(() {
      for (final key in addedKeys) {
        ComicSourceManager().remove(key);
      }
      appdata.applyBackupSettings(originalSettings);
    });

    Widget buildHost({Size size = const Size(400, 800)}) {
      return MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: size),
          child: const SizedBox.expand(child: CategoriesPage()),
        ),
      );
    }

    testWidgets('vertical wheel noise cannot move a short category sideways', (
      tester,
    ) async {
      await tester.pumpWidget(buildHost());
      await tester.pumpAndSettle();
      final page = tester.widget<PageView>(find.byType(PageView)).controller!;
      final pointer = TestPointer(28, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(const Offset(240, 350)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(12, 100)));
      await tester.pump();
      expect(page.position.pixels, 0);
    });

    testWidgets('dominant axis wins on a scrollable category', (tester) async {
      final source = _FakeCategorySource('long', 'Long', sections: 25);
      ComicSourceManager().add(source);
      addedKeys.add(source.key);
      appdata.settings['categories'] = ['hanime', 'long', 'pixiv'];
      await tester.pumpWidget(buildHost());
      await tester.pumpAndSettle();
      final controller = tester
          .widget<TabBarView>(find.byType(TabBarView))
          .controller!;
      controller.animateTo(1);
      await tester.pumpAndSettle();
      final list = Scrollable.of(
        tester.element(find.byType(SectionCard).first),
      ).position;
      expect(list.maxScrollExtent, greaterThan(120));
      final pointer = TestPointer(26, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(const Offset(240, 350)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(2, 100)));
      await tester.pumpAndSettle();
      expect(list.pixels, 100);
      expect(controller.index, 1);
      await tester.sendEventToBinding(pointer.scroll(const Offset(100, 2)));
      await tester.pumpAndSettle();
      expect(list.pixels, 100);
      expect(controller.index, 2);
    });

    testWidgets(
      'swiping blank area below cards switches tabs and preserves layout',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildHost(size: const Size(1400, 800)));
        await tester.pumpAndSettle();

        // Top-aligned and constrained to maxWidth: 1200 on wide viewports.
        final cardRect = tester.getRect(find.byType(SectionCard).first);
        expect(cardRect.width, lessThanOrEqualTo(1200));
        expect(cardRect.top, lessThan(120));

        final tabBarView = tester.widget<TabBarView>(find.byType(TabBarView));
        expect(tabBarView.controller!.index, 0);

        // Drag left on the blank space near the bottom of the page.
        final blankStart = const Offset(700, 650);
        await tester.dragFrom(blankStart, const Offset(-800, 0));
        await tester.pumpAndSettle();
        expect(tabBarView.controller!.index, 1);

        // Drag right on the blank space to go back.
        await tester.dragFrom(blankStart, const Offset(800, 0));
        await tester.pumpAndSettle();
        expect(tabBarView.controller!.index, 0);
      },
    );

    testWidgets(
      'desktop horizontal wheel over body switches tabs; inertia and dy do not',
      (tester) async {
        tester.view.physicalSize = const Size(420, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildHost(size: const Size(420, 800)));
        await tester.pumpAndSettle();

        final tabBarView = tester.widget<TabBarView>(find.byType(TabBarView));
        final controller = tabBarView.controller!;
        expect(controller.index, 0);

        // Horizontal wheel over the blank area below cards switches 0 -> 1.
        final pointer = TestPointer(10, PointerDeviceKind.mouse);
        const blankPoint = Offset(210, 680);
        var time = const Duration(milliseconds: 100);
        await tester.sendEventToBinding(
          pointer.hover(blankPoint, timeStamp: time),
        );
        await tester.sendEventToBinding(
          pointer.scroll(const Offset(100, 0), timeStamp: time),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(controller.index, 1);

        // Decaying inertia tail arriving immediately after switch does not jump to tab 2
        // and does not interrupt TabBarView's warp animation back to tab 0.
        for (final dx in [60.0, 40.0, 30.0, 20.0, 10.0]) {
          time += const Duration(milliseconds: 20);
          await tester.sendEventToBinding(
            pointer.scroll(Offset(dx, 0), timeStamp: time),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
        await tester.pumpAndSettle();
        expect(controller.index, 1);

        // Vertical wheel does not switch tabs.
        time += const Duration(milliseconds: 50);
        await tester.sendEventToBinding(
          pointer.scroll(const Offset(0, 120), timeStamp: time),
        );
        await tester.pumpAndSettle();
        expect(controller.index, 1);

        // Cancel inertia and switch over a card 1 -> 2.
        time += const Duration(milliseconds: 10);
        await tester.sendEventToBinding(
          pointer.scrollInertiaCancel(timeStamp: time),
        );
        final cardPoint = tester.getCenter(find.byType(SectionCard).first);
        await tester.sendEventToBinding(
          pointer.hover(cardPoint, timeStamp: time),
        );
        time += const Duration(milliseconds: 400);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.sendEventToBinding(
          pointer.scroll(const Offset(100, 0), timeStamp: time),
        );
        await tester.pumpAndSettle();
        expect(controller.index, 2);

        // Horizontal wheel over the top tab bar never switches tabs.
        final tabBarPoint = Offset(
          tester.getRect(find.byType(AppTabBar)).right - 12,
          tester.getRect(find.byType(AppTabBar)).center.dy,
        );
        time += const Duration(milliseconds: 400);
        await tester.sendEventToBinding(
          pointer.hover(tabBarPoint, timeStamp: time),
        );
        await tester.sendEventToBinding(
          pointer.scroll(const Offset(-100, 0), timeStamp: time),
        );
        await tester.pumpAndSettle();
        expect(controller.index, 2);
      },
    );
  });

  group('IOSBackGestureDetector', () {
    testWidgets(
      'does not steal horizontal swipe from TabBarView when disabled',
      (tester) async {
        final controller = TabController(length: 3, vsync: const TestVSync());
        addTearDown(controller.dispose);
        var startedPop = false;

        await tester.pumpWidget(
          MaterialApp(
            home: IOSBackGestureDetector(
              gestureWidth: 40,
              enabledCallback: () => false,
              onStartPopGesture: () {
                startedPop = true;
                throw StateError('Should not start pop gesture when disabled');
              },
              child: Scaffold(
                body: TabBarView(
                  controller: controller,
                  children: [
                    for (var i = 0; i < 3; i++)
                      SingleChildScrollView(
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: SizedBox(height: 100, child: Text('Page $i')),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        controller.index = 1;
        await tester.pumpAndSettle();

        // Swipe right in the blank area below content.
        await tester.dragFrom(const Offset(150, 500), const Offset(500, 0));
        await tester.pumpAndSettle();
        expect(startedPop, isFalse);
        expect(controller.index, 0);
      },
    );

    testWidgets('preserves left-edge back swipe when enabled', (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      var popStarts = 0;

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: const Scaffold(body: Text('Root')),
        ),
      );
      final routeController = AnimationController(
        vsync: const TestVSync(),
        value: 1,
      );
      addTearDown(routeController.dispose);
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (context) => IOSBackGestureDetector(
            gestureWidth: 40,
            enabledCallback: () => true,
            onStartPopGesture: () {
              popStarts++;
              return IOSBackGestureController(
                routeController,
                navigator.currentState!,
              );
            },
            child: const Scaffold(body: SizedBox.expand(child: Text('Detail'))),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.dragFrom(const Offset(10, 300), const Offset(150, 0));
      await tester.pumpAndSettle();
      expect(popStarts, 1);
    });

    testWidgets(
      'enabled back swipe yields to full-viewport TabBarView blank area',
      (tester) async {
        final controller = TabController(length: 3, vsync: const TestVSync());
        addTearDown(controller.dispose);
        var popStarts = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: IOSBackGestureDetector(
              gestureWidth: 40,
              enabledCallback: () => true,
              onStartPopGesture: () {
                popStarts++;
                throw StateError('Should yield to TabBarView');
              },
              child: Scaffold(
                body: TabBarView(
                  controller: controller,
                  children: [
                    for (var i = 0; i < 3; i++)
                      SingleChildScrollView(
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: SizedBox(height: 100, child: Text('Page $i')),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        controller.index = 1;
        await tester.pumpAndSettle();

        // Swipe right far from the left edge in the blank space below content.
        await tester.dragFrom(const Offset(150, 500), const Offset(500, 0));
        await tester.pumpAndSettle();
        expect(popStarts, 0);
        expect(controller.index, 0);
      },
    );
  });
}
