import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/image_provider/history_image_provider.dart';
import 'package:venera/foundation/res.dart';

const oldUrl = 'https://example.test/old.gif';
const newUrl = 'https://example.test/new.gif';
final gif = base64Decode('R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw==');

class _Source implements ComicSource {
  @override
  String get key => 'cover-recovery';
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
}
