import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  Widget example(int count, ValueChanged<int> change, {double scale = 1}) =>
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: Align(
                alignment: Alignment.topRight,
                child: SizedBox(
                  width: 340,
                  child: InlineSelectTile<int>(
                    title: const Text('Setting'),
                    adaptive: true,
                    options: {for (var i = 0; i < count; i++) i: 'Mode $i'},
                    selected: 0,
                    onChanged: change,
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  testWidgets('short choices segment and adapt to large text', (tester) async {
    int? selected;
    await tester.pumpWidget(example(2, (id) => selected = id));
    await tester.tap(find.text('Mode 1'));
    expect(selected, 1);
    await tester.pumpWidget(example(3, (id) => selected = id, scale: 2));
    await tester.tap(find.text('Setting'));
    await tester.pumpAndSettle();
    expect(find.byType(OptionRow), findsNWidgets(3));
    await tester.tap(find.text('Mode 2'));
    await tester.pumpAndSettle();
    expect(selected, 2);
    expect(find.byType(OptionRow), findsNothing);
  });

  for (final mobile in [true, false]) {
    testWidgets('long choices open and select on mobile=$mobile', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(mobile ? 360 : 1100, 700);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      int? selected;
      await tester.pumpWidget(example(14, (id) => selected = id));
      await tester.tap(find.text('Setting'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), mobile ? findsOneWidget : findsNothing);
      if (!mobile) {
        expect(tester.getTopLeft(find.byType(TextField)).dx, greaterThan(600));
      }
      await tester.enterText(find.byType(TextField), 'Mode 13');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OptionRow, 'Mode 13'));
      await tester.pumpAndSettle();
      expect(selected, 13);
    });
  }

  testWidgets('theme previews and color swatches select on a narrow phone', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('appearance-');
    App.dataPath = dir.path;
    final sync = DataSync.instance;
    DataSync.instance = DataSync.forTest(
      upload: () async => throw StateError('unexpected upload'),
      download: () async => throw StateError('unexpected download'),
    );
    addTearDown(() {
      DataSync.instance = sync;
      dir.deleteSync(recursive: true);
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AppearanceSettings())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'.tl));
    await tester.pumpAndSettle();
    expect(appdata.settings['theme_mode'], 'dark');
    await tester.tap(find.byTooltip('Purple'.tl));
    await tester.pumpAndSettle();
    expect(appdata.settings['color'], 'purple');
    expect(find.text('Purple'.tl), findsOneWidget);
    for (var i = 0; i < 100; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 25));
      final file = File('${dir.path}/appdata.json');
      try {
        if (file.existsSync() &&
            file.readAsStringSync().contains('"color":"purple"')) {
          return;
        }
      } on FileSystemException catch (error) {
        // Windows can briefly lock the destination during an atomic replace.
        if (!Platform.isWindows || error.osError?.errorCode != 32) rethrow;
      }
    }
    fail('missing saved color');
  });
}
