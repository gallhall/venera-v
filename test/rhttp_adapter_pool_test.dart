import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show AppLifecycleState;

import 'package:flutter_test/flutter_test.dart';
import 'package:rhttp/rhttp.dart' as rhttp;
import 'package:venera/foundation/appdata.dart';
import 'package:venera/network/app_dio.dart';

class _FakeRhttpClient extends Fake implements rhttp.RhttpClient {
  _FakeRhttpClient(this.settings, this.onRequest);

  @override
  final rhttp.ClientSettings settings;
  final Future<rhttp.HttpResponse> Function(String url) onRequest;
  bool disposed = false;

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
  }) => onRequest(url);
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
