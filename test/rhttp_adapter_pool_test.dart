import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui' show AppLifecycleState;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rhttp/rhttp.dart' as rhttp;
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/foundation/image_provider/history_image_provider.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/network/images.dart';

class _BrokenFrameCodec extends Fake implements ui.Codec {
  bool disposed = false;

  @override
  Future<ui.FrameInfo> getNextFrame() async => throw const FormatException('bad frame');

  @override
  void dispose() => disposed = true;
}

class _ImageCache extends Fake implements CacheManager {
  _ImageCache(this.file);
  final File file;
  final writes = <List<int>>[];
  String? deletedKey;

  @override
  Future<File?> findCache(String key, {Duration retain = const Duration(days: 7)}) async =>
      file.existsSync() ? file : null;

  @override
  Future<void> replaceFile(File file, List<int> bytes) async {
    if (file.existsSync()) await file.writeAsBytes(bytes);
  }

  @override
  Future<void> delete(String key) async {
    deletedKey = key;
    await file.delete();
  }

  @override
  Future<void> writeCache(String key, List<int> data, [int duration = 0]) async {
    writes.add(data);
    await file.writeAsBytes(data);
  }
}

class _FakeRhttpClient extends Fake implements rhttp.RhttpClient {
  _FakeRhttpClient(this.settings, this.onRequest);

  @override
  final rhttp.ClientSettings settings;
  final Future<rhttp.HttpResponse> Function(String url) onRequest;
  bool disposed = false;
  bool finishUpload = false;

  @override
  void dispose({bool cancelRunningRequests = false}) {
    disposed = true;
  }

  @override
  Future<rhttp.HttpResponse> request({
    required rhttp.HttpMethod method,
    required String url,
    Map<String, String>? query,
    List<(String, String)>? queryRaw,
    rhttp.HttpHeaders? headers,
    rhttp.HttpBody? body,
    required rhttp.HttpExpectBody expectBody,
    rhttp.CancelToken? cancelToken,
    rhttp.ProgressCallback? onSendProgress,
    rhttp.ProgressCallback? onReceiveProgress,
  }) {
    if (finishUpload) onSendProgress?.call(1, 1);
    return onRequest(url);
  }
}

