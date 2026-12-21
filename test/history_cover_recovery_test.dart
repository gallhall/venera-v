import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/bangumi/bangumi.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/network/images.dart';
import 'package:venera/foundation/watch_later.dart';
import 'package:venera/pages/home_page.dart';
import 'package:venera/foundation/home_layout.dart';
import 'package:venera/utils/translations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/image_provider/history_image_provider.dart';
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/foundation/res.dart';

const oldUrl = 'https://example.test/old.gif';
const newUrl = 'https://example.test/new.gif';
final gif = base64Decode('R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw==');

class _Source implements ComicSource {
  @override
  String get key => 'cover-recovery';
  @override
  bool get isVideoSource => false;
  int requests = 0;
  String? replacement = newUrl;
  final started = Completer<void>();
  final resume = Completer<void>();

  @override
  LoadComicFunc get loadComicInfo => (id) async {
    requests++;
    if (!started.isCompleted) started.complete();
    await resume.future;
    if (replacement == null) return const Res.error('offline');
    return Res(
      ComicDetails.fromJson({
        'title': 'Changed title',
        'tags': {},
        'comicId': id,
        'sourceKey': key,
        'cover': replacement,
      }),
    );
  };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Cover extends HistoryImageProvider {
  _Cover(super.history);
  final requests = <String>[];
  int status = 410;
  Uint8List? replacementBytes = gif;

  @override
  Future<Uint8List> downloadCover(
    String url, [
    StreamController<ImageChunkEvent>? chunkEvents,
    void Function()? checkStop,
  ]) async {
    requests.add(url);
    if (url == newUrl && replacementBytes != null) return replacementBytes!;
    final options = RequestOptions(path: url);
    throw DioException.badResponse(
      statusCode: status,
      requestOptions: options,
      response: Response(requestOptions: options, statusCode: status),
    );
  }

  Future<void> render() {
    final result = Completer<void>();
    final stream = loadImage(
      this,
      PaintingBinding.instance.instantiateImageCodecWithSize,
    );
    final listener = ImageStreamListener((image, _) {
      image.dispose();
      result.complete();
    }, onError: (e, s) => result.completeError(e, s));
    stream.addListener(listener);
    return result.future.whenComplete(() => stream.removeListener(listener));
  }
}

class _Snapshot extends CachedImageProvider {
  _Snapshot(String source, {bool recover = true})
      : super(oldUrl, sourceKey: source, cid: '1', recoverCover: recover);

  @override
  Future<Uint8List> load(chunkEvents, checkStop) async {
    final request = RequestOptions(path: oldUrl);
    throw DioException.badResponse(
      statusCode: 410,
      requestOptions: request,
      response: Response(requestOptions: request, statusCode: 410),
    );
  }

  @override
  Future<Uint8List> loadReplacement(String replacement) async {
    expect(replacement, newUrl);
    return gif;
  }

  Future<Uint8List> resolveBytes({bool cache = false}) async {
    final events = StreamController<ImageChunkEvent>.broadcast();
    try {
      return await loadForDecode(events, () {}, (done) {
        if (cache) done();
      });
    } finally {
      await events.close();
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  try {
    sqlite3.version;
  } catch (_) {
    test('history cover recovery', () {}, skip: 'sqlite3 is not on PATH');
    return;
  }
  final manager = HistoryManager();
  late _Source source;
  late History history;
  late _Cover cover;
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('history_cover');
    App.dataPath = dir.path;
    App.cachePath = '${dir.path}/cache_root';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => dir.path,
        );
    await appdata.init();
    await AppTranslation.init();
    await manager.init();
  });
  tearDownAll(manager.close);
  setUp(() {
    source = _Source();
    ComicSourceManager().add(source);
    history = History.fromMap({
      'type': source.key.hashCode,
      'id': '1',
      'title': 'Original',
      'subtitle': 'Sub',
      'cover': oldUrl,
      'time': 123,
      'ep': 1,
      'page': 1,
    });
    manager.addHistory(history);
    cover = _Cover(history);
  });
  tearDown(() => ComicSourceManager().remove(source.key));

