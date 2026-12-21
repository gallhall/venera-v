import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';

import 'package:venera/utils/translations.dart';
import 'package:venera/foundation/appdata.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => AppTranslation.init());
  final gap = find.byKey(const ValueKey('reorder-gap'));
  late List<String> pulses;
  late List<int> order;
  setUp(() {
    pulses = [];
    order = [0, 1, 2, 3];
    final channel =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    channel.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        pulses.add(call.arguments as String);
      }
      return null;
    });
    addTearDown(
      () => channel.setMockMethodCallHandler(SystemChannels.platform, null),
    );
  });

  Widget list({bool reduced = false, bool handles = false}) => MaterialApp(
    home: Scaffold(
      body: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: AppReorderRegion(
          builder: (drag) => ReorderableListView.builder(
            buildDefaultDragHandles: false,
            proxyDecorator: drag.proxy,
            onReorderStart: drag.start,
            onReorderEnd: drag.end,
            onReorder: (a, b) =>
                order.insert(b > a ? b - 1 : b, order.removeAt(a)),
            itemCount: order.length,
            itemBuilder: (_, i) => drag.item(
              i,
              SizedBox(
                key: ValueKey(order[i]),
                height: 64.0 + 8 * i,
                child: Row(
                  children: [
                    Text('Item $i'),
                    if (handles) AppReorderHandle(index: i),
                  ],
                ),
              ),
              longPress: !handles,
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('press, lift, cross unequal rows and release', (tester) async {
    await tester.pumpWidget(list());
    final finger = await tester.startGesture(const Offset(50, 32));
    await tester.pump(const Duration(milliseconds: 150));
    expect(
      tester.widget<AnimatedScale>(find.byType(AnimatedScale).first).scale,
      .98,
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    expect(gap, findsOneWidget);
    expect(pulses, ['HapticFeedbackType.mediumImpact']);
    final other = await tester.startGesture(const Offset(45, 201));
    await other.up();
    await tester.pumpAndSettle();
    expect(gap, findsOneWidget);
    for (final y in [86.0, 158.0]) {
      await finger.moveTo(Offset(50, y));
      await tester.pumpAndSettle();
    }
    expect(tester.getTopLeft(gap).dy, closeTo(154, 1));
    expect(pulses.where((p) => p.endsWith('selectionClick')), hasLength(2));
    await finger.up();
    await tester.pumpAndSettle();
    expect(pulses.last, 'HapticFeedbackType.lightImpact');
    expect(order, [1, 2, 0, 3]);
    expect(gap, findsNothing);
  });

  testWidgets('cancel clears target, reduced motion skips press scaling', (
    tester,
  ) async {
    await tester.pumpWidget(list(reduced: true));
    final finger = await tester.startGesture(const Offset(50, 32));
    await tester.pump(const Duration(milliseconds: 150));
    expect(
      tester.widget<AnimatedScale>(find.byType(AnimatedScale).first).scale,
      1,
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    expect(gap, findsOneWidget);
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(gap, findsNothing);
    expect(order, [0, 1, 2, 3]);
  });

  testWidgets('mouse handle drag works without touch haptics', (tester) async {
    await tester.pumpWidget(list(handles: true));
    final start = tester.getCenter(find.byType(AppReorderHandle).first);
    final mouse = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(const Offset(0, 22));
    await tester.pumpAndSettle();
    expect(gap, findsOneWidget);
    await mouse.moveBy(const Offset(0, 32));
    await tester.pumpAndSettle();
    await mouse.up();
    await tester.pumpAndSettle();
    expect(order, [1, 0, 2, 3]);
    expect(pulses, isEmpty);
  });

  testWidgets('favorite grid highlights and commits the destination', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppReorderRegion(
            grid: true,
            builder: (drag) => AppReorderGrid(
              delegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
              ),
              feedback: drag,
              onMove: (from, to) => order.insert(to, order.removeAt(from)),
              children: [
                for (final i in order)
                  ColoredBox(
                    key: ValueKey(i.toString()),
                    color: Colors.red,
                    child: Text('Tile $i'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(const Offset(100, 100));
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    await finger.moveTo(const Offset(310, 100));
    await tester.pumpAndSettle();
    expect(pulses.where((p) => p.endsWith('selectionClick')), isNotEmpty);
    await finger.up();
    await tester.pumpAndSettle();
    expect(order, [1, 0, 2, 3]);
    expect(pulses.last, 'HapticFeedbackType.lightImpact');
    pulses.clear();
    final previous = appdata.settings['hapticFeedback'];
    addTearDown(() => appdata.settings['hapticFeedback'] = previous);
    appdata.settings['hapticFeedback'] = false;
    final quiet = await tester.startGesture(const Offset(100, 100));
    await tester.pump(const Duration(milliseconds: 650));
    await quiet.moveTo(const Offset(310, 100));
    await quiet.up();
    await tester.pumpAndSettle();
    expect(pulses, isEmpty);
    expect(order, [0, 1, 2, 3]);
  });

  Widget cards() => MaterialApp(
    home: Scaffold(
      body: AppReorderRegion(
        cards: true,
        builder: (drag) => SingleChildScrollView(
          child: AppReorderCards(
            feedback: drag,
            onReorder: (from, to) =>
                order.insert(to > from ? to - 1 : to, order.removeAt(from)),
            children: [
              for (final i in order)
                SizedBox(
                  key: ValueKey('card-$i'),
                  height: const [140.0, 60.0, 240.0, 64.0][i],
                  child: Text('Card $i'),
                ),
            ],
          ),
        ),
      ),
    ),
  );
  testWidgets('cards can be removed without starting a drag', (tester) async {
    await tester.pumpWidget(cards());
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('a second touch cannot cancel the moving card', (tester) async {
    await tester.pumpWidget(cards());
    final first = await tester.startGesture(const Offset(42, 225));
    await tester.pump(const Duration(milliseconds: 600));
    final second = await tester.startGesture(const Offset(42, 32));
    await second.cancel();
    await tester.pump();
    expect(gap, findsOneWidget);
    await first.moveTo(const Offset(42, 87));
    await first.up();
    await tester.pumpAndSettle();
    expect(order, [2, 0, 1, 3]);
  });
  for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
    testWidgets(
      'fast tall card crosses multiple slots and releases on same frame $kind',
      (tester) async {
        await tester.pumpWidget(cards());
        final finger = await tester.startGesture(
          const Offset(42, 225),
          kind: kind,
        );
        await tester.pump(const Duration(milliseconds: 600));
        await finger.moveTo(const Offset(42, 147));
        await tester.pump();
        expect(tester.getTopLeft(gap).dy, 146);
        await finger.moveTo(const Offset(42, 87));
        await finger.up();
        await tester.pumpAndSettle();
        expect(order, [2, 0, 1, 3]);
        expect(gap, findsNothing);
      },
    );
  }
  testWidgets('tall card over short neighbor keeps the gap until release', (
    tester,
  ) async {
    await tester.pumpWidget(cards());
    final finger = await tester.startGesture(const Offset(42, 225));
    await tester.pump(const Duration(milliseconds: 600));
    for (final y in [185.0, 168.0, 142.0, 109.0]) {
      await finger.moveTo(Offset(42, y));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.getTopLeft(gap).dy, 146);
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(order, [0, 2, 1, 3]);
  });
  testWidgets('reverse across short card and cancel do not commit', (
    tester,
  ) async {
    await tester.pumpWidget(cards());
    final finger = await tester.startGesture(const Offset(42, 225));
    await tester.pump(const Duration(milliseconds: 600));
    await finger.moveTo(const Offset(42, 275));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(gap).dy, 270);
    await finger.moveTo(const Offset(42, 214));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(gap).dy, 206);
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(order, [0, 1, 2, 3]);
    expect(gap, findsNothing);
  });

  testWidgets(
    'scrolling near the edge carries a short card past a taller one',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 320));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(cards());
      final finger = await tester.startGesture(const Offset(42, 160));
      await tester.pump(const Duration(milliseconds: 600));
      await finger.moveTo(const Offset(42, 314));
      for (var i = 0; i < 28; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('card-0'))).dy,
        lessThan(-100),
      );
      await finger.up();
      await tester.pumpAndSettle();
      expect(order, [0, 2, 3, 1]);
    },
  );
}
