import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';

void main() {
  testWidgets('selecting a long tab far right scrolls it into view', (
    tester,
  ) async {
    var controller = TabController(length: 20, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              child: AppTabBar(
                controller: controller,
                tabs: [
                  for (var i = 0; i < 20; i++)
                    Tab(text: '[Group $i] Long title'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    controller.index = 14;
    await tester.pumpAndSettle();
    var tab = tester.getRect(find.text('[Group 14] Long title'));
    expect(tab.left, greaterThanOrEqualTo(0));
    expect(tab.right, lessThanOrEqualTo(400));
  });

  testWidgets(
    'mouse wheel horizontal scroll smoothly moves tab bar without switching tabs',
    (tester) async {
      final controller = TabController(length: 12, vsync: const TestVSync());
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 320,
                child: AppTabBar(
                  controller: controller,
                  tabs: [for (var i = 0; i < 12; i++) Tab(text: 'Category $i')],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scrollable = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(AppTabBar),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(scrollable.position.pixels, 0);

      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      final center = tester.getCenter(find.byType(AppTabBar));
      await tester.sendEventToBinding(pointer.hover(center));
      await tester.sendEventToBinding(pointer.scroll(const Offset(120, 0)));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));

      final mid = scrollable.position.pixels;
      expect(mid, greaterThan(0));
      expect(mid, lessThan(120));
      expect(controller.index, 0);

      // A second wheel tick in the same direction accumulates smoothly.
      await tester.sendEventToBinding(pointer.scroll(const Offset(120, 0)));
      await tester.pumpAndSettle();
      expect(scrollable.position.pixels, closeTo(240, 1.0));
      expect(controller.index, 0);

      // A drag takes over immediately, even with wheel movement pending.
      await tester.sendEventToBinding(pointer.scroll(const Offset(120, 0)));
      await tester.dragFrom(
        center,
        const Offset(120, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(scrollable.position.pixels, lessThan(240));
      expect(controller.index, 0);
    },
  );

  testWidgets('trackpad scroll updates tab bar immediately without lag', (
    tester,
  ) async {
    final controller = TabController(length: 12, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 320,
              child: AppTabBar(
                controller: controller,
                tabs: [for (var i = 0; i < 12; i++) Tab(text: 'Category $i')],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final scrollable = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(AppTabBar),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    final pointer = TestPointer(2, PointerDeviceKind.trackpad);
    final center = tester.getCenter(find.byType(AppTabBar));
    await tester.sendEventToBinding(pointer.hover(center));
    await tester.sendEventToBinding(pointer.scroll(const Offset(45, 0)));
    await tester.pump();
    expect(scrollable.position.pixels, closeTo(45, 0.01));
    expect(controller.index, 0);
  });

  testWidgets('vertical wheel still scrolls overflowing tab bar horizontally', (
    tester,
  ) async {
    final controller = TabController(length: 12, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 320,
              child: AppTabBar(
                controller: controller,
                tabs: [for (var i = 0; i < 12; i++) Tab(text: 'Category $i')],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final scrollable = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(AppTabBar),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    final pointer = TestPointer(3, PointerDeviceKind.mouse);
    final center = tester.getCenter(find.byType(AppTabBar));
    await tester.sendEventToBinding(pointer.hover(center));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
    await tester.pumpAndSettle();
    expect(scrollable.position.pixels, closeTo(100, 1.0));
    expect(controller.index, 0);
  });

  testWidgets(
    'non-overflowing tab bar empty space consumes dx and passes dy through',
    (tester) async {
      final controller = TabController(length: 2, vsync: const TestVSync());
      addTearDown(controller.dispose);
      final verticalController = ScrollController();
      addTearDown(verticalController.dispose);
      var horizontalLeaked = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 480,
              height: 300,
              child: Listener(
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent &&
                      event.scrollDelta.dx != 0) {
                    GestureBinding.instance.pointerSignalResolver.register(
                      event,
                      (_) => horizontalLeaked = true,
                    );
                  }
                },
                child: SingleChildScrollView(
                  controller: verticalController,
                  child: Column(
                    children: [
                      AppTabBar(
                        controller: controller,
                        tabs: const [
                          Tab(text: 'A'),
                          Tab(text: 'B'),
                        ],
                      ),
                      const SizedBox(height: 800),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final tabBarRect = tester.getRect(find.byType(AppTabBar));
      // Hover over the empty space on the right side of the strip.
      final emptyPoint = Offset(tabBarRect.right - 20, tabBarRect.center.dy);
      final pointer = TestPointer(4, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(emptyPoint));

      await tester.sendEventToBinding(pointer.scroll(const Offset(100, 0)));
      await tester.pump();
      expect(horizontalLeaked, isFalse);
      expect(controller.index, 0);

      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
      await tester.pumpAndSettle();
      expect(verticalController.offset, greaterThan(0));
      expect(controller.index, 0);
    },
  );

  testWidgets('reduced motion jumps wheel scroll immediately', (tester) async {
    final controller = TabController(length: 12, vsync: const TestVSync());
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 320,
                child: AppTabBar(
                  controller: controller,
                  tabs: [for (var i = 0; i < 12; i++) Tab(text: 'Category $i')],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final scrollable = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(AppTabBar),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    final pointer = TestPointer(5, PointerDeviceKind.mouse);
    final center = tester.getCenter(find.byType(AppTabBar));
    await tester.sendEventToBinding(pointer.hover(center));
    await tester.sendEventToBinding(pointer.scroll(const Offset(120, 0)));
    await tester.pump();
    expect(scrollable.position.pixels, closeTo(120, 0.01));
    expect(controller.index, 0);
  });

  testWidgets(
    'overflowing tab bar keeps SmoothScrollProvider from scrolling vertically',
    (tester) async {
      final controller = TabController(length: 12, vsync: const TestVSync());
      addTearDown(controller.dispose);
      final outerController = ScrollController();
      addTearDown(outerController.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              height: 300,
              child: SmoothCustomScrollView(
                controller: outerController,
                slivers: [
                  SliverToBoxAdapter(
                    child: AppTabBar(
                      controller: controller,
                      tabs: [
                        for (var i = 0; i < 12; i++) Tab(text: 'Category $i'),
                      ],
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 800)),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final tabScrollable = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(AppTabBar),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      final pointer = TestPointer(6, PointerDeviceKind.mouse);
      final center = tester.getCenter(find.byType(AppTabBar));
      await tester.sendEventToBinding(pointer.hover(center));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 100)));
      await tester.pumpAndSettle();

      expect(tabScrollable.position.pixels, closeTo(100, 1.0));
      expect(outerController.offset, 0);
    },
  );
}
