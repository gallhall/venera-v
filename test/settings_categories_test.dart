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

  test('legacy startup checks migrate once and preserve later opt-outs', () {
    for (final previous in [null, false, true]) {
      final saved = <String, dynamic>{
        if (previous != null) 'checkUpdateOnStart': previous,
      };
      expect(migrateStartupUpdateCheck(saved), isTrue);
      expect(saved['checkUpdateOnStart'], isTrue);
      saved['checkUpdateOnStart'] = false;
      expect(migrateStartupUpdateCheck(saved), isFalse);
      expect(saved['checkUpdateOnStart'], isFalse);
    }
  });

  test('fresh installs and restored settings keep the local marker', () {
    final fresh = appdata.toJson()['settings'] as Map<String, dynamic>;
    final restored =
        appdata.prepareBackupSettings({
              'settings': {'startupUpdateCheckMigrated': false},
            })['settings']
            as Map<String, dynamic>;
    for (final settings in [fresh, restored]) {
      final saved = {...settings, 'checkUpdateOnStart': false};
      expect(migrateStartupUpdateCheck(saved), isFalse);
      expect(saved['checkUpdateOnStart'], isFalse);
    }
  });

  testWidgets('startup update checks default on and honor a saved opt-out', (
    tester,
  ) async {
    const key = 'checkUpdateOnStart';
    final original = appdata.backupSettingsSnapshot();
    addTearDown(() => appdata.applyBackupSettings(original));
    Future<bool> showSwitch() async {
      await tester.pumpWidget(
        MaterialApp(home: AboutSettings(key: UniqueKey())),
      );
      await tester.pumpAndSettle();
      final startup = find.widgetWithText(
        AppSwitchTile,
        'Check for updates on startup'.tl,
      );
      final restore = find.widgetWithText(
        AppSwitchTile,
        'Restore last page after update'.tl,
      );
      expect(tester.widget<AppSwitchTile>(restore).value, isTrue);
      return tester.widget<AppSwitchTile>(startup).value;
    }

    expect(await showSwitch(), isTrue);
    appdata.applyBackupSettings(
      appdata.prepareBackupSettings({
        'settings': {key: false},
      }),
    );
    expect(await showSwitch(), isFalse);
  });

  testWidgets('desktop settings use the active corners across the sidebar', (
    tester,
  ) async {
    final original = appdata.backupSettingsSnapshot();
    addTearDown(() => appdata.applyBackupSettings(original));
    LocalManager().path = 'fixture';
    for (final (mode, medium, large) in [
      ('sharp', 1.8, 2.4),
      ('standard', 12.0, 16.0),
      ('rounded', 21.0, 28.0),
    ]) {
      appdata.settings['uiCornerRadius'] = mode;
      await tester.pumpWidget(
        MaterialApp(home: SettingsPage(key: ValueKey(mode), initialPage: 2)),
      );
      await tester.pumpAndSettle();
      final search = tester
          .widgetList<TextField>(find.byType(TextField))
          .firstWhere(
            (field) => field.decoration?.hintText == 'Search settings'.tl,
          );
      final field = search.decoration!.border! as OutlineInputBorder;
      final row = find.byKey(const ValueKey('Appearance'));
      final group = tester.widget<Card>(
        find.ancestor(of: row, matching: find.byType(Card)).first,
      );
      final shape = group.shape! as RoundedRectangleBorder;
      final icon = tester
          .widgetList<Container>(
            find.descendant(of: row, matching: find.byType(Container)),
          )
          .firstWhere((widget) => widget.decoration is BoxDecoration);
      final ink = tester.widget<InkWell>(
        find.descendant(of: row, matching: find.byType(InkWell)).first,
      );
      for (final radius in [
        tester.widget<Material>(row).borderRadius,
        ink.borderRadius,
        (icon.decoration! as BoxDecoration).borderRadius,
      ]) {
        expect((radius as BorderRadius).topLeft.x, closeTo(medium, .001));
      }
      expect(field.borderRadius.topLeft.x, closeTo(large, .001));
      expect(
        (shape.borderRadius as BorderRadius).topLeft.x,
        closeTo(large, .001),
      );
      expect(tester.takeException(), isNull);
    }
  });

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
      'Size of comic tile': 'Explore and home',
      'Check for updates on startup': 'About',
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

  testWidgets('search follows gallery and continuous reader visibility', (
    tester,
  ) async {
    final original = appdata.settings['readerMode'];
    addTearDown(() => appdata.settings['readerMode'] = original);
    await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
    final reader = find.byKey(const ValueKey('Comic reader'));
    for (final gallery in [true, false]) {
      appdata.settings['readerMode'] = gallery
          ? 'galleryLeftToRight'
          : 'continuousTopToBottom';
      await tester.enterText(
        find.byType(TextField),
        'Seamless chapter transition',
      );
      await tester.pumpAndSettle();
      expect(reader, gallery ? findsNothing : findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Only Gallery Mode');
      await tester.pumpAndSettle();
      expect(reader, gallery ? findsOneWidget : findsNothing);
    }
  });

  for (final locale in ['zh-CN', 'zh-TW']) {
    testWidgets('$locale subtitle search brings the BT setting into view', (
      tester,
    ) async {
      final language = appdata.settings['language'];
      addTearDown(() => appdata.settings['language'] = language);
      appdata.settings['language'] = locale;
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
      expect(
        find.text(locale == 'zh-CN' ? 'BT 优先字幕' : 'BT 優先字幕').hitTestable(),
        findsOneWidget,
      );
      expect(find.text('不限'), findsOneWidget);
      expect(find.text('Unlimited'), findsNothing);
    });
  }
}
