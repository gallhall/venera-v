import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/pages/image_favorites_page/image_favorites_page.dart';
import 'package:venera/pages/reading_stats_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);
  setUp(() {
    final original = appdata.implicitData;
    appdata.implicitData = {};
    addTearDown(() => appdata.implicitData = original);
  });

  testWidgets('image selection keeps the page and preview gestures separate', (
    tester,
  ) async {
    var taps = 0;
    var previews = 0;
    for (final selected in <bool?>[null, false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: SizedBox(
                height: 172,
                child: FavoriteImageTile(
                  label: 'Title, page 42',
                  caption: '42',
                  selected: selected,
                  onTap: () => taps++,
                  onLongPress: () => previews++,
                  child: const ColoredBox(color: Colors.grey),
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        find.byIcon(PhosphorIconsRegular.check),
        selected == true ? findsOneWidget : findsNothing,
      );
      expect(find.text('42'), findsOneWidget);
      await tester.longPress(find.byType(FavoriteImageTile));
      await tester.tap(find.byType(FavoriteImageTile));
    }
    expect(taps, 3);
    expect(previews, 3);
  });

  testWidgets('statistics filters wrap and switch independently', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 320, child: ReadingStatsPage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final chips = find.byType(AppChoiceChip);
    expect(chips, findsNWidgets(8));
    await tester.tap(chips.at(1));
    await tester.pumpAndSettle();
    await tester.ensureVisible(chips.last);
    await tester.tap(chips.last);
    await tester.pumpAndSettle();
    expect(tester.widget<AppChoiceChip>(chips.at(1)).selected, isTrue);
    expect(tester.widget<AppChoiceChip>(chips.last).selected, isTrue);
    expect(tester.widget<AppChoiceChip>(chips.first).selected, isFalse);
  });

  testWidgets('statistics remember media and period but not a past date', (
    tester,
  ) async {
    Future<void> reopen() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(const MaterialApp(home: ReadingStatsPage()));
      await tester.pumpAndSettle();
    }

    final chips = find.byType(AppChoiceChip);
    bool selected(int index) =>
        tester.widget<AppChoiceChip>(chips.at(index)).selected;
    appdata.implicitData = {
      'readingStatsKind': 'unknown',
      'readingStatsRange': 99,
    };
    await reopen();
    expect(selected(0) && selected(5), isTrue);
    await tester.tap(chips.at(2));
    await tester.pumpAndSettle();
    await tester.tap(chips.at(4));
    await reopen();
    expect(selected(2) && selected(4), isTrue);
    await tester.tap(chips.first);
    await tester.pumpAndSettle();
    await tester.tap(chips.at(3));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Previous period'.tl));
    await tester.pumpAndSettle();
    expect(find.text('Today'.tl), findsOneWidget);
    await reopen();
    expect(selected(0) && selected(3), isTrue);
    expect(find.text('Today'.tl), findsNothing);
  });
}
