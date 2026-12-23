import 'dart:async';
import 'package:flutter/material.dart';
import 'package:venera/components/components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';

void main() {
  testWidgets('transient failures retry once without turning into zero', (
    tester,
  ) async {
    var calls = 0;
    final store = CardLikes((id) async {
      calls++;
      if (calls == 1) throw StateError('offline');
      return 0;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: ComicCardCount(
          comic: const Comic(
            'Title',
            '',
            'id',
            null,
            null,
            '',
            'fixture',
            null,
            null,
          ),
          store: store,
          builder: (text) => Text(text),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1300));
    expect(find.text('0 likes'), findsOneWidget);
    expect(calls, 2);
  });

  testWidgets(
    'only visible idle cards request counts, and details refresh them',
    (tester) async {
      final requests = <String>[];
      final store = CardLikes((id) async {
        requests.add(id);
        return 42;
      });
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                height: 100,
                child: ListView.builder(
                  controller: controller,
                  itemExtent: 100,
                  itemCount: 20,
                  itemBuilder: (_, index) => ComicCardCount(
                    comic: Comic(
                      'Title',
                      '',
                      index.toString(),
                      null,
                      null,
                      '',
                      'fixture',
                      null,
                      null,
                    ),
                    store: store,
                    builder: (text) => Text(text),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));
      expect(requests, ['0']);
      expect(find.text('42 likes'), findsOneWidget);
      store.publish('0', 43);
      await tester.pump();
      expect(find.text('43 likes'), findsOneWidget);
      unawaited(
        controller.animateTo(
          400,
          duration: const Duration(milliseconds: 600),
          curve: Curves.linear,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 200));
      expect(requests, ['0']);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 150));
      expect(requests, ['0', '4']);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'coalesces requests, drops offscreen work and keeps newer details',
    () async {
      final loads = <String, Completer<int?>>{};
      final store = CardLikes((id) => (loads[id] = Completer<int?>()).future);
      var visible = true;
      for (final id in ['a', 'a', 'b', 'c', 'd']) {
        store.request(id, () => id != 'c' || visible);
      }
      expect(loads.keys, ['a', 'b']);
      visible = false;
      store.publish('a', 21);
      loads['a']!.complete(20);
      await Future<void>.delayed(Duration.zero);
      expect(store.read('a'), 21);
      expect(loads.keys, ['a', 'b', 'd']);
      loads['b']!.complete(0);
      loads['d']!.completeError(StateError('offline'));
      await Future<void>.delayed(Duration.zero);
      expect(store.read('b'), 0);
      expect(store.read('d'), isNull);
    },
  );

  test('like changes only notify listeners for that work', () {
    final store = CardLikes((_) async => null);
    var calls = 0;
    void changed() => calls++;
    store.listen('a', changed);
    store.publish('b', 10);
    store.publish('a', 0);
    store.remove('a', changed, () => false);
    store.publish('a', 1);
    expect(calls, 1);
    expect(store.read('a'), 1);
  });
}
