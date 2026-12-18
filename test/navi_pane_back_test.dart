import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/network/download_notification.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => DownloadNotification.keepAppOpen.value = false);

  /// What the app last told the platform: whether it handles Back itself.
  /// When it says no, Android closes the activity without asking Flutter.
  Future<List<bool>> pumpPane(
    WidgetTester tester,
    GlobalKey<NavigatorState> navigatorKey,
  ) async {
    var reports = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        onNavigationNotification: (notification) {
          reports.add(notification.canHandlePop);
          return true;
        },
        home: NaviPane(
          paneItems: [
            PaneItemEntry(label: 'A', icon: Icons.home, activeIcon: Icons.home),
            PaneItemEntry(label: 'B', icon: Icons.star, activeIcon: Icons.star),
            PaneItemEntry(
              label: 'C',
              icon: Icons.person,
              activeIcon: Icons.person,
            ),
          ],
          paneActions: const [],
          pageBuilder: (page) => Text('page $page'),
          observer: NaviObserver(),
          navigatorKey: navigatorKey,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return reports;
  }

  testWidgets('tabs show one page and retarget an unfinished exit', (
    tester,
  ) async {
    await pumpPane(tester, GlobalKey<NavigatorState>());
    final pane = tester.state<NaviPaneState>(find.byType(NaviPane));
    pane.updatePage(1);
    await tester.pump();
    await tester.pump(AppDuration.tabExit ~/ 2);
    expect(find.text('page 0'), findsOneWidget);
    expect(find.text('page 1'), findsNothing);
    pane.updatePage(2);
    await tester.pump(
      AppDuration.tabExit ~/ 2 + const Duration(milliseconds: 1),
    );
    expect(find.text('page 0'), findsNothing);
    expect(find.text('page 1'), findsNothing);
    expect(find.text('page 2'), findsOneWidget);
    await tester.pumpAndSettle();
    pane.updatePage(1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    pane.updatePage(2);
    await tester.pumpAndSettle();
    expect(find.text('page 2'), findsOneWidget);
  });

  testWidgets('reduced motion swaps tabs immediately', (tester) async {
    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
      tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    await pumpPane(tester, GlobalKey<NavigatorState>());
    tester.state<NaviPaneState>(find.byType(NaviPane)).updatePage(1);
    await tester.pump();
    expect(find.text('page 1'), findsOneWidget);
    expect(find.text('page 0'), findsNothing);
    await tester.pumpAndSettle();
  });

  testWidgets('Back stays with the app after a sub page closes while a '
      'download runs', (tester) async {
    var navigatorKey = GlobalKey<NavigatorState>();
    var reports = await pumpPane(tester, navigatorKey);
    expect(reports.last, isFalse);

    DownloadNotification.keepAppOpen.value = true;
    await tester.pumpAndSettle();
    expect(reports.last, isTrue);

    navigatorKey.currentState!.push(
      MaterialPageRoute(builder: (_) => const Text('details')),
    );
    await tester.pumpAndSettle();
    expect(reports.last, isTrue);

    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(reports.last, isTrue);
  });

  testWidgets('Back closes the app again without downloads', (tester) async {
    var navigatorKey = GlobalKey<NavigatorState>();
    var reports = await pumpPane(tester, navigatorKey);

    navigatorKey.currentState!.push(
      MaterialPageRoute(builder: (_) => const Text('details')),
    );
    await tester.pumpAndSettle();
    expect(reports.last, isTrue);

    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(reports.last, isFalse);
  });

  testWidgets('switching tabs mid-fling preserves scroll offset', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: NaviPane(
          paneItems: [
            PaneItemEntry(label: 'A', icon: Icons.home, activeIcon: Icons.home),
            PaneItemEntry(label: 'B', icon: Icons.star, activeIcon: Icons.star),
          ],
          paneActions: const [],
          pageBuilder: (page) => page == 0
              ? ListView.builder(
                  key: const PageStorageKey('list-0'),
                  physics: const BouncingScrollPhysics(),
                  itemCount: 100,
                  itemExtent: 60,
                  itemBuilder: (_, index) => Text('item $index'),
                )
              : const Text('page 1'),
          observer: NaviObserver(),
          navigatorKey: GlobalKey<NavigatorState>(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.fling(find.byType(ListView), const Offset(0, -500), 2000);
    await tester.pump(const Duration(milliseconds: 50));

    final listScrollable = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Scrollable),
    );
    final scrollableBefore = tester.state<ScrollableState>(listScrollable);
    final offsetBeforeSwitch = scrollableBefore.position.pixels;
    expect(scrollableBefore.position.isScrollingNotifier.value, isTrue);
    expect(offsetBeforeSwitch, greaterThan(0));

    final pane = tester.state<NaviPaneState>(find.byType(NaviPane));
    pane.updatePage(1);
    await tester.pump();
    await tester.pump(AppDuration.tabExit + const Duration(milliseconds: 1));
    await tester.pump();
    expect(find.byType(ListView), findsNothing);
    expect(find.text('page 1'), findsOneWidget);

    pane.updatePage(0);
    await tester.pumpAndSettle();
    expect(find.byType(ListView), findsOneWidget);

    final scrollableAfter = tester.state<ScrollableState>(listScrollable);
    expect(
      scrollableAfter.position.pixels,
      greaterThanOrEqualTo(offsetBeforeSwitch),
    );
  });

  testWidgets(
    'switching tabs mid-fling preserves scroll offset with reduced motion',
    (tester) async {
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: NaviPane(
            paneItems: [
              PaneItemEntry(
                label: 'A',
                icon: Icons.home,
                activeIcon: Icons.home,
              ),
              PaneItemEntry(
                label: 'B',
                icon: Icons.star,
                activeIcon: Icons.star,
              ),
            ],
            paneActions: const [],
            pageBuilder: (page) => page == 0
                ? ListView.builder(
                    key: const PageStorageKey('list-0'),
                    physics: const BouncingScrollPhysics(),
                    itemCount: 100,
                    itemExtent: 60,
                    itemBuilder: (_, index) => Text('item $index'),
                  )
                : const Text('page 1'),
            observer: NaviObserver(),
            navigatorKey: GlobalKey<NavigatorState>(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.fling(find.byType(ListView), const Offset(0, -500), 2000);
      await tester.pump(const Duration(milliseconds: 50));

      final listScrollable = find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      );
      final scrollableBefore = tester.state<ScrollableState>(listScrollable);
      final offsetBeforeSwitch = scrollableBefore.position.pixels;
      expect(scrollableBefore.position.isScrollingNotifier.value, isTrue);
      expect(offsetBeforeSwitch, greaterThan(0));

      final pane = tester.state<NaviPaneState>(find.byType(NaviPane));
      pane.updatePage(1);
      await tester.pump();
      expect(find.byType(ListView), findsNothing);
      expect(find.text('page 1'), findsOneWidget);

      pane.updatePage(0);
      await tester.pumpAndSettle();
      expect(find.byType(ListView), findsOneWidget);

      final scrollableAfter = tester.state<ScrollableState>(listScrollable);
      expect(scrollableAfter.position.pixels, closeTo(offsetBeforeSwitch, 1.0));
    },
  );
}
