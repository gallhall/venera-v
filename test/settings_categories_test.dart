import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/pages/bilibili/bilibili_account_widgets.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  setUpAll(AppTranslation.init);

  testWidgets(
    'desktop settings switch the active section and open the Bilibili account',
    (tester) async {
      LocalManager().path = 'fixture';
      await tester.pumpWidget(
        const MaterialApp(home: SettingsPage(initialPage: 5)),
      );
      await tester.pumpAndSettle();
      Finder category(String title) => find.byKey(ValueKey(title));

      expect(find.byType(NetworkSettings), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Bilibili');
      await tester.pumpAndSettle();
      await tester.tap(category('Bilibili'));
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

      await tester.enterText(find.byType(TextField), 'Proxy');
      await tester.pumpAndSettle();
      await tester.tap(category('Network'));
      await tester.pumpAndSettle();
      expect(find.byType(NetworkSettings), findsOneWidget);
      expect(find.byType(AppSettings), findsNothing);
      final theme = Theme.of(tester.element(category('Network')));
      expect(
        tester.widget<Material>(category('Network')).color,
        theme.colorScheme.secondaryContainer,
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
    await tester.enterText(find.byType(TextField), 'DNS');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('Network')));
    await tester.pumpAndSettle();
    expect(find.byType(NetworkSettings), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(NetworkSettings), findsNothing);
    expect(find.byKey(const ValueKey('Network')), findsOneWidget);
  });

  testWidgets('search matches preferences and recovers from no results', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
    for (final entry in {
      'WebDAV': 'Sync and backup',
      'subtitles': 'Video playback',
      'ECH': 'Advanced network settings',
      'threads': 'Download settings',
    }.entries) {
      await tester.enterText(find.byType(TextField), entry.key);
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(entry.value)), findsOneWidget);
    }
    await tester.enterText(find.byType(TextField), 'unknownzz');
    await tester.pumpAndSettle();
    expect(find.text('No matching settings'.tl), findsOneWidget);
    await tester.tap(find.byTooltip('Clear'.tl));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('Appearance')), findsOneWidget);
  });

  testWidgets('Chinese subtitle search brings the BT setting into view', (
    tester,
  ) async {
    final language = appdata.settings['language'];
    addTearDown(() => appdata.settings['language'] = language);
    appdata.settings['language'] = 'zh-CN';
    tester.view.physicalSize = const Size(360, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(theme: ThemeData.dark(), home: const SettingsPage()),
    );
    await tester.enterText(find.byType(TextField), '字幕');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('Video playback')));
    await tester.pumpAndSettle();
    expect(find.text('BT 优先字幕').hitTestable(), findsOneWidget);
    expect(find.text('不限'), findsOneWidget);
    expect(find.text('Unlimited'), findsNothing);
  });
}
