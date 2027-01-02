import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/pages/local_import.dart';
import 'package:venera/utils/import_comic.dart';
import 'package:venera/utils/import_video.dart';
import 'package:venera/utils/translations.dart';

class _Importer extends Fake implements ImportComic, ImportVideo {
  final calls = <String>[];
  Future<bool> record(String name) async {
    calls.add(name);
    return false;
  }

  @override
  Future<bool> directory(bool single) => record(single ? 'single' : 'multiple');
  @override
  Future<bool> cbz() => record('cbz');
  @override
  Future<bool> multipleCbz() => record('archives');
  @override
  Future<bool> ehViewer() => record('ehViewer');
  @override
  Future<bool> localDownloads() => record('restore');
  @override
  Future<bool> files() => record('files');
  @override
  Future<bool> folder() => record('folder');
}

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

  test('each method dispatches once with only its supported options', () async {
    final importer = _Importer();
    for (final method in LocalImportMethod.values) {
      final result = await method.run(
        selectedFolder: 'Favorites',
        copyToLocalFolder: false,
        comicImporter: ({selectedFolder, required copyToLocal}) {
          expect(selectedFolder, method.supportsFavorites ? 'Favorites' : null);
          expect(copyToLocal, !method.supportsCopy);
          return importer;
        },
        videoImporter: ({selectedFolder}) {
          expect(selectedFolder, 'Favorites');
          return importer;
        },
      );
      expect(result, isFalse);
    }
    expect(importer.calls, [
      'single',
      'multiple',
      'cbz',
      'archives',
      'files',
      'folder',
      'ehViewer',
      'restore',
    ]);
  });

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
      await tester.tap(find.byIcon(PhosphorIconsRegular.x));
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
