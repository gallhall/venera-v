import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/utils/translations.dart';
import 'package:venera/utils/search_suggestions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);
  setUp(() {
    final original = appdata.backupSettingsSnapshot();
    addTearDown(() => appdata.applyBackupSettings(original));
  });
  test('motion modes and speed respect system defaults', () {
    expect(AppMotion.reduce(true), true);
    appdata.settings['motionMode'] = 'full';
    expect(AppMotion.reduce(true), false);
    appdata.settings['motionMode'] = 'reduced';
    expect(AppMotion.reduce(false), true);
    appdata.settings['motionSpeed'] = 'fast';
    expect(
      AppDuration.scaled(AppDuration.standard),
      const Duration(milliseconds: 150),
    );
    appdata.settings['hapticFeedback'] = false;
    expect(AppHaptics.enabled, false);
  });
  test('search suggestions preserve earlier tags', () {
    expect(matchesSuggestion('girl', 'blue girl', ''), true);
    expect(matchesSuggestion(' ', 'blue girl', ''), false);
    expect(
      applySuggestion('tag blue gi', 'blue girl', null, null),
      "tag 'blue girl' ",
    );
  });
  testWidgets(
    'disabled scrolling jumps, detaching during a wheel animation is safe',
    (tester) async {
      final scroll = ScrollController();
      final wheel = AppScrollMotion();
      await tester.pumpWidget(
        MaterialApp(
          home: ListView(
            controller: scroll,
            children: const [SizedBox(height: 2000)],
          ),
        ),
      );
      final context = tester.element(find.byType(ListView));
      appdata.settings['smoothScrolling'] = false;
      wheel.wheel(context, scroll, 77);
      expect(scroll.offset, 77);
      appdata.settings['smoothScrolling'] = true;
      wheel.wheel(context, scroll, 50);
      await tester.pumpWidget(const SizedBox());
      scroll.dispose();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('late speed results cannot overwrite manual ordering', (
    tester,
  ) async {
    final result = Completer<List<String>>();
    var order = ['a', 'b', 'c'];
    await tester.pumpWidget(
      MaterialApp(
        home: AppLayoutEditor(
          title: 'Test',
          order: order,
          visible: order.toSet(),
          rows: {
            for (final id in order)
              id: (title: id, subtitle: null, icon: Icons.book),
          },
          sort: (_, _, _) => result.future,
          apply: (next, _) => order = List.of(next),
        ),
      ),
    );
    await tester.tap(find.byType(AppSpeedTestButton));
    await tester.pump();
    tester
        .widget<ReorderableListView>(find.byType(ReorderableListView))
        .onReorder(0, 3);
    result.complete(['c', 'b', 'a']);
    await tester.pumpAndSettle();
    expect(order, ['b', 'c', 'a']);
  });
}