  test(
    'concurrent loads share one recovery and preserve newer progress',
    () async {
      final other = _Cover(manager.getAll().single);
      final renders = Future.wait([cover.render(), other.render()]);
      await source.started.future;
      final latest = manager.getAll().single
        ..page = 17
        ..ep = 3
        ..group = 5
        ..readEpisode.add('2')
        ..time = DateTime.fromMillisecondsSinceEpoch(999);
      manager.addHistory(latest);
      source.resume.complete();
      await renders;
      expect(source.requests, 1);
      expect([
        ...cover.requests,
        ...other.requests,
      ], unorderedEquals([oldUrl, oldUrl, newUrl]));
      final saved = manager.getAll().single;
      expect(saved.cover, newUrl);
      expect(manager.find('1', history.type)!.cover, newUrl);
      expect(saved.title, 'Original');
      expect(saved.time, latest.time);
      expect([saved.ep, saved.page, saved.group], [3, 17, 5]);
      expect(saved.readEpisode, contains('2'));
    },
  );

  test('saved covers and history share recovery without creating history', () async {
    final tile = _Snapshot(source.key);
    final bytes = tile.resolveBytes();
    await source.started.future;
    final render = cover.render();
    await Future<void>.delayed(Duration.zero);
    manager.remove('1', history.type);
    source.resume.complete();
    await render;
    expect(await bytes, gif);
    expect(manager.getAll(), isEmpty);
    expect(source.requests, 1);
  });

