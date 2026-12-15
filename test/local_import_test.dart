import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/pages/local_import.dart';
import 'package:venera/utils/translations.dart';

class _Folders extends Fake implements LocalFavoritesManager {
  @override
  List<String> get folderNames => ['Favorites'];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  setUp(() {
    final language = appdata.settings['language'];
    final manager = LocalFavoritesManager.cache;
    LocalFavoritesManager.cache = _Folders();
    appdata.settings['language'] = 'en-US';
    addTearDown(() {
      LocalFavoritesManager.cache = manager;
      appdata.settings['language'] = language;
    });
  });

  const methods = [
    'Single Comic',
    'Multiple Comics',
    'An archive file',
    'Multiple archive files',
    'Video files',
    'Video folder',
    'EhViewer downloads',
    'Restore local downloads',
  ];

  void resize(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget frame(Widget button, {bool dark = false}) => MaterialApp(
    theme: dark ? ThemeData.dark() : ThemeData.light(),
    home: Scaffold(
      body: Align(alignment: Alignment.topRight, child: button),
    ),
  );

  testWidgets('toolbar groups eight methods and only opens relevant settings', (
    tester,
  ) async {
    await tester.pumpWidget(frame(const LocalImportButton.icon()));
    final menu = tester.widget<MenuButton>(find.byType(MenuButton));
    expect(menu.entries.map((entry) => entry.text), methods);
    expect(menu.entries.map((entry) => entry.section).whereType<String>(), [
      'Comics',
      'Video',
      'Other imports',
    ]);
    for (final method in methods) {
      await tester.tap(find.byTooltip('Import'));
      await tester.pumpAndSettle();
      for (final heading in ['Comics', 'Video', 'Other imports']) {
        expect(find.text(heading), findsOneWidget);
      }
      await tester.ensureVisible(find.text(method));
      await tester.tap(find.text(method));
      await tester.pumpAndSettle();
      expect(find.byType(ContentDialog), findsOneWidget);
      expect(find.text(method), findsOneWidget);
      expect(find.byType(RadioListTile<int>), findsNothing);
      final favorites =
          method != 'EhViewer downloads' && method != 'Restore local downloads';
      final copy =
          !App.isIOS &&
          !App.isMacOS &&
          [
            'Single Comic',
            'Multiple Comics',
            'EhViewer downloads',
          ].contains(method);
      expect(find.byType(Select), favorites ? findsOneWidget : findsNothing);
      expect(
        find.byType(CheckboxListTile),
        copy ? findsOneWidget : findsNothing,
      );
      expect(
        find.text(method == 'Restore local downloads' ? 'Start' : 'Select'),
        findsOneWidget,
      );
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
    }
  });

  for (final compact in [true, false]) {
    testWidgets(
      'text import button compact=$compact scrolls in a short window',
      (tester) async {
        resize(tester, const Size(320, 320));
        appdata.settings['language'] = compact ? 'zh-CN' : 'zh-TW';
        await tester.pumpWidget(
          frame(LocalImportButton(compact: compact), dark: compact),
        );
        await tester.tap(find.text('Import'.tl));
        await tester.pumpAndSettle();
        expect(find.text(compact ? '其他导入' : '其他匯入'), findsOneWidget);
        for (final method in methods) {
          expect(method.tl, isNot(method));
          expect(find.text(method.tl), findsOneWidget);
        }
        final restore = find.text('Restore local downloads'.tl);
        await tester.ensureVisible(restore);
        await tester.pumpAndSettle();
        await tester.tap(restore);
        await tester.pumpAndSettle();
        expect(find.text('Start'.tl), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'mobile action sheet scrolls to video and closes before the dialog',
    (tester) async {
      resize(tester, const Size(320, 568));
      await tester.pumpWidget(
        frame(const LocalImportButton.icon(), dark: true),
      );
      final button = find.byType(MenuButton);
      final entries = tester.widget<MenuButton>(button).entries;
      showActionSheet(tester.element(button), entries);
      await tester.pumpAndSettle();
      expect(find.text('Video'), findsOneWidget);
      final target = find.text('Video folder');
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(ContentDialog), findsOneWidget);
      expect(find.text('Video folder'), findsOneWidget);
      expect(find.byType(Select), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
