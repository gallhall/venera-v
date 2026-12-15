import 'dart:collection';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/pages/search_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);
  setUp(() {
    final oldLanguage = appdata.settings['language'];
    appdata.settings['language'] = 'en-US';
    addTearDown(() => appdata.settings['language'] = oldLanguage);
  });

  Widget frame(Widget body) => MaterialApp(
    home: Scaffold(
      body: MediaQuery(
        data: const MediaQueryData(
          textScaler: TextScaler.linear(1.5),
          disableAnimations: true,
        ),
        child: SizedBox(width: 320, child: body),
      ),
    ),
  );

  testWidgets('add stays visible when selecting a distant source', (
    tester,
  ) async {
    final controller = TabController(length: 14, vsync: const TestVSync());
    addTearDown(controller.dispose);
    var taps = 0;
    await tester.pumpWidget(
      frame(
        AppTabBar(
          controller: controller,
          tabs: List.generate(14, (i) => Tab(text: 'Source $i')),
          actionButton: TabActionButton(
            icon: const Icon(Icons.add),
            text: 'Add',
            onPressed: () => taps++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final button = find.byType(TabActionButton);
    final start = tester.getRect(button);
    controller.index = 13;
    await tester.pumpAndSettle();
    expect(tester.getRect(button), start);
    expect(tester.getRect(find.text('Source 13')).right, lessThan(start.left));
    await tester.tap(find.text('Add'));
    expect(taps, 1);
  });

  testWidgets(
    'detail actions retain long press and disable only loading play',
    (tester) async {
      var starts = 0;
      var saves = 0;
      var downloads = 0;
      Future<void> show(bool loading) => tester.pumpWidget(
        frame(
          DetailActions(
            actions: [
              ActionPill(
                text: 'A very long source label that needs wrapping',
                icon: const Icon(Icons.bookmark),
                onPressed: () {},
                onLongPressed: () => saves++,
              ),
            ],
            compact: true,
            loading: loading,
            onStart: () => starts++,
            onDownload: () => downloads++,
            startLabel: 'Continue · Episode 123',
          ),
        ),
      );
      await show(true);
      await tester.tap(find.byType(CircularProgressIndicator));
      await tester.tap(find.text('Download'));
      await tester.longPress(find.byIcon(Icons.bookmark));
      expect((starts, downloads, saves), (0, 1, 1));
      await show(false);
      await tester.tap(find.text('Continue · Episode 123'));
      expect(starts, 1);
    },
  );

  testWidgets('search filters keep source keys and multi-select JSON order', (
    tester,
  ) async {
    var value = '["b"]';
    final choices = LinkedHashMap<String, String>.of({
      'a': 'Alpha',
      'b': 'Beta',
    });
    await tester.pumpWidget(
      frame(
        StatefulBuilder(
          builder: (context, update) {
            return SearchOptionWidget(
              option: SearchOptions(choices, 'Genre', 'multi-select', '[]'),
              value: value,
              onChanged: (next) => update(() => value = next),
              sourceKey: 'demo',
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    expect(jsonDecode(value), ['b', 'a']);
    await tester.tap(find.text('Beta'));
    await tester.pumpAndSettle();
    expect(jsonDecode(value), ['a']);
    await tester.pumpWidget(
      frame(
        SearchOptionWidget(
          option: SearchOptions(choices, 'Status', 'select', 'a'),
          value: 'a',
          onChanged: (next) => value = next,
          sourceKey: 'demo',
        ),
      ),
    );
    await tester.tap(find.text('Beta'));
    expect(value, 'b');
  });

  testWidgets('plain metadata has no tap target and interactive tags wrap', (
    tester,
  ) async {
    var taps = 0;
    var copies = 0;
    await tester.pumpWidget(
      frame(
        Wrap(
          children: [
            const AppTag(label: '2026'),
            AppTag(
              label:
                  'An extra long category name that wraps across multiple lines',
              onTap: () => taps++,
              onLongPress: () => copies++,
            ),
          ],
        ),
      ),
    );
    expect(find.byType(InkWell), findsOneWidget);
    await tester.tap(find.byType(InkWell));
    await tester.longPress(find.byType(InkWell));
    expect((taps, copies), (1, 1));
  });
}