rhttp.HttpStreamResponse _okStream(
  rhttp.RhttpClient client,
  String url,
  Stream<Uint8List> body,
) {
  return rhttp.HttpStreamResponse(
    remoteIp: '1.2.3.4',
    request: rhttp.HttpRequest(
      client: client,
      settings: client.settings,
      interceptor: null,
      method: rhttp.HttpMethod.get,
      url: url,
      query: null,
      queryRaw: null,
      headers: null,
      body: null,
      expectBody: rhttp.HttpExpectBody.stream,
      cancelToken: null,
      onSendProgress: null,
      onReceiveProgress: null,
    ),
    version: rhttp.HttpVersion.http2,
    statusCode: 200,
    headers: const [],
    body: body,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    appdata.settings['proxy'] = 'direct';
    appdata.settings['ignoreBadCertificate'] = false;
    RHttpAdapter.disposePooledClients();
    RHttpAdapter.clientFactoryOverride = null;
  });

  tearDown(() {
    RHttpAdapter.disposePooledClients();
    RHttpAdapter.clientFactoryOverride = null;
  });

  group('history thumbnails', () {
    final spacer = base64Decode(
      'R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw==',
    );
    // Use an 8x8 GIF canvas for the cover and a 1x1 GIF for the spacer.
    final gif = Uint8List.fromList(spacer)..[6] = 8..[8] = 8;
    final invalid = utf8.encode('<html>not an image</html>');
    late _ImageCache cache;
    late Completer<Uint8List> response;
    late int requests;
    late bool offline;
    HistoryImageProvider historyProvider() => HistoryImageProvider(
      History.fromMap({
        'id': '1',
        'type': 0,
        'time': 0,
        'title': 'Fixture',
        'subtitle': '',
        'cover': 'https://example.com/history.gif',
        'ep': 1,
        'page': 1,
      }),
    );
    Future<Uint8List> load() async {
      final provider = historyProvider();
      final events = StreamController<ImageChunkEvent>();
      try {
        return await provider.load(events, () {});
      } finally {
        unawaited(events.close());
      }
    }

    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('history-image-');
      cache = _ImageCache(File('${dir.path}/image'));
      CacheManager.instance = cache;
      addTearDown(() async {
        CacheManager.instance = null;
        await dir.delete(recursive: true);
      });
      requests = 0;
      offline = false;
      response = Completer<Uint8List>();
      RHttpAdapter.clientFactoryOverride = (settings) async {
        late final _FakeRhttpClient fake;
        fake = _FakeRhttpClient(settings, (url) async {
          requests++;
          if (offline) {
            return _okStream(
              fake,
              url,
              Stream.error(const SocketException('offline')),
            );
          }
          return _okStream(fake, url, Stream.fromFuture(response.future));
        });
        return fake;
      };
    });

    test('a cached one-pixel spacer is replaced on cold load', () async {
      await cache.file.writeAsBytes(spacer);
      response.complete(gif);
      expect(await load(), gif);
      expect(await load(), gif);
      expect(requests, 1);
    });

    test('a fresh spacer cannot overwrite a good cover', () async {
      await cache.file.writeAsBytes(gif);
      await cache.file.setLastModified(DateTime.now().subtract(const Duration(days: 8)));
      response.complete(spacer);
      expect(await load(), gif);
      await HistoryImageProvider.waitForRefreshes();
      expect(requests, 1);
      expect(await cache.file.readAsBytes(), gif);
    });

    test('cold loads reuse the disk copy without another request', () async {
      response.complete(gif);
      expect(await load(), gif);
      expect(await load(), gif);
      expect(requests, 1);
    });

    Future<void> render(ImageStreamCompleter stream) {
      final done = Completer<void>();
      final listener = ImageStreamListener((image, _) {
        image.dispose();
        done.complete();
      }, onError: (error, stack) => done.completeError(error, stack));
      stream.addListener(listener);
      return done.future.whenComplete(() => stream.removeListener(listener));
    }

    test('a failed first frame triggers one repair and releases its codec', () async {
      await cache.file.writeAsBytes(gif);
      response.complete(gif);
      final broken = _BrokenFrameCodec();
      final provider = historyProvider();
      var attempts = 0;
      await render(provider.loadImage(provider, (buffer, {getTargetSize}) async {
        expect(getTargetSize!(3000, 4000).height, 1024);
        expect(getTargetSize(800, 600).width, 800);
        if (++attempts == 1) {
          buffer.dispose();
          return broken;
        }
        return PaintingBinding.instance.instantiateImageCodecWithSize(buffer);
      }));
      expect(broken.disposed, isTrue);
      expect(attempts, 2);
      expect(requests, 1);
      expect(await cache.file.readAsBytes(), gif);
    });

    test(
      'full decode failure after a valid preview repairs the history key',
      () async {
        await cache.file.writeAsBytes(gif);
        response.complete(gif);
        final provider = historyProvider();
        var attempts = 0;
        await render(
          provider.loadImage(provider, (buffer, {getTargetSize}) async {
            if (++attempts == 1) {
              buffer.dispose();
              throw const FormatException('full size decode failed');
            }
            return PaintingBinding.instance.instantiateImageCodecWithSize(
              buffer,
            );
          }),
        );
        expect(attempts, 2);
        expect(cache.deletedKey, 'https://example.com/history.gif@local@1');
        expect(requests, 1);
        offline = true;
        expect(await load(), gif);
        expect(requests, 1);
      },
    );

    for (final valid in [true, false]) {
      test(
        'bound cover repairs corrupt disk data once, valid=$valid',
        () async {
          await cache.file.writeAsBytes(invalid);
          response.complete(valid ? gif : invalid);
          const provider = CachedImageProvider('https://example.com/bound.gif');
          final result = render(
            provider.loadImage(
              provider,
              PaintingBinding.instance.instantiateImageCodecWithSize,
            ),
          );
          if (valid) {
            await result;
            expect(await cache.file.readAsBytes(), gif);
          } else {
            await expectLater(result, throwsA(anything));
            expect(cache.file.existsSync(), isFalse);
          }
          expect(cache.deletedKey, 'https://example.com/bound.gif@null');
          expect(requests, 1);
        },
      );
    }

    test('corrupt cached bytes are discarded and fetched again', () async {
      await cache.file.writeAsBytes(invalid);
      response.complete(gif);
      expect(await load(), gif);
      expect(cache.deletedKey, 'https://example.com/history.gif@local@1');
      expect(requests, 1);
      expect(await cache.file.readAsBytes(), gif);
    });

    test('an invalid response never enters the cache', () async {
      response.complete(invalid);
      await expectLater(load(), throwsFormatException);
      expect(cache.writes, isEmpty);
    });

    test('a failed network refresh preserves the last good image', () async {
      offline = true;
      await cache.file.writeAsBytes(gif);
      await cache.file.setLastModified(
        DateTime.now().subtract(const Duration(days: 8)),
      );
      expect(await load(), gif);
      await HistoryImageProvider.waitForRefreshes();
      expect(requests, 1);
      expect(await cache.file.readAsBytes(), gif);
      expect(cache.writes, isEmpty);
    });

    for (final valid in [true, false]) {
      test(
        'stale cover stays visible during shared refresh, valid=$valid',
        () async {
          await cache.file.writeAsBytes(gif);
          await cache.file.setLastModified(
            DateTime.now().subtract(const Duration(days: 8)),
          );
          expect(await load().timeout(const Duration(seconds: 2)), gif);
          expect(await load().timeout(const Duration(seconds: 2)), gif);
          final next = Uint8List.fromList(gif)..[13] = 99;
          response.complete(valid ? next : invalid);
          await HistoryImageProvider.waitForRefreshes();
          expect(requests, 1);
          expect(await cache.file.readAsBytes(), valid ? next : gif);
        },
      );
    }
  });
  for (final thumbnail in [false, true]) {
    test('empty cache and HTTP 200 body, thumbnail=$thumbnail', () async {
      final dir = await Directory.systemTemp.createTemp('empty-image-');
      final cache = _ImageCache(File('${dir.path}/image')..createSync());
      CacheManager.instance = cache;
      addTearDown(() async {
        CacheManager.instance = null;
        await dir.delete(recursive: true);
      });
      var requests = 0;
      RHttpAdapter.clientFactoryOverride = (settings) async {
        late final _FakeRhttpClient fake;
        fake = _FakeRhttpClient(settings, (url) async {
          expect(cache.file.existsSync(), isFalse);
          requests++;
          return _okStream(fake, url, Stream.value(Uint8List(requests - 1)));
        });
        return fake;
      };
      const url = 'https://example.com/image';
      Future<ImageDownloadProgress> load() => (thumbnail
          ? ImageDownloader.loadThumbnail(url, null)
          : ImageDownloader.loadComicImage(url, null, '1', '1')).last;
      await expectLater(
        load(),
        throwsA(isA<Exception>().having(
          (e) => e.toString(), 'message', contains('Empty image data'),
        )),
      );
      expect(cache.writes, isEmpty);
      expect((await load()).imageBytes, [0]);
      expect(requests, 2);
      expect(cache.writes.single, [0]);
    });
  }

  for (final phase in ['upload', 'headers', 'body']) {
    test('Dio timeout during $phase', () async {
      late final _FakeRhttpClient fake;
      fake = _FakeRhttpClient(const rhttp.ClientSettings(), (url) async {
        if (phase != 'body') return Completer<rhttp.HttpResponse>().future;
        return _okStream(fake, url, StreamController<Uint8List>().stream);
      })..finishUpload = phase == 'headers';
      const timeout = Duration(milliseconds: 20);
      final sending = phase == 'upload';
      final response = RHttpAdapter(client: fake).fetch(
        RequestOptions(
          path: 'https://example.com/file',
          sendTimeout: sending ? timeout : const Duration(seconds: 1),
          receiveTimeout: timeout,
        ),
        phase == 'body' ? null : Stream.value(Uint8List(1)),
        null,
      );
      await expectLater(
        response.then((r) => r.stream.drain<void>()),
        throwsA(isA<DioException>().having(
          (e) => e.type,
          'type',
          sending ? DioExceptionType.sendTimeout : DioExceptionType.receiveTimeout,
        )),
      );
    });
  }

  test('RHttpAdapter reuses pooled client across matching requests', () async {
    final created = <_FakeRhttpClient>[];
    RHttpAdapter.clientFactoryOverride = (settings) async {
      late final _FakeRhttpClient fake;
      fake = _FakeRhttpClient(
        settings,
        (url) async => _okStream(fake, url, Stream.value(Uint8List(0))),
      );
      created.add(fake);
      return fake;
    };

    final adapter = RHttpAdapter();
    final res1 = await adapter.fetch(
      RequestOptions(path: 'https://example.com/1'),
      null,
      null,
    );
    await res1.stream.drain<void>();

    final res2 = await RHttpAdapter().fetch(
      RequestOptions(path: 'https://example.com/2'),
      null,
      null,
    );
    await res2.stream.drain<void>();

    expect(created, hasLength(1));
    expect(RHttpAdapter.pooledClientCount, 1);
    expect(created.single.disposed, isFalse);

    appdata.settings['ignoreBadCertificate'] = true;
    final res3 = await RHttpAdapter().fetch(
      RequestOptions(path: 'https://example.com/3'),
      null,
      null,
    );
    await res3.stream.drain<void>();
    expect(created, hasLength(2));
    expect(RHttpAdapter.pooledClientCount, 2);

    // requireValidCertificate: true keeps verifyCertificates: true and reuses slot 1.
    final res4 = await RHttpAdapter(requireValidCertificate: true).fetch(
      RequestOptions(path: 'https://example.com/4'),
      null,
      null,
    );
    await res4.stream.drain<void>();
    expect(created, hasLength(2));
  });

  test('iOS paused/inactive disposes idle clients and waits for active streams', () async {
    final created = <_FakeRhttpClient>[];
    late StreamController<Uint8List> activeStream;
    RHttpAdapter.clientFactoryOverride = (settings) async {
      late final _FakeRhttpClient fake;
      fake = _FakeRhttpClient(settings, (url) async {
        activeStream = StreamController<Uint8List>();
        return _okStream(fake, url, activeStream.stream);
      });
      created.add(fake);
      return fake;
    };

    final adapter = RHttpAdapter();
    final response = await adapter.fetch(
      RequestOptions(path: 'https://example.com/stream'),
      null,
      null,
    );

    // Non-iOS ignores lifecycle transitions.
    RHttpAdapter.handleAppLifecycleState(AppLifecycleState.paused, isIOS: false);
    expect(created.single.disposed, isFalse);
    expect(RHttpAdapter.pooledClientCount, 1);

    // iOS background retires the pool entry, keeping the in-flight stream alive.
    RHttpAdapter.handleAppLifecycleState(AppLifecycleState.paused, isIOS: true);
    expect(RHttpAdapter.pooledClientCount, 0);
    expect(created.single.disposed, isFalse);

    // Once the response stream finishes, the retired client is disposed.
    final draining = response.stream.drain<void>();
    await activeStream.close();
    await draining;
    expect(created.single.disposed, isTrue);

    // Next request on foreground creates a fresh client lazily.
    final next = await adapter.fetch(
      RequestOptions(path: 'https://example.com/next'),
      null,
      null,
    );
    final nextDraining = next.stream.drain<void>();
    await activeStream.close();
    await nextDraining;
    expect(created, hasLength(2));
    expect(created.last.disposed, isFalse);

    // Idle client disposes immediately on inactive as well.
    RHttpAdapter.handleAppLifecycleState(AppLifecycleState.inactive, isIOS: true);
    await Future<void>.delayed(Duration.zero);
    expect(RHttpAdapter.pooledClientCount, 0);
    expect(created.last.disposed, isTrue);
  });
}
