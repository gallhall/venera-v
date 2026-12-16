import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app_page_route.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/pages/home_page.dart';
import 'package:venera/utils/translations.dart';

class _GestureRoute extends AppPageRoute<void> {
  _GestureRoute()
    : super(builder: (_) => const Scaffold(key: ValueKey('details')));

  IOSBackGestureController startGesture() =>
      IOSBackGestureController(controller!, navigator!);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);
  Widget app(Widget child, {required bool reduced}) => MaterialApp(
    builder: (context, content) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
      child: content!,
    ),
    home: Scaffold(body: child),
  );

  testWidgets(
    'interactive return follows the drag and can be cancelled',
    (tester) async {
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: key, home: const Scaffold()),
      );
      final route = _GestureRoute();
      key.currentState!.push(route);
      await tester.pumpAndSettle();
      final page = find.byKey(const ValueKey('details'));
      final width = tester.getSize(page).width;
      final gesture = route.startGesture();
      gesture.dragUpdate(0.35);
      await tester.pump();
      expect(tester.getTopLeft(page).dx, closeTo(width * 0.35, 0.01));
      gesture.dragEnd(0);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(page), Offset.zero);
      expect(key.currentState!.userGestureInProgress, isFalse);
    },
    skip: Platform.isAndroid,
  );

  testWidgets('reducing motion completes an interrupted collapse', (
    tester,
  ) async {
    Widget content(bool expanded) => CollapsibleBody(
      expanded: expanded,
      builder: (_) => const SizedBox(height: 100, key: ValueKey('body')),
    );
    await tester.pumpWidget(app(content(true), reduced: false));
    await tester.pumpWidget(app(content(false), reduced: false));
    await tester.pump(AppDuration.standard ~/ 2);
    expect(
      tester.getSize(find.byType(CollapsibleBody)).height,
      inExclusiveRange(0, 100),
    );
    await tester.pumpWidget(app(content(false), reduced: true));
    expect(find.byKey(const ValueKey('body')), findsNothing);
  });

  testWidgets('positioning respects motion changes and scroll bounds', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final list = SingleChildScrollView(
      controller: controller,
      child: const SizedBox(height: 2000),
    );
    await tester.pumpWidget(app(list, reduced: false));
    final context = tester.element(find.byWidget(list));
    final scroll = AppMotion.scrollTo(context, controller, 400);
    await tester.pump();
    await tester.pump(AppDuration.standard ~/ 2);
    expect(controller.offset, inExclusiveRange(0, 400));
    await tester.pumpAndSettle();
    await scroll;
    expect(controller.offset, 400);

    await tester.pumpWidget(app(list, reduced: true));
    await AppMotion.scrollTo(context, controller, -340);
    expect(controller.offset, 0);
    await AppMotion.scrollTo(context, controller, 5000);
    expect(controller.offset, controller.position.maxScrollExtent);
    expect(controller.position.isScrollingNotifier.value, isFalse);
  });

  testWidgets('reduced motion opens sheets and panels without sliding', (
    tester,
  ) async {
    const home = Text('home');
    await tester.pumpWidget(app(home, reduced: true));
    final context = tester.element(find.byWidget(home));
    expect(AppMotion.sheetStyle(context), AnimationStyle.noAnimation);
    expect(AppMotion.dialogStyle(context), AnimationStyle.noAnimation);
    for (final panel in ['subpage', 'side', 'sheet']) {
      const content = SizedBox(width: 250, height: 150);
      final result = switch (panel) {
        'subpage' => showSubPage<bool>(context, content),
        'side' => showSidePanel<bool>(context, title: 'Episodes', builder: (_) => content),
        _ => showFormSheet<bool>(context, builder: (_) => content),
      };
      await tester.pump();
      final route = ModalRoute.of(tester.element(find.byWidget(content)))!;
      expect(route.animation!.isCompleted, isTrue);
      Navigator.pop(context, true);
      await tester.pumpAndSettle();
      expect(await result, isTrue);
      expect(find.byWidget(content), findsNothing);
    }
  });

  testWidgets(
    'only asynchronous images fade and cache hits paint immediately',
    (tester) async {
      const provider = NetworkImage('https://example.invalid/motion-test');
      final frame = Completer<ImageInfo>();
      imageCache.putIfAbsent(
        provider,
        () => OneFrameImageStreamCompleter(frame.future),
      );
      addTearDown(() => imageCache.evict(provider));
      final image = AnimatedImage(image: provider);
      final fade = find.descendant(
        of: find.byWidget(image),
        matching: find.byType(Opacity),
      );
      await tester.pumpWidget(app(image, reduced: false));
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(Colors.blue, ui.BlendMode.src);
      final picture = recorder.endRecording();
      frame.complete(ImageInfo(image: picture.toImageSync(12, 12)));
      picture.dispose();
      await tester.pump();
      await tester.pump();
      await tester.pump(AppDuration.fast ~/ 2);
      expect(tester.widget<Opacity>(fade).opacity, inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      await tester.pumpWidget(app(const SizedBox(), reduced: false));
      await tester.pumpWidget(app(image, reduced: false));
      expect(find.byType(RawImage), findsOneWidget);
      expect(fade, findsNothing);
    },
  );

  testWidgets('switching a visible chart does not jump to the page bottom', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      app(
        CustomScrollView(
          controller: scroll,
          slivers: const [
            ImageFavorites(
              computed: ImageFavoritesComputed(
                [TextWithCount('tag', 3)],
                [TextWithCount('author', 2)],
                [],
                3,
              ),
            ),
            SliverToBoxAdapter(child: SizedBox(height: 1000)),
          ],
        ),
        reduced: false,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Authors'.tl));
    await tester.pumpAndSettle();
    expect(find.text('author'), findsOneWidget);
    expect(scroll.offset, 0);
  });

  testWidgets('favorite chart bars grow together and respect reduced motion', (
    tester,
  ) async {
    const chart = CustomScrollView(
      slivers: [
        ImageFavorites(
          computed: ImageFavoritesComputed(
            [TextWithCount('first', 4), TextWithCount('second', 2)],
            [],
            [],
            6,
          ),
        ),
      ],
    );
    await tester.pumpWidget(app(chart, reduced: false));
    await tester.pump(AppDuration.layout ~/ 2);
    final bars = find.descendant(
      of: find.byWidget(chart),
      matching: find.byWidgetPredicate(
        (w) =>
            w is Transform &&
            w.child is Container &&
            (w.child as Container).decoration is BoxDecoration &&
            ((w.child as Container).decoration as BoxDecoration).gradient !=
                null,
      ),
    );
    final scales = tester
        .widgetList<Transform>(bars)
        .map((w) => w.transform.entry(0, 0));
    expect(scales, hasLength(2));
    expect(scales.first, inExclusiveRange(0, 1));
    expect(scales.last, scales.first);
    await tester.pumpWidget(app(chart, reduced: true));
    expect(
      tester.widgetList<Transform>(bars).map((w) => w.transform.entry(0, 0)),
      [1, 1],
    );
  });
}
