import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/network/file_downloader.dart';
import 'package:venera/network/file_transfer.dart';

import 'fake_transfers.dart';

void main() {
  late HttpServer server;
  late Directory dir;
  final body = List.generate(4096, (i) => i % 251);

  setUp(() async {
    final previous = BackgroundTransfers.instance;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response.add(body);
      await request.response.close();
    });
    dir = await Directory.systemTemp.createTemp('venera_transfer_test');
    addTearDown(() async {
      BackgroundTransfers.instance = previous;
      await server.close(force: true);
      await dir.delete(recursive: true);
    });
  });

  String url() => 'http://127.0.0.1:${server.port}/file.zip';

  test('a platform without background transfers leaves every file to the caller', () async {
    const none = NoBackgroundTransfers();
    expect(none.supported, isFalse);
    expect(await none.available, isFalse);
    var built = false;
    Map<String, Object?> job() {
      built = true;
      return {};
    }
    await none.enqueue(() => [job()]);
    expect(await none.fetch(job), isFalse);
    // No request is described for a transfer that will not happen.
    expect(built, isFalse);
    await none.pause(dir.path);
    await none.remove(dir.path);
    await none.forget(dir.path);
    expect(() => none.requestAdapter(dir.path, CancelToken()), throwsUnsupportedError);
  });

  test('a job names its file and its request, and a range is another job', () {
    final file = File('${dir.path}/seg_0.ts');
    final whole = transferJob(url(), file, {'Referer': 'https://example.com/'});
    final part = transferJob(url(), file, {'Referer': 'https://example.com/'},
      range: '0-99');
    expect(whole['path'], file.path);
    expect(whole['url'], url());
    expect(whole['headers'], {'Referer': 'https://example.com/'});
    expect(part['headers'], {'Referer': 'https://example.com/', 'Range': 'bytes=0-99'});
    expect(whole['id'], startsWith('${file.path}:'));
    expect(part['id'], isNot(whole['id']));
    expect(transferJob(url(), file, const {})['id'], whole['id']);
  });

  test('the identity of a request does not depend on the order of its keys', () {
    expect(transferIdentity({'a': 1, 'b': [{'c': 2, 'd': 3}]}),
      transferIdentity({'b': [{'d': 3, 'c': 2}], 'a': 1}));
    expect(transferIdentity({'a': 1}), isNot(transferIdentity({'a': 2})));
  });

  test('archive streams without Content-Length or range support', () async {
    BackgroundTransfers.instance = const NoBackgroundTransfers();
    final path = '${dir.path}/stream.zip';
    final statuses = await FileDownloader(url(), path).start().toList();
    expect(statuses.last.isFinished, isTrue);
    expect(File(path).readAsBytesSync(), body);
  });

  for (final mode in ['resume', 'ignored', 'wrong-range', 'different-url', 'no-head', 'no-validator', 'weak', 'changed-tag']) {
    test('archive byte integrity: $mode', () async {
      BackgroundTransfers.instance = const NoBackgroundTransfers();
      final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => host.close(force: true));
      final link = 'http://127.0.0.1:${host.port}/range.zip';
      final path = '${dir.path}/range.zip';
      final file = File(path);
      final status = File('$path.download');
      final previous = mode == 'different-url' ? url() : link;
      final tag = mode == 'no-validator' ? null : mode == 'weak' ? 'W/"old"' : '"version"';
      final stale = ['no-validator', 'weak', 'changed-tag'].contains(mode);
      await file.writeAsBytes([...(stale ? List.filled(120, 255) : body.take(120)), ...List.filled(body.length - 120,0)]);
      await status.writeAsString('${transferIdentity([previous,body.length,tag])}\n120');
      final ranges = <String?>[];
      host.listen((request) async {
        final res = request.response;
        if (tag != null) res.headers.set('ETag', tag);
        if (request.method == 'HEAD') {
          if (mode == 'no-head') {
            res.statusCode = 405;
          } else {
            res.contentLength = body.length;
          }
        } else {
          final range = request.headers.value('range');
          ranges.add(range);
          if (range != null) expect(request.headers.value('if-range'), tag);
          if (mode == 'changed-tag') res.headers.set('ETag', '"new"');
          if (range == null || mode == 'ignored') {
            res.add(body);
          } else {
            final start = int.parse(range.substring(6).split('-').first);
            res.statusCode = 206;
            res.headers.set('Content-Range', mode == 'wrong-range' ?
               'bytes 0-9/10' : 'bytes $start-${body.length-1}/${body.length}');
            res.add(body.sublist(start));
          }
        }
        await res.close();
      });
      final events = await FileDownloader(link,path).start().toList();
      expect(events.last.isFinished, isTrue);
      expect(await file.readAsBytes(),body);
      expect(status.existsSync(),isFalse);
      if (mode == 'resume') expect(ranges, ['bytes=120-4095']);
      if (mode == 'different-url') expect(ranges, ['bytes=0-4095']);
      if (['no-head','no-validator','weak'].contains(mode)) expect(ranges,[null]);
      if (mode == 'changed-tag') expect(ranges, ['bytes=120-4095',null]);
    });
  }

  test('archive rejects a short range and resumes at the last written byte', () async {
    BackgroundTransfers.instance = const NoBackgroundTransfers();
    final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => host.close(force: true));
    final link = 'http://127.0.0.1:${host.port}/resume.zip';
    final path = '${dir.path}/resume.zip';
    var attempts = 0;
    host.listen((request) async {
      final response = request.response;
      response.headers.set('ETag', '"version"');
      if (request.method == 'HEAD') {
        response.contentLength = body.length;
      } else {
        final offset = attempts++ == 0 ? 0 : 300;
        expect(request.headers.value('range'), 'bytes=$offset-4095');
        response.statusCode = 206;
        response.headers.set('Content-Range', 'bytes $offset-4095/4096');
        response.add(body.sublist(offset, offset == 0 ? 300 : body.length));
      }
      await response.close();
    });
    await expectLater(FileDownloader(link,path).start().toList(),throwsA(isA<HttpException>()));
    final result = await FileDownloader(link,path).start().last;
    expect(result.isFinished,isTrue);
    expect(await File(path).readAsBytes(),body);
    // A leaked progress timer would now try to add to a closed stream.
    await Future<void>.delayed(const Duration(milliseconds:1100));
  });

  test('archive writes parallel ranges at their original offsets', () async {
    BackgroundTransfers.instance = const NoBackgroundTransfers();
    final host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => host.close(force: true));
    const split = 16 * 1024 * 1024;
    const size = split + 4096;
    final second = Completer<void>();
    host.listen((request) async {
      final response = request.response;
      response.headers.set('ETag', '"version"');
      if (request.method == 'HEAD') {
        response.contentLength = size;
      } else {
        final range = request.headers.value('range')!.substring(6);
        response.statusCode = 206;
        response.headers.set('Content-Range', 'bytes $range/$size');
        if (range == '0-${split - 1}') {
          await second.future.timeout(const Duration(seconds: 5));
          response.add(Uint8List(split)..fillRange(0, split, 17));
        } else {
          expect(range, '$split-${size - 1}');
          response.add(body);
          second.complete();
        }
      }
      await response.close();
    });
    final link = 'http://127.0.0.1:${host.port}/parallel.zip';
    final path = '${dir.path}/parallel.zip';
    final result = await FileDownloader(link, path).start().last;
    expect(result.isFinished, isTrue);
    final bytes = await File(path).readAsBytes();
    expect(bytes.length, size);
    expect(bytes.take(split).every((value) => value == 17), isTrue);
    expect(bytes.sublist(split), body);
  });

  test('one file is downloaded through the background transfers when they work', () async {
    final transfers = FakeTransfers();
    BackgroundTransfers.instance = transfers;
    final path = '${dir.path}/file.zip';
    final statuses = await FileDownloader(url(), path).start().toList();
    expect(statuses.last.isFinished, isTrue);
    expect(statuses.last.downloadedBytes, body.length);
    expect(File(path).readAsBytesSync(), body);
    expect(transfers.fetched.single['path'], path);
    expect(transfers.fetched.single['id'], '$path:${transferIdentity(url())}');
  });

  test('a failed background transfer of one file is reported, not retried here', () async {
    final transfers = FakeTransfers()..behaviour = FakeFetch.giveUp;
    BackgroundTransfers.instance = transfers;
    final path = '${dir.path}/file.zip';
    await expectLater(FileDownloader(url(), path).start().toList(),
      throwsA(isA<HttpException>()));
    expect(File(path).existsSync(), isFalse);
  });

  test('stopping the download of one file stops its background transfer', () async {
    final transfers = FakeTransfers()..behaviour = FakeFetch.hang;
    BackgroundTransfers.instance = transfers;
    final path = '${dir.path}/file.zip';
    final downloader = FileDownloader(url(), path);
    final errors = <Object>[];
    final done = Completer<void>();
    downloader.start().listen((_) {}, onError: errors.add, onDone: done.complete);
    while (transfers.fetched.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await downloader.stop();
    await done.future.timeout(const Duration(seconds: 5));
    expect(transfers.paused, [path]);
    // Stopped on purpose: not an error.
    expect(errors, isEmpty);
  });
}
