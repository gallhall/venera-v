import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_caches.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/pages/settings/storage_cache_page.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  testWidgets('both cards accept GB and the BT limit is saved independently', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('venera-cache-settings-');
    addTearDown(() => root.delete(recursive: true));
    App.dataPath = App.cachePath = root.path;
    final previousSync = DataSync.instance;
    DataSync.instance = DataSync.forTest(
      upload: () async => throw StateError('Unexpected upload'),
      download: () async => throw StateError('Unexpected download'),
    );
    addTearDown(() => DataSync.instance = previousSync);

    final settings = appdata.settings;
    final language = settings['language'];
    final btLimit = settings['btMaxCacheGB'];
    final imageLimit = settings['cacheSize'];
    addTearDown(() {
      settings['language'] = language;
      settings['btMaxCacheGB'] = btLimit;
      settings['cacheSize'] = imageLimit;
    });
    settings['language'] = 'en-US';
    settings['btMaxCacheGB'] = '2';
    settings['cacheSize'] = 2048;

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final trims = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: StorageCachePage(
          caches: AppCaches(
            root: root.path,
            imageSize: () async => 128,
            trimTorrents: () async => trims.add(settings.btCacheLimitMb),
          ),
        ),
      ),
    );
    final btCard = find.ancestor(
      of: find.text('BT playback cache'),
      matching: find.byType(AppCard),
    );
    final imageCard = find.ancestor(
      of: find.text('Image cache'),
      matching: find.byType(AppCard),
    );
    Finder inCard(Finder card, String label) =>
        find.descendant(of: card, matching: find.text(label));

    expect(inCard(btCard, 'Clear'), findsOneWidget);
    final imageLimitButton = inCard(imageCard, 'Cache Limit · 2 GB');
    expect(imageLimitButton, findsOneWidget);
    await tester.tap(imageLimitButton);
    await tester.pumpAndSettle();
    expect(find.text('Set Cache Limit (GB)'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      '2',
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(inCard(btCard, 'Cache Limit · 2 GB'));
    expect(trims, isEmpty);
    await tester.pumpAndSettle();
    expect(find.text('Set Cache Limit (GB)'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      '2',
    );
    await tester.enterText(find.byType(TextField), '3,1');
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(settings['btMaxCacheGB'], '3.1');
    expect(settings.btCacheLimitMb, 3174);
    expect(trims, [3174]);
    expect(settings['cacheSize'], 2048);
    expect(inCard(btCard, 'Cache Limit · 3.1 GB'), findsOneWidget);

    final saved = File('${root.path}/appdata.json');
    // On Windows the replacement may be visible before its write handle
    // closes. Keep pumping only for missing files and sharing violations.
    String? content;
    for (var i = 0; i < 100; i++) {
      try {
        content = saved.readAsStringSync();
        break;
      } on FileSystemException catch (e) {
        if (e is! PathNotFoundException &&
            !(Platform.isWindows && e.osError?.errorCode == 32)) {
          rethrow;
        }
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    final savedSettings = jsonDecode(content ?? saved.readAsStringSync())['settings'];
    expect(savedSettings['btMaxCacheGB'], '3.1');
    expect(savedSettings['cacheSize'], 2048);
    expect(tester.takeException(), isNull);
  });
}
