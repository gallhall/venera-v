import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/animeko/animeko_source.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/kazumi/kazumi_source.dart';
import 'package:venera/foundation/video/player_service.dart';
import 'package:venera/foundation/video/video_sniffer.dart';

/// Runs from the Linux application bundle so the native runner is exercised.
Future<void> verifyLinuxVideoSniffing() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  final base = 'http://127.0.0.1:${server.port}';
  final outer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => outer.close(force: true));
  final origin = 'http://127.0.0.1:${outer.port}';
  outer.listen((request) async {
    request.response.headers.contentType = ContentType.html;
    if (request.uri.path == '/plain-page') {
      request.response.headers.set('Referrer-Policy', 'no-referrer');
      request.response.write(
        "<script>fetch('$base/plain').then(r => r.text())</script>",
      );
    } else {
      request.response.write('<iframe src="$base/frame"></iframe>');
    }
    await request.response.close();
  });
  final watch = '$origin/watch';
  final observedHeaders = Completer<Map<String, String?>>();
  server.listen((request) async {
    final response = request.response;
    switch (request.uri.path) {
      case '/plain':
        response.headers.set('Access-Control-Allow-Origin', origin);
        response.headers.contentType = ContentType.text;
        response.write('#EXTM3U\n#EXT-X-VERSION:3\n');
      case '/animeko':
        if (request.headers.value('cookie') == 'fixture=seeded') {
          response.headers.contentType = ContentType.html;
          response.write('<iframe src="/seeded-frame"></iframe>');
        } else {
          response.statusCode = HttpStatus.forbidden;
        }
      case '/frame':
      case '/seeded-frame':
        response.headers.contentType = ContentType.html;
        if (request.uri.path == '/frame') {
          // Dart defaults to SAMEORIGIN, which blocks the outer port.
          response.headers.removeAll('X-Frame-Options');
          response.cookies.add(Cookie('fixture', 'present')..path = '/');
        }
        response.write('''
            <script>
              setTimeout(() => fetch('/redirect').then(r => r.text()), 80);
            </script>
          ''');
      case '/media-page':
        response.headers.contentType = ContentType.html;
        response.write("""
          <video src="/not-video.html"></video>
          <script>setTimeout(() => fetch('/stream'), 1500);</script>
        """);
      case '/not-video.html':
        response.statusCode = HttpStatus.notFound;
        response.headers.contentType = ContentType.html;
        response.write('<h1>Page unavailable</h1>');
      case '/redirect':
        response.statusCode = HttpStatus.found;
        response.headers.set(HttpHeaders.locationHeader, '/stream');
      case '/stream':
        if (!observedHeaders.isCompleted) {
          observedHeaders.complete({
            for (final name in ['cookie', 'referer', 'user-agent'])
              name: request.headers.value(name),
          });
        }
        response.headers.contentType = ContentType(
          'application',
          'vnd.apple.mpegurl',
        );
        response.write('#EXTM3U\n#EXT-X-VERSION:3\n');
      default:
        response.statusCode = HttpStatus.notFound;
    }
    await response.close();
  });

  expect(VideoSniffer.isSupported, isTrue);
  final result = await VideoSniffer.sniff(
    watch,
    userAgent: 'Venera Linux Sniff Test',
  );
  expect(result.url, '$base/stream');
  expect(result.type, VideoStreamType.hls);
  final actual = await observedHeaders.future.timeout(
    const Duration(seconds: 3),
  );
  expect(actual['referer'], '$base/frame');
  expect(actual['cookie'], contains('fixture=present'));
  expect(result.headers['Referer'], actual['referer']);
  expect(result.headers['Cookie'], actual['cookie']);
  expect(result.headers['User-Agent'], actual['user-agent']);

  final kazumi = KazumiSource.create(
    KazumiRule.fromJson({
      'name': 'Linux sniffing fixture',
      'baseURL': base,
      'searchURL': '$base/search?keyword=@keyword',
      'searchList': '//ul/li',
      'searchName': './/a',
      'searchResult': './/a/@href',
      'chapterRoads': '//div',
      'chapterResult': './/a',
      'userAgent': 'Venera Linux Sniff Test',
    }),
    '',
  );
  final playInfo = await kazumi.loadVideoPlayInfo!('fixture', watch);
  expect(playInfo.error, isFalse, reason: playInfo.errorMessage);
  final playRequest = VideoStreamRequest.fromPlayInfo(playInfo.data);
  expect(playRequest.url, '$base/stream');
  expect(playRequest.headers['Cookie'], actual['cookie']);
  expect(playRequest.headers['Referer'], actual['referer']);

  final animeko = AnimekoSource.create(
    AnimekoSourceConfig({
      'id': 'linux-sniffing-fixture',
      'factoryId': 'web-selector',
      'arguments': {
        'name': 'Linux sniffing fixture',
        'searchConfig': {
          'matchVideo': {
            'cookies': 'fixture=seeded',
            'matchVideoUrl': r'/stream$',
          },
        },
      },
    }),
    '',
  );
  final animekoInfo = await animeko.loadVideoPlayInfo!(
    'fixture',
    '$base/animeko',
  );
  expect(animekoInfo.error, isFalse, reason: animekoInfo.errorMessage);
  final animekoRequest = VideoStreamRequest.fromPlayInfo(animekoInfo.data);
  expect(animekoInfo.data.sources.single.type, VideoStreamType.hls);
  expect(animekoRequest.url, '$base/stream');
  expect(animekoRequest.headers['Cookie'], 'fixture=seeded');
  expect(animekoRequest.headers['Referer'], '$base/seeded-frame');

  // Only Response.text() identifies this extensionless playlist. WebKit
  // knows the HTTP referrer policy, which the injected script cannot see.
  final plain = await VideoSniffer.sniff('$origin/plain-page');
  expect(plain.url, '$base/plain');
  expect(plain.type, VideoStreamType.hls);
  expect(plain.hasObservedReferrer, isTrue);
  expect(plain.headers['Origin'], origin);
  expect(plain.headers, isNot(contains('Referer')));
  expect(plain.headers, isNot(contains('Cookie')));

  final mediaPage = await VideoSniffer.sniff('$base/media-page');
  expect(mediaPage.url, '$base/stream');
  expect(mediaPage.type, VideoStreamType.hls);

  // The failed job must close its pages without interfering with the next call.
  await expectLater(
    VideoSniffer.sniff('$base/empty', timeout: const Duration(seconds: 1)),
    throwsA(contains('No video found')),
  );
  final next = await VideoSniffer.sniff(watch);
  expect(next.url, '$base/stream');
}
