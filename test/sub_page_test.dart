import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);
  late String oldLanguage;
  setUp(() {
    oldLanguage = appdata.settings['language'];
    appdata.settings['language'] = 'en-US';
  });
  tearDown(() {
    appdata.settings['language'] = oldLanguage;
  });

  void viewport(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  const bodyKey = ValueKey('body');

  for (final picker in [true, false]) {
    testWidgets('right panel slides its own width both ways, picker=$picker',
        (tester) async {
      viewport(tester, const Size(1600, 800));
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      final home = tester.element(find.byType(Scaffold));
      const content = SizedBox.expand(key: bodyKey);
      final result = picker
          ? showSidePicker<int>(home, title: 'Episodes', options: const {},
              content: content)
          : showSubPage<int>(home, content, width: 480);
      await tester.pump();
      final body = find.byKey(bodyKey);
      double left() => tester.getTopLeft(body).dx;
      final route = ModalRoute.of(tester.element(body))!;
      expect(route.transitionDuration, const Duration(milliseconds: 300));
      expect(route.reverseTransitionDuration, const Duration(milliseconds: 250));
      expect(left(), closeTo(1600, 0.1));
      await tester.pump(const Duration(milliseconds: 150));
      final halfway = left();
      expect(halfway, inExclusiveRange(1120, 1600));
      await tester.pumpAndSettle();
      expect(left(), closeTo(1120, 0.1));
      await tester.tapAt(const Offset(60, 300));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 125));
      expect(left(), closeTo(halfway, 0.1));
      await tester.pumpAndSettle();
      expect(body, findsNothing);
      expect(await result, isNull);
    });
  }

  testWidgets('landscape phone slides in with a fading barrier', (tester) async {
    viewport(tester, const Size(568, 320));
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final home = tester.element(find.byType(Scaffold));
    showSidePanel<void>(
      home,
      title: 'Episodes',
      builder: (_) => const SizedBox.expand(key: bodyKey),
    );
    await tester.pump();
    final barrier = tester.widget<AnimatedModalBarrier>(
      find.byType(AnimatedModalBarrier).last,
    );
    await tester.pump(const Duration(milliseconds: 150));
    final alpha = barrier.color.value!.a;
    expect(alpha, greaterThan(0));
    expect(tester.getTopLeft(find.byKey(bodyKey)).dx, inExclusiveRange(208, 568));
    await tester.pumpAndSettle();
    expect(barrier.color.value!.a, greaterThan(alpha));
    Navigator.pop(home);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 125));
    expect(barrier.color.value!.a, closeTo(alpha, 0.01));
    await tester.pumpAndSettle();
  });

  testWidgets('portrait phone picker still opens from the bottom', (tester) async {
    viewport(tester, const Size(360, 800));
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    showSidePicker<int>(
      tester.element(find.byType(Scaffold)),
      title: 'Episodes',
      options: const {1: 'Episode 1'},
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final sheet = find.byType(BottomSheet);
    final opening = tester.getTopLeft(sheet);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(sheet).dx, opening.dx);
    expect(tester.getTopLeft(sheet).dy, lessThan(opening.dy));
  });

  Future<Future<String?>> open(WidgetTester tester, {double width = 500}) async {
    late BuildContext home;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        home = context;
        return const Scaffold(body: SizedBox.expand());
      }),
    ));
    final result = showSubPage<String>(
      home,
      SubPage(
        title: 'A very long sub-page title that must leave room for an action',
        actions: [
          IconButton(
            tooltip: 'Search',
            onPressed: () {},
            icon: const Icon(Icons.search_outlined),
          ),
        ],
        body: Builder(
          builder: (context) => ListView(
            key: bodyKey,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context, 'picked'),
                child: const Text('Pick'),
              ),
            ],
          ),
        ),
      ),
      width: width,
    );
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('phone width shows a full-screen page with a back button',
      (tester) async {
    viewport(tester, const Size(360, 800));
    final result = await open(tester);
    expect(tester.getSize(find.byKey(bodyKey)).width, 360);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.byTooltip('Close'), findsNothing);
    expect(find.byTooltip('Search'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byKey(bodyKey), findsNothing);
    expect(await result, isNull);
  });

  testWidgets('wide width shows a right-side panel with a close button',
      (tester) async {
    viewport(tester, const Size(1280, 800));
    final result = await open(tester, width: 400);
    final body = find.byKey(bodyKey);
    expect(tester.getSize(body).width, 400);
    expect(tester.getTopRight(body).dx, 1280);
    expect(find.byTooltip('Close'), findsOneWidget);
    expect(find.byTooltip('Back'), findsNothing);
    expect(tester.takeException(), isNull);

    // Popping from the page closes the panel with the result.
    await tester.tap(find.text('Pick'));
    await tester.pumpAndSettle();
    expect(body, findsNothing);
    expect(await result, 'picked');
  });

  testWidgets('wide width closes when the barrier is tapped', (tester) async {
    viewport(tester, const Size(1280, 800));
    await open(tester);
    await tester.tapAt(const Offset(100, 400));
    await tester.pumpAndSettle();
    expect(find.byKey(bodyKey), findsNothing);
  });

  testWidgets('side panel header holds actions beside the close button',
      (tester) async {
    viewport(tester, const Size(1280, 800));
    late BuildContext home;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        home = context;
        return const Scaffold(body: SizedBox.expand());
      }),
    ));
    showSidePanel<void>(
      home,
      title: 'Sort',
      showCloseButton: true,
      actions: [
        IconButton(
          tooltip: 'Help',
          onPressed: () {},
          icon: const Icon(Icons.help_outline),
        ),
      ],
      builder: (context) => const SizedBox.expand(),
    );
    await tester.pumpAndSettle();
    final help = tester.getCenter(find.byTooltip('Help'));
    final close = tester.getCenter(find.byTooltip('Close'));
    expect(help.dy, close.dy);
    expect(help.dx, lessThan(close.dx));
  });
}
