import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rhttp/rhttp.dart' as rhttp;
import 'package:venera/foundation/bangumi/bangumi.dart';
import 'package:venera/foundation/bangumi/playback_context.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/network/bangumi_network.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final Future<ResponseBody> Function(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancelFuture,
  ) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options, requestStream, cancelFuture);

  @override
  void close({bool force = false}) {}
}

ResponseBody _okBody([String text = '{"data":[]}']) =>
    ResponseBody.fromString(text, 200);

DioException _receiveTimeout(RequestOptions options) =>
    DioException.receiveTimeout(
      timeout: const Duration(seconds: 12),
      requestOptions: options,
    );

DioException _connectionTimeout(RequestOptions options) =>
    DioException.connectionTimeout(
      timeout: const Duration(seconds: 8),
      requestOptions: options,
    );

DioException _handshakeFailure(RequestOptions options) => DioException(
  requestOptions: options,
  type: DioExceptionType.badCertificate,
  message: 'TLS handshake failed',
);

final _dummyEchConfig = Uint8List.fromList([0, 4, 0xfe, 0x0d, 0, 0]);

void main() {
  setUp(() {
    BangumiNetwork.backoff.clear();
  });

  test('classifyBangumiFailure separates handshake, connection, and timeout', () {
    final req = RequestOptions(path: 'https://api.bgm.tv/v0/episodes');
    expect(
      classifyBangumiFailure(_handshakeFailure(req)),
      BangumiFailureKind.echHandshake,
    );
    expect(
      classifyBangumiFailure(_connectionTimeout(req), beforeSend: true),
      BangumiFailureKind.connection,
    );
    expect(
      classifyBangumiFailure(_receiveTimeout(req)),
      BangumiFailureKind.receiveTimeout,
    );
    expect(
      classifyBangumiFailure(
        DioException(
          requestOptions: req,
          type: DioExceptionType.badResponse,
          response: Response(requestOptions: req, statusCode: 500),
        ),
      ),
      BangumiFailureKind.other,
    );
  });

  test('bangumiRetryDelay applies exponential backoff with bounded jitter', () {
    final minRng = Random(0);
    final d0 = bangumiRetryDelay(0, random: minRng);
    final d1 = bangumiRetryDelay(1, random: Random(0));
    final d2 = bangumiRetryDelay(2, random: Random(0));
    expect(d0.inMilliseconds, inInclusiveRange(187, 313));
    expect(d1.inMilliseconds, inInclusiveRange(375, 625));
    expect(d2.inMilliseconds, inInclusiveRange(750, 1250));

    final capped = bangumiRetryDelay(10, random: Random(0));
    expect(capped.inMilliseconds, inInclusiveRange(1500, 2500));
  });

  test('ECH + plain fallback shares a unified max budget of 3 attempts', () async {
    var echCalls = 0;
    var plainCalls = 0;
    final delays = <Duration>[];
    final limiter = EchHostLimiter();
    final backoff = EchBackoff();
    final adapter = BangumiAdapter(
      echMode: () => 'doh',
      echConfigLoader: (_) async => _dummyEchConfig,
      echAddressLoader: (_) async => ['104.26.8.23', '104.26.9.23'],
      limiter: limiter,
      backoff: backoff,
      retryDelay: (i) => Duration(milliseconds: 100 * (i + 1)),
      wait: (d, _) async {
        delays.add(d);
        return false;
      },
      echFetcher: (options, _, _, _) async {
        echCalls++;
        throw _receiveTimeout(options);
      },
      plainAdapter: _FakeAdapter((options, _, _) async {
        plainCalls++;
        throw _receiveTimeout(options);
      }),
    );

    final req = RequestOptions(
      path: 'https://api.bgm.tv/v0/episodes',
      method: 'GET',
    );
    await expectLater(
      adapter.fetch(req, null, null),
      throwsA(
        isA<DioException>().having(
          (e) => e.type,
          'type',
          DioExceptionType.receiveTimeout,
        ),
      ),
    );
    expect(echCalls, 2);
    expect(plainCalls, 1);
    expect(echCalls + plainCalls, 3);
    expect(delays, [
      const Duration(milliseconds: 100),
      const Duration(milliseconds: 200),
    ]);
    expect(req.extra['bangumiAttempts'], 3);
    expect(req.extra['bangumiErrorKind'], BangumiFailureKind.receiveTimeout.name);
    expect(limiter.activeCount('api.bgm.tv'), 0);
    expect(limiter.waiterCount('api.bgm.tv'), 0);
  });

  test('receiveTimeout fallback success does NOT trigger ECH backoff', () async {
    final backoff = EchBackoff();
    final limiter = EchHostLimiter();
    var echCalls = 0;
    var plainCalls = 0;
    final adapter = BangumiAdapter(
      echMode: () => 'doh',
      echConfigLoader: (_) async => _dummyEchConfig,
      echAddressLoader: (_) async => ['104.26.8.23', '104.26.9.23'],
      limiter: limiter,
      backoff: backoff,
      wait: (_, _) async => false,
      echFetcher: (options, _, _, _) async {
        echCalls++;
        throw _receiveTimeout(options);
      },
      plainAdapter: _FakeAdapter((_, _, _) async {
        plainCalls++;
        return _okBody();
      }),
    );

    final res = await adapter.fetch(
      RequestOptions(path: 'https://api.bgm.tv/v0/episodes', method: 'GET'),
      null,
      null,
    );
    expect(res.statusCode, 200);
    await res.stream.drain<void>();
    expect(echCalls, 2);
    expect(plainCalls, 1);
    expect(backoff.allows('api.bgm.tv'), isTrue);
    expect(limiter.activeCount('api.bgm.tv'), 0);
  });

  test('ECH handshake failure followed by plain success DOES trigger backoff', () async {
    final backoff = EchBackoff();
    final limiter = EchHostLimiter();
    final adapter = BangumiAdapter(
      echMode: () => 'doh',
      echConfigLoader: (_) async => _dummyEchConfig,
      echAddressLoader: (_) async => ['104.26.8.23', '104.26.9.23'],
      limiter: limiter,
      backoff: backoff,
      wait: (_, _) async => false,
      echFetcher: (options, _, _, _) async {
        throw _handshakeFailure(options);
      },
      plainAdapter: _FakeAdapter((_, _, _) async => _okBody()),
    );

    final res = await adapter.fetch(
      RequestOptions(path: 'https://api.bgm.tv/v0/episodes', method: 'GET'),
      null,
      null,
    );
    expect(res.statusCode, 200);
    await res.stream.drain<void>();
    expect(backoff.allows('api.bgm.tv'), isFalse);
    expect(limiter.activeCount('api.bgm.tv'), 0);
  });

  test('plain mode retries GET and HEAD up to 3 attempts on receiveTimeout', () async {
    for (final method in ['GET', 'HEAD']) {
      var calls = 0;
      final adapter = BangumiAdapter(
        echMode: () => 'off',
        wait: (_, _) async => false,
        plainAdapter: _FakeAdapter((options, _, _) async {
          calls++;
          if (calls < 3) throw _receiveTimeout(options);
          return _okBody();
        }),
      );
      final res = await adapter.fetch(
        RequestOptions(path: 'https://api.bgm.tv/v0/episodes', method: method),
        null,
        null,
      );
      expect(res.statusCode, 200, reason: method);
      expect(calls, 3, reason: method);
    }
  });

  test('non-idempotent requests never retry on receiveTimeout', () async {
    for (final method in ['POST', 'PATCH', 'PUT', 'DELETE']) {
      var calls = 0;
      final adapter = BangumiAdapter(
        echMode: () => 'doh',
        echConfigLoader: (_) async => _dummyEchConfig,
        echAddressLoader: (_) async => ['104.26.8.23'],
        wait: (_, _) async => false,
        echFetcher: (options, _, _, _) async {
          calls++;
          throw _receiveTimeout(options);
        },
        plainAdapter: _FakeAdapter((_, _, _) async {
          calls++;
          return _okBody();
        }),
      );
      await expectLater(
        adapter.fetch(
          RequestOptions(path: 'https://api.bgm.tv/v0/users/-/collections/1', method: method),
          null,
          null,
        ),
        throwsA(isA<DioException>()),
        reason: method,
      );
      expect(calls, 1, reason: '$method must not retry after receiveTimeout');
    }
  });

  test('non-idempotent request may retry explicit before-send failure within budget', () async {
    var echCalls = 0;
    var plainCalls = 0;
    final adapter = BangumiAdapter(
      echMode: () => 'doh',
      echConfigLoader: (_) async => _dummyEchConfig,
      echAddressLoader: (_) async => ['104.26.8.23', '104.26.9.23'],
      backoff: EchBackoff(),
      limiter: EchHostLimiter(),
      wait: (_, _) async => false,
      echFetcher: (options, _, _, _) async {
        echCalls++;
        throw _connectionTimeout(options);
      },
      plainAdapter: _FakeAdapter((_, _, _) async {
        plainCalls++;
        return _okBody();
      }),
    );

    final res = await adapter.fetch(
      RequestOptions(path: 'https://api.bgm.tv/v0/users/-/collections/1', method: 'POST'),
      null,
      null,
    );
    expect(res.statusCode, 200);
    expect(echCalls, 2);
    expect(plainCalls, 1);
  });

  test('total timeout budget caps per-attempt timeout and halts retries', () async {
    var clock = DateTime.utc(2026, 1, 1);
    final seenReceive = <Duration?>[];
    var calls = 0;
    final adapter = BangumiAdapter(
      echMode: () => 'off',
      now: () => clock,
      defaultTotalTimeoutOverride: const Duration(seconds: 8),
      retryDelay: (_) => const Duration(milliseconds: 500),
      wait: (d, _) async {
        clock = clock.add(d);
        return false;
      },
      plainAdapter: _FakeAdapter((options, _, _) async {
        calls++;
        seenReceive.add(options.receiveTimeout);
        clock = clock.add(const Duration(seconds: 5));
        throw _receiveTimeout(options);
      }),
    );

    await expectLater(
      adapter.fetch(
        RequestOptions(
          path: 'https://api.bgm.tv/v0/episodes',
          method: 'GET',
          receiveTimeout: const Duration(seconds: 12),
        ),
        null,
        null,
      ),
      throwsA(isA<DioException>()),
    );
    expect(calls, 2);
    expect(seenReceive[0], const Duration(seconds: 8));
    expect(seenReceive[1], const Duration(milliseconds: 2500));
  });

  test('discovery + ECH probe shares the unified 3-attempt budget', () async {
    var plainCalls = 0;
    var echCalls = 0;
    final hosts = EchHosts(read: () => null, write: (_) {});
    final adapter = BangumiAdapter(
      echMode: () => 'doh',
      hosts: hosts,
      echConfigLoader: (_) async => _dummyEchConfig,
      echAddressLoader: (_) async => ['104.26.8.23'],
      wait: (_, _) async => false,
      plainAdapter: _FakeAdapter((options, _, _) async {
        plainCalls++;
        throw _receiveTimeout(options);
      }),
      echFetcher: (options, _, _, _) async {
        echCalls++;
        throw _receiveTimeout(options);
      },
    );

    await expectLater(
      adapter.fetch(
        RequestOptions(path: 'https://unknown.example/api', method: 'GET'),
        null,
        null,
      ),
      throwsA(isA<DioException>()),
    );
    expect(plainCalls, 1);
    expect(echCalls, 1);
    expect(plainCalls + echCalls, lessThanOrEqualTo(3));
  });

  test('cancellation during retry backoff aborts immediately and releases permit', () async {
    final cancel = Completer<void>();
    final limiter = EchHostLimiter();
    var calls = 0;
    final adapter = BangumiAdapter(
      echMode: () => 'doh',
      echConfigLoader: (_) async => _dummyEchConfig,
      echAddressLoader: (_) async => ['104.26.8.23'],
      limiter: limiter,
      wait: (duration, cancelFuture) async {
        Future<void>.delayed(const Duration(milliseconds: 10), () {
          if (!cancel.isCompleted) cancel.complete();
        });
        return waitCancellable(const Duration(seconds: 10), cancelFuture);
      },
      echFetcher: (options, _, _, _) async {
        calls++;
        throw _receiveTimeout(options);
      },
    );

    final sw = Stopwatch()..start();
    await expectLater(
      adapter.fetch(
        RequestOptions(path: 'https://api.bgm.tv/v0/episodes', method: 'GET'),
        null,
        cancel.future,
      ),
      throwsA(
        isA<DioException>().having((e) => e.type, 'type', DioExceptionType.cancel),
      ),
    );
    sw.stop();
    expect(calls, 1);
    expect(sw.elapsedMilliseconds, lessThan(2000));
    expect(limiter.activeCount('api.bgm.tv'), 0);
    expect(limiter.waiterCount('api.bgm.tv'), 0);
  });

  test('cancellation while queued in EchHostLimiter unblocks and leaves no waiters', () async {
    final limiter = EchHostLimiter(limit: 1);
    final hold = await limiter.acquire('api.bgm.tv');
    final cancel = Completer<void>();
    final queued = limiter.acquire(
      'api.bgm.tv',
      cancelFuture: cancel.future,
      cancelError: () => StateError('cancelled'),
    );
    expect(limiter.waiterCount('api.bgm.tv'), 1);
    cancel.complete();
    await expectLater(queued, throwsA(isA<StateError>()));
    expect(limiter.waiterCount('api.bgm.tv'), 0);
    expect(limiter.activeCount('api.bgm.tv'), 1);
    hold.release();
    expect(limiter.activeCount('api.bgm.tv'), 0);
  });

  test('cancellation during DoH config wait returns cancel immediately', () async {
    final cancel = Completer<void>();
    final pendingDoh = Completer<Uint8List?>();
    final limiter = EchHostLimiter();
    final adapter = BangumiAdapter(
      echMode: () => 'doh',
      echConfigLoader: (_) => pendingDoh.future,
      limiter: limiter,
    );

    final future = adapter.fetch(
      RequestOptions(path: 'https://api.bgm.tv/v0/episodes', method: 'GET'),
      null,
      cancel.future,
    );
    cancel.complete();
    await expectLater(
      future,
      throwsA(
        isA<DioException>().having((e) => e.type, 'type', DioExceptionType.cancel),
      ),
    );
    expect(limiter.activeCount('api.bgm.tv'), 0);
  });

  test('BangumiNetwork.dio applies unified timeouts for ECH on and off', () async {
    for (final mode in ['doh', 'off']) {
      RequestOptions? captured;
      final dio = BangumiNetwork.dio();
      dio.httpClientAdapter = BangumiAdapter(
        echMode: () => mode,
        echConfigLoader: (_) async => _dummyEchConfig,
        echAddressLoader: (_) async => ['104.26.8.23'],
        echFetcher: (options, _, _, _) async {
          captured = options;
          return _okBody();
        },
        plainAdapter: _FakeAdapter((options, _, _) async {
          captured = options;
          return _okBody();
        }),
      );
      final res = await dio.get<String>('https://api.bgm.tv/v0/episodes');
      expect(res.statusCode, 200, reason: mode);
      expect(captured?.connectTimeout, BangumiNetwork.defaultConnectTimeout, reason: mode);
      expect(captured?.receiveTimeout, BangumiNetwork.defaultReceiveTimeout, reason: mode);
    }
  });

  test('BangumiApi preserves original DioException cause on receiveTimeout', () async {
    final dio = BangumiNetwork.dio(
      BaseOptions(baseUrl: 'https://api.bgm.tv'),
    );
    dio.httpClientAdapter = BangumiAdapter(
      echMode: () => 'off',
      wait: (_, _) async => false,
      plainAdapter: _FakeAdapter((options, _, _) async {
        throw _receiveTimeout(options);
      }),
    );
    final api = BangumiApi(dio: dio);
    BangumiException? caught;
    try {
      await api.episodes(42);
    } on BangumiException catch (e) {
      caught = e;
    }
    expect(caught, isNotNull);
    expect(caught!.cause, isA<DioException>());
    expect((caught.cause as DioException).type, DioExceptionType.receiveTimeout);
  });

  test('PlaybackContextLoader cancels CancelToken when total budget expires', () async {
    CancelToken? seenToken;
    var cancelled = false;
    final loader = PlaybackContextLoader(
      totalTimeout: const Duration(milliseconds: 80),
      subject: (_) => throw UnimplementedError(),
      episodes: (_) => throw UnimplementedError(),
      offlineEpisodes: (_) => const [BangumiEpisode(id: 99, ep: 1, sort: 1)],
      matches: (_, opened) => (candidates: [opened], matched: const <Comic>[]),
      loadOnline: (_, token, _) {
        seenToken = token;
        token.whenCancel.then((_) => cancelled = true);
        return Completer<({BangumiSubject subject, List<BangumiEpisode> episodes})>().future;
      },
    );

    final ctx = await loader.load(7, title: 'Offline fallback');
    expect(seenToken?.isCancelled, isTrue);
    expect(cancelled, isTrue);
    expect(ctx.subject.name, 'Offline fallback');
    expect(ctx.episodes.map((e) => e.id), [99]);
  });

  test('RhttpUnknownException classifies TLS vs connection vs timeout', () {
    final req = rhttp.HttpRequest(
      method: rhttp.HttpMethod.get,
      url: 'https://api.bgm.tv/v0/episodes',
      expectBody: rhttp.HttpExpectBody.text,
    );
    expect(
      classifyBangumiFailure(rhttp.RhttpUnknownException(req, 'TLS handshake alert')),
      BangumiFailureKind.echHandshake,
    );
    expect(
      classifyBangumiFailure(rhttp.RhttpUnknownException(req, 'connection reset by peer')),
      BangumiFailureKind.connection,
    );
    expect(
      classifyBangumiFailure(rhttp.RhttpUnknownException(req, 'operation timed out')),
      BangumiFailureKind.receiveTimeout,
    );
  });

  test('default 8s/26s budget fits ECH1, ECH2, and plain fallback under full timeouts', () async {
    var clock = DateTime.utc(2026, 1, 1);
    var echCalls = 0;
    var plainCalls = 0;
    final seenReceive = <Duration?>[];
    final adapter = BangumiAdapter(
      echMode: () => 'doh',
      now: () => clock,
      echConfigLoader: (_) async => _dummyEchConfig,
      echAddressLoader: (_) async => ['104.26.8.23', '104.26.9.23'],
      backoff: EchBackoff(),
      limiter: EchHostLimiter(),
      retryDelay: (i) => Duration(milliseconds: i == 0 ? 313 : 625),
      wait: (d, _) async {
        clock = clock.add(d);
        return false;
      },
      echFetcher: (options, _, _, _) async {
        echCalls++;
        seenReceive.add(options.receiveTimeout);
        clock = clock.add(options.receiveTimeout!);
        throw _receiveTimeout(options);
      },
      plainAdapter: _FakeAdapter((options, _, _) async {
        plainCalls++;
        seenReceive.add(options.receiveTimeout);
        return _okBody();
      }),
    );

    final res = await adapter.fetch(
      RequestOptions(path: 'https://api.bgm.tv/v0/episodes', method: 'GET'),
      null,
      null,
    );
    expect(res.statusCode, 200);
    await res.stream.drain<void>();
    expect(echCalls, 2);
    expect(plainCalls, 1);
    expect(seenReceive, [
      BangumiNetwork.defaultReceiveTimeout,
      BangumiNetwork.defaultReceiveTimeout,
      BangumiNetwork.defaultReceiveTimeout,
    ]);
  });

  test('queue wait in EchHostLimiter does not consume default request timeout budget', () async {
    var clock = DateTime.utc(2026, 1, 1);
    final limiter = EchHostLimiter(limit: 1);
    final hold = await limiter.acquire('api.bgm.tv');
    Duration? seenReceive;
    final adapter = BangumiAdapter(
      echMode: () => 'doh',
      now: () => clock,
      echConfigLoader: (_) async => _dummyEchConfig,
      echAddressLoader: (_) async => ['104.26.8.23'],
      backoff: EchBackoff(),
      limiter: limiter,
      echFetcher: (options, _, _, _) async {
        seenReceive = options.receiveTimeout;
        return _okBody();
      },
    );

    final future = adapter.fetch(
      RequestOptions(path: 'https://api.bgm.tv/v0/episodes', method: 'GET'),
      null,
      null,
    );
    await Future<void>.delayed(Duration.zero);
    // Simulate sitting in the limiter queue for 20s before getting a permit.
    clock = clock.add(const Duration(seconds: 20));
    hold.release();
    final res = await future;
    expect(res.statusCode, 200);
    await res.stream.drain<void>();
    expect(seenReceive, BangumiNetwork.defaultReceiveTimeout);
    expect(limiter.activeCount('api.bgm.tv'), 0);
  });
}
