import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/pages/bilibili/bilibili_account_widgets.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  setUpAll(AppTranslation.init);

  testWidgets(
    'desktop settings switch the active section and show Bilibili in App',
    (tester) async {
      LocalManager().path = 'fixture';
      await tester.pumpWidget(
        const MaterialApp(home: SettingsPage(initialPage: 5)),
      );
      await tester.pumpAndSettle();
      Finder category(String title) => find.byKey(ValueKey(title));

      expect(find.byType(NetworkSettings), findsOneWidget);
      await tester.tap(category('APP'));
      await tester.pumpAndSettle();
      expect(find.byType(AppSettings), findsOneWidget);
      expect(find.byType(NetworkSettings), findsNothing);
      await tester.scrollUntilVisible(
        find.byType(BilibiliAccountButton),
        350,
        scrollable: find.byType(Scrollable).last,
      );
      final accountTile = find.descendant(
        of: find.byType(BilibiliAccountButton),
        matching: find.byType(AppAccountTile),
      );
      expect(accountTile, findsOneWidget);
      expect(
        tester.widget<AppAccountTile>(accountTile).title,
        'Bilibili Account'.tl,
      );
      expect(
        find.descendant(of: accountTile, matching: find.byType(FilledButton)),
        findsOneWidget,
      );

      await tester.tap(category('Network'));
      await tester.pumpAndSettle();
      expect(find.byType(NetworkSettings), findsOneWidget);
      expect(find.byType(AppSettings), findsNothing);
      final theme = Theme.of(tester.element(category('Network')));
      expect(
        tester.widget<Material>(category('Network')).color,
        theme.colorScheme.secondaryContainer,
      );
      expect(
        tester.widget<Material>(category('APP')).color,
        Colors.transparent,
      );
    },
  );

  testWidgets('compact settings opens the same Network destination', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(540, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('Network')));
    await tester.pumpAndSettle();
    expect(find.byType(NetworkSettings), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(NetworkSettings), findsNothing);
    expect(find.byKey(const ValueKey('Network')), findsOneWidget);
  });
}
