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
    expect(LocalSelection([comic]).title, '已选择 1 本漫画');
    expect(LocalSelection([]).title, '已选择 0 项');
    manifest('b');
    expect(comic.isVideo, isTrue);
    expect(LocalSelection([comic]).title, '已选择 1 部番剧');
    final book = LocalComic(
      id: 'book', title: 'Book', subtitle: '', tags: const [],
      directory: root.path, chapters: null, cover: '', comicType: ComicType.local,
      downloadedChapters: const [], createdAt: DateTime.now(),
    );
    expect(LocalSelection([comic, book]).title, '已选择 2 项');
    expect(comic.videoEpisodes.single.number, 2);
    manifest(null);
    expect(comic.videoEpisodes.single.title, isNull);
  });

  testWidgets('delete picker distinguishes downloaded episodes and chapters', (tester) async {
    final root = Directory.systemTemp.createTempSync();
    addTearDown(() => root.deleteSync(recursive: true));
    final comic = LocalComic(
      id: 'test', title: 'Test', subtitle: '', tags: const [],
      directory: root.path, chapters: const ComicChapters({'1': 'Part 1'}),
      cover: '', comicType: ComicType.local, downloadedChapters: ['1'],
      createdAt: DateTime.now(),
    );
    await tester.pumpWidget(MaterialApp(
      navigatorKey: App.rootNavigatorKey,
      home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () => showDeleteChaptersPopWindow(context, comic),
        child: const Text('Open'),
      ))),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('删除章节'), findsOneWidget);
    App.rootNavigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    final dir = LocalManager.episodeDirectory(root.path, '1');
    File('$dir/episode.json').createSync(recursive: true);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('删除分集'), findsOneWidget);
    expect(find.text('删除章节'), findsNothing);
    expect(find.text('Part 1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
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
    final page = find.byType(DownloadingPage);
    Finder label(String text) => find.descendant(of: page, matching: find.text(text));
    expect(label('下载任务'), findsOneWidget);
    final empty = tester.getCenter(label('暂无下载任务'));
    final tabs = find.byType(SegmentedButton<bool>);
    final bounds = tester.getRect(tabs);
    await tester.tap(label('动漫'));
    await tester.pumpAndSettle();
    expect(label('下载任务'), findsOneWidget);
    expect(tester.getCenter(label('暂无下载任务')), empty);
    expect(tester.getRect(tabs), bounds);
    await tester.tap(label('漫画'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(label('暂无下载任务')), empty);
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
