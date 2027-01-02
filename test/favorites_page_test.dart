import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/pages/favorites/favorites_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('venera-favorites-');
    App.dataPath = dir.path;
    App.cachePath = dir.path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path,
        );
    await appdata.init();
    await appdata.pendingImplicitWrites;
    appdata.settings['language'] = 'zh-CN';
    await AppTranslation.init();
    await LocalFavoritesManager().init();
    addTearDown(() {
      LocalFavoritesManager().close();
      dir.deleteSync(recursive: true);
    });
  });

  testWidgets('phone favorites keeps the toolbar without a saved folder', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    appdata.implicitData.remove('favoriteFolder');
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: const Scaffold(body: FavoritesPage()),
      ),
    );
    await tester.pumpAndSettle();
    final menu = find.byIcon(PhosphorIconsRegular.list).hitTestable();
    expect(menu, findsOneWidget);
    expect(find.text('收藏').hitTestable(), findsOneWidget);
    expect(find.text('未选择'), findsOneWidget);
    final filter = find.widgetWithIcon(
      IconButton,
      PhosphorIconsRegular.sortAscending,
    );
    final search = find.widgetWithIcon(
      IconButton,
      PhosphorIconsRegular.magnifyingGlass,
    );
    expect(filter, findsNothing);
    expect(search, findsNothing);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.text('全部').hitTestable(), findsOneWidget);
    expect(appdata.implicitData.containsKey('favoriteFolder'), isFalse);
    await tester.runAsync(() async {
      await tester.tap(find.text('全部').hitTestable());
      await appdata.pendingImplicitWrites;
    });
    await tester.pumpAndSettle();
    expect(find.text('未选择'), findsNothing);
    expect(menu, findsOneWidget);
    expect(tester.widget<IconButton>(filter).onPressed, isNotNull);
    await tester.tap(search);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
  });
}