  test('a refreshed snapshot can load offline using its old cache key', () async {
    source.resume.complete();
    final tile = _Snapshot(source.key);
    expect(await tile.resolveBytes(cache: true), gif);
    final saved = CachedImageProvider(oldUrl, sourceKey: source.key, cid: '1', recoverCover: true);
    final events = StreamController<ImageChunkEvent>.broadcast();
    addTearDown(events.close);
    final key = ImageDownloader.thumbnailKey(oldUrl, source.key, '1');
    for (var i = 0; i < 100 && await CacheManager().findCache(key) == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(await CacheManager().findCache(key), isNotNull);
    expect(await saved.load(events, () {}), gif);
    expect(manager.getAll().single.cover, oldUrl);
    expect(source.requests, 1);
  });

  test('ordinary thumbnails do not refresh a work', () async {
    source.resume.complete();
    await expectLater(_Snapshot(source.key, recover: false).resolveBytes(),
        throwsA(isA<DioException>()));
    expect(source.requests, 0);
  });

  test('deletion during recovery is final', () async {
    final render = cover.render();
    await source.started.future;
    manager.remove('1', history.type);
    source.resume.complete();
    await render;
    expect(manager.getAll(), isEmpty);
  });

  test('a manual cover change wins over slow recovery', () async {
    final render = cover.render();
    await source.started.future;
    manager.addHistory(manager.getAll().single..cover = 'manual');
    source.resume.complete();
    await render;
    expect(manager.getAll().single.cover, 'manual');
  });

  for (final value in [oldUrl, '', null]) {
    test(
      'no second download for unchanged or missing replacement ($value)',
      () async {
        source.replacement = value;
        source.resume.complete();
        await expectLater(cover.render(), throwsA(isA<DioException>()));
        expect(source.requests, 1);
        expect(cover.requests, [oldUrl]);
        expect(manager.getAll().single.cover, oldUrl);
      },
    );
  }

  for (final bytes in [
    null,
    Uint8List(0),
    Uint8List.fromList([1, 2, 3]),
  ]) {
    test(
      'failed replacement (${bytes?.length}) cannot loop or overwrite history',
      () async {
        cover.replacementBytes = bytes;
        source.resume.complete();
        await expectLater(cover.render(), throwsA(anything));
        expect(source.requests, 1);
        expect(cover.requests, [oldUrl, newUrl]);
        expect(manager.getAll().single.cover, oldUrl);
      },
    );
  }

  testWidgets('a disposed tile does not decode or write the replacement', (
    tester,
  ) async {
    final stream = cover.loadImage(cover, (_, {getTargetSize}) {
      fail('Unexpected decode after cancellation');
    });
    final listener = ImageStreamListener((image, _) => image.dispose());
    stream.addListener(listener);
    await tester.pump();
    expect(source.started.isCompleted, isTrue);
    stream.removeListener(listener);
    source.resume.complete();
    await tester.pump();
    expect(manager.getAll().single.cover, oldUrl);
    expect(tester.takeException(), isNull);
  });

  testWidgets('403 leaves source metadata alone', (tester) async {
    cover.status = 403;
    source.resume.complete();
    final done = expectLater(cover.render(), throwsA(isA<DioException>()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 15));
    await done;
    expect(source.requests, 0);
  });

  History anime() => History.fromMap({
    'type': ComicType.bangumi.value, 'id': 'bangumi:42',
    'title': 'Old', 'subtitle': '', 'cover': oldUrl,
    'time': 100, 'ep': 2, 'page': 12, 'max_page': 300,
  });

  const subject = BangumiSubject(id: 42, type: BangumiSubjectType.anime,
      name: 'Original', nameCn: 'New', image: newUrl);

  test('cancelling bulk refresh ignores a pending response', () async {
    var cancelled = false;
    final done = manager.refreshAllHistoriesStream(cancelled: () => cancelled).toList();
    await source.started.future;
    cancelled = true;
    source.resume.complete();
    await done;
    expect(manager.find(history.id, history.type)!.title, 'Original');
    expect(source.requests, 1);
  });

  testWidgets('calendar alone without a video source leaves a layout shortcut', (tester) async {
    final snapshot = appdata.backupSettingsSnapshot();
    addTearDown(() => appdata.applyBackupSettings(snapshot));
    appdata.settings['language'] = 'en-US';
    HomeSection.apply(appdata.settings, ['calendar'], {'calendar'});
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: HomePage())));
    await tester.pump();
    expect(find.text('Home layout'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('home preview and count both omit blocked history', () async {
    final old = appdata.settings['blockedWords'];
    addTearDown(() => appdata.settings['blockedWords'] = old);
    final item = anime()..time = DateTime.now();
    manager.addHistory(item);
    addTearDown(() => manager.remove(item.id, item.type));
    appdata.settings['blockedWords'] = ['Old'];
    final visible = visibleHomeHistory(manager);
    expect(visible.count, 1);
    expect(visible.recent, [history]);
    appdata.settings['blockedWords'] = [];
    expect(visibleHomeHistory(manager).recent.first, item);
  });

  test('history, favorites and watch later use media-aware selection labels', () async {
    final old = appdata.settings['language'];
    addTearDown(() => appdata.settings['language'] = old);
    appdata.settings['language'] = 'zh-CN';
    final item = anime();
    expect(selectedWorksTitle([history]), '已选择 1 本漫画');
    expect(selectedWorksTitle([item]), '已选择 1 部番剧');
    expect(selectedWorksTitle([WatchLaterItem.fromComic(item)]), '已选择 1 部番剧');
    expect(selectedWorksTitle([bangumiSubjectFavorite(subject)]), '已选择 1 部番剧');
    expect(selectedWorksTitle([history,item]), '已选择 2 项');
  });

  test('Bangumi refresh keeps newer playback and cannot recreate a deleted row', () async {
    final item = anime();
    manager.addHistory(item);
    final pending = Completer<BangumiSubject>();
    final result = manager.refreshBangumiHistory(item, (id) {
      expect(id, 42);
      return pending.future;
    });
    manager.addHistory(anime()..ep = 4..page = 77..readEpisode.add('3'));
    pending.complete(subject);
    expect(await result, isTrue);
    final saved = manager.find(item.id, item.type)!;
    expect([saved.title,saved.cover,saved.ep,saved.page,saved.maxPage],['New',newUrl,4,77,300]);
    expect(saved.readEpisode, contains('3'));
    final lateResult = manager.refreshBangumiHistory(item, (_) async => subject);
    manager.remove(item.id,item.type);
    expect(await lateResult, isFalse);
    expect(manager.find(item.id,item.type), isNull);
  });

  testWidgets('Bangumi history offers block and places both deletes last', (tester) async {
    final item = anime();
    final later = WatchLaterItem.fromComic(item);
    WatchLater().add(later);
    addTearDown(() => WatchLater().remove(later.id,later.type));
    await tester.pumpWidget(MaterialApp(navigatorKey: App.rootNavigatorKey,
      home: Scaffold(body:Builder(builder: (context) => TextButton(
        onPressed: () => ComicTile(comic:item,menuOptions:[
          MenuEntry(text:'Refresh Info'.tl,onClick:(){}),
          MenuEntry.delete(context,onClick:(){}),
        ]).showMenu(const Offset(20,20),context),
        child: const Text('Open menu'),
      )))));
    await tester.tap(find.text('Open menu'));
    await tester.pumpAndSettle();
    final labels = ['Block','Refresh Info','Delete from Watch Later','Delete'];
    final positions = labels.map((label) => tester.getCenter(find.text(label.tl)).dy).toList();
    expect(positions,orderedEquals(positions.toList()..sort()));
  });
}
