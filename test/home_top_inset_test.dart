import 'dart:ffi' show DynamicLibrary;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/home_layout.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/pages/home_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  testWidgets('home keeps desktop top safe area outside the scroll view', (
    tester,
  ) async {
    try {
      sqlite3.version;
      DynamicLibrary.open('flutter_qjs_plugin.dll');
    } catch (_) {
      return;
    }
    final dir = Directory.systemTemp.createTempSync('venera-home-inset-');
    App.dataPath = App.cachePath = dir.path;
    final history = HistoryManager();
    await tester.runAsync(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => dir.path,
          );
      await history.init();
      JsEngine.cacheJsInit(File('assets/init.js').readAsBytesSync());
      await JsEngine().init();
      await ComicSourceManager().init();
      await LocalManager().init();
    });
    addTearDown(() {
      LocalManager().dispose();
      JsEngine().dispose();
      history.close();
      if (dir.existsSync()) {
        try {
          dir.deleteSync(recursive: true);
        } on FileSystemException catch (_) {}
      }
    });
    final snapshot = appdata.backupSettingsSnapshot();
    addTearDown(() => appdata.applyBackupSettings(snapshot));
    appdata.settings['language'] = 'en-US';
    HomeSection.apply(
      appdata.settings,
      ['shortcuts', 'local', 'history', 'images'],
      {'shortcuts', 'local', 'history', 'images'},
    );

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    Future<void> pumpWithPadding(EdgeInsets padding) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                size: const Size(1280, 600),
                padding: padding,
              ),
              child: const HomePage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpWithPadding(const EdgeInsets.only(top: 36, bottom: 24));
    final scrollView = find.byType(CustomScrollView).first;
    final searchMaterial = find
        .descendant(
          of: find.byType(HomeSearchBar),
          matching: find.byType(Material),
        )
        .first;
    expect(tester.getTopLeft(scrollView).dy, 36);
    expect(tester.getTopLeft(searchMaterial).dy, 44);
    final trailingPadding =
        tester.widget<CustomScrollView>(scrollView).slivers.last
            as SliverPadding;
    expect(trailingPadding.padding, const EdgeInsets.only(bottom: 24));

    final scrollable = tester.state<ScrollableState>(
      find.descendant(of: scrollView, matching: find.byType(Scrollable)).first,
    );
    expect(scrollable.position.maxScrollExtent, greaterThan(0));
    final offset = scrollable.position.maxScrollExtent.clamp(0.0, 120.0);
    scrollable.position.jumpTo(offset);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(scrollView).dy, 36);
    expect(scrollable.position.pixels, offset);

    scrollable.position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(searchMaterial).dy, 44);

    // Fullscreen or mobile compact layout where top padding is already 0.
    await pumpWithPadding(EdgeInsets.zero);
    expect(tester.getTopLeft(scrollView).dy, 0);
    expect(tester.getTopLeft(searchMaterial).dy, 8);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  });
}
