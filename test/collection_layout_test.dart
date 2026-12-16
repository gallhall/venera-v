import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/pages/image_favorites_page/image_favorites_page.dart';
import 'package:venera/pages/reading_stats_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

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
    expect(chips, findsNWidgets(6));
    await tester.tap(chips.at(1));
    await tester.pumpAndSettle();
    await tester.ensureVisible(chips.last);
    await tester.tap(chips.last);
    await tester.pumpAndSettle();
    expect(tester.widget<AppChoiceChip>(chips.at(1)).selected, isTrue);
    expect(tester.widget<AppChoiceChip>(chips.last).selected, isTrue);
    expect(tester.widget<AppChoiceChip>(chips.first).selected, isFalse);
  });
}
