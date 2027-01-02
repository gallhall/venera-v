import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:venera/components/components.dart';
import 'package:venera/pages/reader/reader.dart';

Widget _app(Widget child) => MaterialApp(
  scrollBehavior: const DesktopScrollBehavior(),
  builder: (_, navigator) => DesktopAutoScroll(child: navigator!),
  home: Scaffold(body: child),
);

Future<void> _wheel(WidgetTester tester, Offset delta, int ms) async {
  final pointer = TestPointer(42, PointerDeviceKind.mouse);
  final center = tester.getCenter(find.byType(Scaffold));
  await tester.sendEventToBinding(pointer.hover(center));
  await tester.sendEventToBinding(
    pointer.scroll(delta, timeStamp: Duration(milliseconds: ms)),
  );
  await tester.pumpAndSettle();
}

void main() {
  test(
    'vertical trackpad pans advance horizontal readers without double scrolling',
    () {
      const vertical = PointerPanZoomUpdateEvent(panDelta: Offset(2, -20));
      const horizontal = PointerPanZoomUpdateEvent(panDelta: Offset(20, -2));
      const pinch = PointerPanZoomUpdateEvent(
        panDelta: Offset(0, -20),
        scale: 1.2,
      );
      for (final mode in [
        ReaderMode.continuousLeftToRight,
        ReaderMode.continuousRightToLeft,
      ]) {
        expect(continuousTrackpadDelta(mode, vertical), 20);
        expect(continuousTrackpadDelta(mode, horizontal), 0);
        expect(continuousTrackpadDelta(mode, pinch), 0);
      }
      expect(
        continuousTrackpadDelta(ReaderMode.continuousTopToBottom, vertical),
        0,
      );
    },
  );

  testWidgets('limited continuous reader accepts mouse input in both margins', (
    tester,
  ) async {
    late ScrollController scroll;
    final column = GlobalKey();
    await tester.pumpWidget(
      _app(
        LayoutBuilder(
          builder: (context, constraints) {
            final layout = continuousReaderLayout(
              constraints.biggest,
              desktop: true,
              limitWidth: true,
              mode: ReaderMode.continuousTopToBottom,
            );
            return PhotoView.customChild(
              childSize: layout.viewport,
              minScale: 1.0,
              maxScale: 2.5,
              strictScale: true,
              child: SizedBox.fromSize(
                size: layout.viewport,
                child: DesktopWheelListener(
                  onSignal: (event) {
                    if (event is PointerScrollEvent) {
                      GestureBinding.instance.pointerSignalResolver.register(
                        event,
                        (_) {
                          scroll.jumpTo(scroll.offset + event.scrollDelta.dy);
                        },
                      );
                    }
                  },
                  child: ScrollablePositionedList.builder(
                    itemCount: 100,
                    padding: layout.padding,
                    scrollControllerCallback: (controller) =>
                        scroll = controller,
                    scrollBehavior: const DesktopScrollBehavior().copyWith(
                      scrollbars: false,
                    ),
                    itemBuilder: (_, index) => SizedBox(
                      key: index == 0 ? column : null,
                      height: 300,
                      child: const ColoredBox(color: Colors.blue),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final area = tester.getRect(find.byType(Scaffold));
    final image = tester.getRect(find.byKey(column));
    expect(image.width, closeTo(area.height * .7, .01));
    expect(image.center.dx, closeTo(area.center.dx, .01));
    for (final x in [area.left + 24, area.right - 24]) {
      final point = Offset(x, area.center.dy);
      expect(x < image.left || x > image.right, isTrue);
      final pointer = TestPointer(42, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(point));
      var start = scroll.offset;
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 90)));
      await tester.pumpAndSettle();
      expect(scroll.offset, closeTo(start + 90, 1));
      start = scroll.offset;
      await tester.dragFrom(
        point,
        const Offset(0, -150),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(start + 60));
      final middle = await tester.startGesture(
        point,
        kind: PointerDeviceKind.mouse,
        buttons: kMiddleMouseButton,
      );
      await tester.pump();
      expect(find.byIcon(PhosphorIconsRegular.caretUpDown), findsOneWidget);
      start = scroll.offset;
      await middle.moveBy(const Offset(0, 90));
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pump(const Duration(milliseconds: 40));
      expect(scroll.offset, greaterThan(start));
      await middle.up();
      await tester.pumpAndSettle();
      expect(find.byIcon(PhosphorIconsRegular.caretUpDown), findsNothing);
    }
  });

  test('mobile and horizontal continuous reader keep their viewport', () {
    const size = Size(1200, 800);
    final mobile = continuousReaderLayout(
      size,
      desktop: false,
      limitWidth: true,
      mode: ReaderMode.continuousTopToBottom,
    );
    expect(mobile.viewport, const Size(560, 800));
    expect(mobile.padding, isNull);
    for (final mode in [
      ReaderMode.continuousLeftToRight,
      ReaderMode.continuousRightToLeft,
    ]) {
      expect(
        continuousReaderLayout(
          size,
          desktop: true,
          limitWidth: true,
          mode: mode,
        ),
        (viewport: size, padding: null),
      );
    }
  });

  testWidgets('wheel then first mouse drag, touch and middle auto-scroll', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        SmoothCustomScrollView(
          controller: controller,
          slivers: const [SliverToBoxAdapter(child: SizedBox(height: 10000))],
        ),
      ),
    );
    await _wheel(tester, const Offset(0, 120), 10);
    expect(controller.offset, closeTo(120, 1));
    final center = tester.getCenter(find.byType(Scaffold));
    for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
      final before = controller.offset;
      await tester.dragFrom(center, const Offset(0, -165), kind: kind);
      await tester.pumpAndSettle();
      expect(controller.offset, greaterThan(before + 80));
    }
    final mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kMiddleMouseButton,
    );

    await mouse.down(center);
    await tester.pump();
    expect(find.byIcon(PhosphorIconsRegular.caretUpDown), findsOneWidget);
    final start = controller.offset;
    await mouse.moveBy(const Offset(0, 95));
    await tester.pump(const Duration(milliseconds: 45));
    await tester.pump(const Duration(milliseconds: 45));
    expect(controller.offset, greaterThan(start));
    await mouse.up();
    await tester.pump();
    expect(find.byIcon(PhosphorIconsRegular.caretUpDown), findsNothing);
    await mouse.down(center);
    await mouse.up();
    await tester.pump();
    final before = controller.offset;
    await mouse.moveTo(center - const Offset(0, 90));
    await tester.pump(const Duration(milliseconds: 45));
    await tester.pump(const Duration(milliseconds: 45));
    expect(controller.offset, lessThan(before));
    await mouse.down(center);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(find.byIcon(PhosphorIconsRegular.caretUpDown), findsNothing);
    await mouse.removePointer();
  });

  testWidgets('middle scrolling sleeps at rest and resumes after reversing', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        SingleChildScrollView(
          controller: controller,
          child: const SizedBox(height: 720, width: 800),
        ),
      ),
    );
    final center = tester.getCenter(find.byType(Scaffold));
    final mouse = await tester.startGesture(
      center,
      kind: PointerDeviceKind.mouse,
      buttons: kMiddleMouseButton,
    );
    await tester.pumpAndSettle(
      const Duration(milliseconds: 50),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 2),
    );
    await mouse.moveBy(const Offset(0, 150));
    await tester.pumpAndSettle(
      const Duration(milliseconds: 50),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 2),
    );
    expect(controller.offset, controller.position.maxScrollExtent);
    await mouse.moveBy(const Offset(0, -300));
    await tester.pumpAndSettle(
      const Duration(milliseconds: 50),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 2),
    );
    expect(controller.offset, 0);
    await mouse.up();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'sibling scroll metrics changes do not wake resting middle scroll',
    (tester) async {
      final target = ScrollController();
      final sibling = ScrollController();
      final targetHeight = ValueNotifier<double>(1000);
      final siblingHeight = ValueNotifier<double>(800);
      addTearDown(target.dispose);
      addTearDown(sibling.dispose);
      addTearDown(targetHeight.dispose);
      addTearDown(siblingHeight.dispose);
      await tester.pumpWidget(
        _app(
          Row(
            children: [
              Expanded(
                child: ValueListenableBuilder<double>(
                  valueListenable: targetHeight,
                  builder: (_, h, _) => SingleChildScrollView(
                    controller: target,
                    child: SizedBox(height: h, width: 400),
                  ),
                ),
              ),
              Expanded(
                child: ValueListenableBuilder<double>(
                  valueListenable: siblingHeight,
                  builder: (_, h, _) => SingleChildScrollView(
                    controller: sibling,
                    child: SizedBox(height: h, width: 400),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      final targetCenter = tester.getCenter(
        find.byWidgetPredicate(
          (w) => w is SingleChildScrollView && w.controller == target,
        ),
      );
      final mouse = await tester.startGesture(
        targetCenter,
        kind: PointerDeviceKind.mouse,
        buttons: kMiddleMouseButton,
      );
      await tester.pumpAndSettle();
      await mouse.moveBy(const Offset(0, 150));
      await tester.pumpAndSettle(
        const Duration(milliseconds: 50),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 2),
      );
      expect(target.offset, target.position.maxScrollExtent);
      expect(tester.binding.transientCallbackCount, 0);

      siblingHeight.value = 1200;
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);

      // Growing the active target itself still wakes middle scroll.
      targetHeight.value = 1500;
      await tester.pump();
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      await tester.pumpAndSettle(
        const Duration(milliseconds: 50),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 2),
      );
      expect(target.offset, target.position.maxScrollExtent);

      await mouse.up();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'idle middle scroll dismisses when route is pushed',
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navKey,
          scrollBehavior: const DesktopScrollBehavior(),
          builder: (_, child) => DesktopAutoScroll(child: child!),
          home: Scaffold(
            body: SingleChildScrollView(
              controller: controller,
              child: const SizedBox(height: 1000, width: 800),
            ),
          ),
        ),
      );
      final center = tester.getCenter(find.byType(Scaffold));
      final mouse = await tester.startGesture(
        center,
        kind: PointerDeviceKind.mouse,
        buttons: kMiddleMouseButton,
      );
      await tester.pumpAndSettle();
      await mouse.up();
      await tester.pumpAndSettle();
      expect(find.byIcon(PhosphorIconsRegular.caretUpDown), findsOneWidget);

      navKey.currentState!.push(
        MaterialPageRoute(builder: (_) => const Scaffold(body: Text('page 2'))),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(PhosphorIconsRegular.caretUpDown), findsNothing);
      await mouse.removePointer();
    },
  );

  testWidgets('mouse text selection and long press reorder keep priority', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    TextSelection? selection;
    int? moved;
    await tester.pumpWidget(
      _app(
        AppReorderRegion(
          cards: true,
          builder: (feedback) => SingleChildScrollView(
            controller: scroll,
            child: Column(
              children: [
                SelectableText(
                  'Selectable line one and two\nAnother selectable line',
                  onSelectionChanged: (value, _) => selection = value,
                ),
                AppReorderCards(
                  feedback: feedback,
                  onReorder: (from, to) => moved = from,
                  children: [
                    for (var i = 0; i < 20; i++)
                      SizedBox(
                        key: ValueKey(i),
                        height: 90,
                        child: Text('Card $i'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final start =
        tester.getTopLeft(find.byType(SelectableText)) + const Offset(6, 6);
    await tester.dragFrom(
      start,
      const Offset(100, 25),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(selection?.isCollapsed, isFalse);
    expect(scroll.offset, 0);
    final mouse = await tester.startGesture(
      tester.getCenter(find.text('Card 1')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 650));
    await mouse.moveTo(tester.getCenter(find.text('Card 3')));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(moved, 1);
    expect(scroll.offset, 0);
  });

  for (final mode in ['ltr', 'rtl', 'vertical']) {
    testWidgets('PhotoViewGallery $mode drag and wheel arbitration', (
      tester,
    ) async {
      final controller = PageController(initialPage: 2);
      addTearDown(controller.dispose);
      final reverse = mode == 'rtl';
      final vertical = mode == 'vertical';
      final turns = <bool>[];
      final photo = PhotoViewController();
      addTearDown(photo.dispose);
      await tester.pumpWidget(
        _app(
          DesktopGalleryInput(
            controller: controller,
            canDrag: () => (photo.scale ?? 1) <= 1,
            reverse: reverse,
            allowVerticalScroll: () => false,
            onTurn: (forward) {
              turns.add(forward);
              controller.jumpToPage(
                controller.page!.round() + (forward ? 1 : -1),
              );
            },
            child: PhotoViewGallery.builder(
              wantKeepAlive: true,
              pageController: controller,
              reverse: reverse,
              scrollDirection: vertical ? Axis.vertical : Axis.horizontal,
              itemCount: 7,
              builder: (_, i) => PhotoViewGalleryPageOptions.customChild(
                controller: i == 3 ? photo : null,
                initialScale: 1.0,
                minScale: 1.0,
                maxScale: 4.0,
                child: ColoredBox(
                  color: Colors.blue,
                  child: Center(child: Text('page $i')),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final size = tester.getSize(find.byType(Scaffold));
      final offset = vertical
          ? Offset(0, -size.height * .72)
          : Offset(size.width * (reverse ? .72 : -.72), 0);
      final drag = await tester.startGesture(
        tester.getCenter(find.byType(Scaffold)),
        kind: PointerDeviceKind.mouse,
      );
      for (var i = 0; i < 25; i++) {
        await drag.moveBy(offset / 25);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(controller.page, closeTo(3, .01));
      final touch = await tester.startGesture(
        tester.getCenter(find.byType(Scaffold)),
      );
      // Keep touch samples below the scale gesture threshold on large windows.
      final samples = (offset.distance / 12).ceil();
      for (var i = 0; i < samples; i++) {
        await touch.moveBy(-offset / samples.toDouble());
        await tester.pump(const Duration(milliseconds: 8));
      }
      await touch.up();
      await tester.pumpAndSettle();
      expect(controller.page, closeTo(2, .01));
      final trackpad = await tester.createGesture(
        kind: PointerDeviceKind.trackpad,
      );
      final center = tester.getCenter(find.byType(Scaffold));
      await trackpad.panZoomStart(center);
      for (var i = 1; i <= samples; i++) {
        await trackpad.panZoomUpdate(center, pan: offset * (i / samples));
        await tester.pump(const Duration(milliseconds: 10));
      }
      await trackpad.panZoomEnd();
      await tester.pumpAndSettle();
      expect(controller.page, closeTo(3, .01));
      controller.jumpToPage(2);
      await tester.pumpAndSettle();
      await _wheel(tester, Offset(reverse ? -120 : 120, 0), 100);
      await _wheel(tester, Offset(reverse ? -35 : 35, 0), 150);
      expect(controller.page, closeTo(3, .01));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await _wheel(tester, Offset(0, reverse ? 120 : -120), 700);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(controller.page, closeTo(2, .01));
      await _wheel(tester, const Offset(0, 120), 1150);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await _wheel(tester, const Offset(0, -120), 1700);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(controller.page, closeTo(3, .01));
      expect(turns, [true, false, true]);
      expect(photo.scale, greaterThan(1));
      await tester.dragFrom(center, offset, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(controller.page, closeTo(3, .01));
      expect(photo.position.distance, greaterThan(0));
    });
  }
}
