import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/utils/update_download.dart';

void main() {
  const gh = UpdateSource.github;
  const ge = UpdateSource.gitee;
  const size = 300000;
  late Directory directory;
  late HttpServer server;
  late Dio client;
  late CancelToken cancel;
  late Map<UpdateSource, Uri> urls;
  late List<UpdateSource?> changes;
  late List<String> requests;
  late Future<void> Function(HttpRequest) handle;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('mirror-test');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    client = Dio();
    cancel = CancelToken();
    changes = [];
    requests = [];
    urls = {
      for (final source in UpdateSource.values)
        source: Uri.parse('http://127.0.0.1:${server.port}/${source.name}'),
    };
    server.listen((request) async {
      requests.add(request.uri.path);
      try {
        await handle(request);
        await request.response.close();
      } on IOException {
        // A losing connection can close while the server is still writing.
      }
    });
  });
  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
    await directory.delete(recursive: true);
  });

  Future<File> download({Duration probe = const Duration(seconds: 3)}) =>
      downloadInstaller(
        client: client,
        staging: directory,
        urls: urls,
        size: size,
        verify: (file) async => (await file.readAsBytes()).every((e) => e == 1),
        cancel: cancel,
        progress: (_, _) {},
        changed: changes.add,
        probe: probe,
      );

  test('only owner/repo accepted and build number preserved', () {
    expect(validMirror('demo/a-b'), isTrue);
    expect(validMirror('../a'), isFalse);
    expect(validMirror('https://gitee.com/x/y'), isFalse);
    expect(
      mirrorUrl('demo/a-b', '1.0.0', 'app+10.ipa').pathSegments.last,
      'app 10.ipa',
    );
  });
  test('Gitee uses a percent-encoded space for Apple build numbers', () {
    expect(
      mirrorUrl(
        'morning726/venera-v',
        '3.6.3',
        'venera-v-3.6.3+363.dmg',
      ).toString(),
      'https://gitee.com/morning726/venera-v/releases/download/v3.6.3/venera-v-3.6.3%20363.dmg',
    );
  });
  test('faster mirror reuses its first request', () async {
    handle = (r) async {
      if (r.uri.path == '/github') {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      r.response.add(List.filled(size, 1));
    };
    expect((await download()).path, endsWith('gitee'));
    expect(changes, [null, ge]);
    expect(requests.where((e) => e == '/gitee'), hasLength(1));
  });
  test('404 mirror leaves GitHub transfer running', () async {
    handle = (r) async {
      if (r.uri.path == '/gitee') {
        r.response.statusCode = 404;
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
      r.response.add(List.filled(size, 1));
    };
    expect((await download()).path, endsWith('github'));
    expect(changes, [null, gh]);
  });
  for (final broken in ['corrupt', 'truncated']) {
    test('retry alternate after $broken winner', () async {
      handle = (r) async {
        if (r.uri.path == '/github') {
          r.response.add(List.filled(broken == 'corrupt' ? size : 270000, 0));
        } else {
          await Future<void>.delayed(const Duration(milliseconds: 150));
          r.response.add(List.filled(size, 1));
        }
      };
      expect((await download()).path, endsWith('gitee'));
      expect(changes, [null, gh, ge]);
    });
  }
  test('deadline selects most bytes even below sample size', () async {
    handle = (r) async {
      final n = r.uri.path == '/github' ? 10000 : 40000;
      r.response.add(List.filled(n, 1));
      await r.response.flush();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      r.response.add(List.filled(size - n, 1));
    };
    await download(probe: const Duration(milliseconds: 120));
    expect(changes, [null, ge]);
  });
  test('zero-byte deadline selects before either server responds', () async {
    final gate = Completer<void>();
    handle = (r) async {
      await gate.future;
      r.response.add(List.filled(size, 1));
    };
    final result = download(probe: const Duration(milliseconds: 100));
    await Future<void>.delayed(const Duration(milliseconds: 250));
    final atDeadline = List.of(changes);
    gate.complete();
    await result;
    expect(atDeadline, [null, ge]);
  });

  test('deadline prefers valid headers before the first body byte', () async {
    final gate = Completer<void>();
    // Deliver headers independently of socket buffering; hold both bodies
    // until after the probe timer fires.
    client.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.uri.path == '/gitee') await gate.future;
          final stream = gate.future
              .then((_) => Uint8List.fromList(List.filled(size, 1)))
              .asStream();
          handler.resolve(
            Response<ResponseBody>(
              requestOptions: options,
              statusCode: 200,
              data: ResponseBody(stream, 200),
            ),
          );
        },
      ),
    );
    final result = download(probe: const Duration(milliseconds: 300));
    await Future<void>.delayed(const Duration(milliseconds: 450));
    final atDeadline = List.of(changes);
    gate.complete();
    await result;
    expect(atDeadline, [null, gh]);
  });

  test('zero-byte selection can still fall back on failure', () async {
    handle = (r) async {
      if (r.uri.path == '/gitee') {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        r.response.statusCode = 404;
      } else {
        await Future<void>.delayed(const Duration(milliseconds: 180));
        r.response.add(List.filled(size, 1));
      }
    };
    await download(probe: const Duration(milliseconds: 80));
    expect(changes, [null, ge, gh]);
  });

  test('dual failure does not loop or retry a missing file', () async {
    handle = (r) async {
      r.response.statusCode = 404;
    };
    await expectLater(download(), throwsA(isA<DioException>()));
    expect(requests, unorderedEquals(['/github', '/gitee']));
  });

  test('manual source has no race and no fallback', () async {
    urls.remove(gh);
    handle = (r) async {
      r.response.statusCode = 404;
    };
    await expectLater(download(), throwsA(isA<DioException>()));
    expect(requests, ['/gitee']);
    expect(changes, [ge]);
  });
  test('user cancellation does not start a fallback', () async {
    handle = (r) async {
      cancel.cancel();
    };
    await expectLater(download(), throwsA(isA<DioException>()));
    expect(changes, [null]);
    expect(requests.length, lessThanOrEqualTo(2));
  });
}
