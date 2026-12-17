import 'dart:ffi' show DynamicLibrary;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/pages/downloading_page.dart';
import 'package:venera/pages/local_comics_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // LocalManager waits for source initialization, even for an empty library.
  try {
    sqlite3.version;
    DynamicLibrary.open('flutter_qjs_plugin.dll');
  } catch (_) {
    test(
      'local library navigation',
      () {},
      skip: 'Requires Windows SQLite and QuickJS libraries',
    );
    return;
  }
  setUpAll(() async {
    final temp = Directory.systemTemp.createTempSync('venera-local-page-');
    App.dataPath = temp.path;
    App.cachePath = temp.path;
    appdata.settings['language'] = 'zh-CN';
    await AppTranslation.init();
    JsEngine.cacheJsInit(File('assets/init.js').readAsBytesSync());
    await JsEngine().init();
    await ComicSourceManager().init();
    await LocalManager().init();
    addTearDown(() {
      LocalManager().dispose();
      JsEngine().dispose();
      temp.deleteSync(recursive: true);
    });
  });

  test('offline episode discovery preserves numbering and ignores partial files', () {
    final root = Directory.systemTemp.createTempSync();
    addTearDown(() => root.deleteSync(recursive: true));
    final comic = LocalComic(
      id: 'offline', title: 'Offline', subtitle: '', tags: const [],
      directory: root.path, chapters: const ComicChapters({'a': 'A', 'b': 'B'}),
      cover: '', comicType: ComicType.local, downloadedChapters: ['b'],
      createdAt: DateTime.now(),
    );
    void manifest(String? id) {
      final dir = LocalManager.episodeDirectory(root.path, id);
      File('$dir/episode.json').createSync(recursive: true);
    }
    manifest('a');
    expect(comic.isVideo, isFalse);
    manifest('b');
    expect(comic.isVideo, isTrue);
    expect(comic.videoEpisodes.single.number, 2);
    manifest(null);
    expect(comic.videoEpisodes.single.title, isNull);
  });

  testWidgets('import stays before downloads when library changes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        home: const LocalComicsPage(),
      ),
    );
    await tester.pumpAndSettle();
    final upload = find.byTooltip('导入');
    final download = find.byTooltip('下载任务');
    expect(
      tester.getCenter(upload).dx,
      lessThan(tester.getCenter(download).dx),
    );
    expect(find.text('导入'), findsOneWidget);
    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();
    expect(find.text('视频文件'), findsOneWidget);
    App.rootNavigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    await tester.tap(download);
    await tester.pumpAndSettle();
    expect(find.byType(DownloadingPage), findsOneWidget);
    expect(find.text('视频文件'), findsNothing);
    App.rootNavigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    await LocalManager().add(
      LocalComic(
        id: '1',
        title: 'Fixture',
        subtitle: '',
        tags: const [],
        directory: Directory('assets').absolute.path,
        chapters: null,
        cover: 'app_icon.png',
        comicType: ComicType.local,
        downloadedChapters: const [],
        createdAt: DateTime.now(),
      ),
    );
    await tester.pump();
    expect(find.text('导入'), findsNothing);
    expect(
      tester.getCenter(upload).dx,
      lessThan(tester.getCenter(download).dx),
    );
    await tester.tap(upload);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('其他导入'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
