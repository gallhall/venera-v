import 'dart:async';

import 'package:venera/foundation/video/video_sniff_operation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/video/video_sniffer.dart';
import 'package:venera/foundation/kazumi/kazumi_source.dart';

void main() {
  test('AGE failure clip is not an episode, including signed media URLs', () {
    const base = 'https://kjjsaas-sh.oss-cn-shanghai.aliyuncs.com/u/3401405881/';
    const clip = '${base}20240818-936952-fc31b16575e80a7562cdb1f81a39c6b0.mp4';
    final exclude = KazumiSource.excludedStreamPattern('kazumi_AGE');
    for (final url in [clip, '$clip?t=1', '$clip#video']) {
      expect(VideoSniffer.streamCandidate(url, kind: 'media', exclude: exclude), isNull);
    }
    expect(VideoSniffer.isStream('${base}short.mp4', exclude: exclude), isTrue);
    expect(KazumiSource.excludedStreamPattern('kazumi_other'), isNull);
  });

  test('only AGE on Windows opens the known nested player frames', () {
    final pattern = KazumiSource.playerFramePattern('kazumi_AGE', windows: true)!;
    for (final host in ['m3u8', 'yyds']) {
      expect(pattern.hasMatch('https://$host.wuzhoupai.com:8443/?url=demo'), isTrue);
    }
    for (final url in [
      'https://m3u8.wuzhoupai.com:8443/?url=',
      'https://m3u8.wuzhoupai.com.example.org:8443/?url=demo',
      'https://m3u8.wuzhoupai.com:8443/episode.m3u8',
      'https://other.example.org/?url=demo',
    ]) {
      expect(pattern.hasMatch(url), isFalse);
    }
    expect(KazumiSource.playerFramePattern('kazumi_AGE', windows: false), isNull);
    expect(KazumiSource.playerFramePattern('kazumi_other', windows: true), isNull);
  });


  test('native headers keep recent URLs, omitted referer and direct precedence', () {
    final headers = SniffRequestHeaders();
    for (var i = 0; i < 1000; i++) {
      headers.record('url$i', {'referer': 'page$i'});
    }
    headers.record('url0', {'origin': 'new', 'ignored': 'value'});
    headers.record('url1000', {});
    expect(headers.resolve('url0', null), {'Origin': 'new'});
    expect(headers.resolve('url1', null), isNull);
    expect(headers.resolve('url1000', null), isEmpty);
    expect(headers.resolve('url0', {'Referer': 'direct'}), {'Referer': 'direct'});
    headers.record('url0', null);
    expect(headers.resolve('url0', null), isNull);
  });

  test('the sniff deadline includes a page that never finishes opening', () async {
    final opening = Completer<void>();
    final released = <String>[];
    final operation = VideoSniffOperation<String>((error, stack) => fail('$error'));
    operation.onClose(() => released.add('native context'));
    final result = operation.run(
      timeout: Duration.zero,
      start: () => opening.future,
      timeoutError: () => TimeoutException('open'),
    );

    await expectLater(result, throwsA(isA<TimeoutException>()));
    expect(released, ['native context']);
    opening.completeError(StateError('late platform failure'));
    await Future<void>.delayed(Duration.zero);
    expect(operation.finished, isTrue);
  });

  test('one failed page cleanup does not stop the remaining cleanup', () async {
    final errors = <Object>[];
    final released = <String>[];
    final operation = VideoSniffOperation<String>((error, stack) => errors.add(error));
    operation.onClose(() => throw StateError('first page'));
    operation.onClose(() => released.add('second page'));
    operation.onClose(() => released.add('native context'));

    expect(await operation.run(
      timeout: const Duration(seconds: 1),
      start: () async => operation.found('stream'),
      timeoutError: () => TimeoutException('stream'),
    ), 'stream');
    expect(errors, [isA<StateError>()]);
    expect(released, ['second page', 'native context']);
  });


  test('custom video match extracts v and nested pages take priority', () {
    const url = 'https://player.test/?url=https://cdn.test/a.m3u8';
    var match = RegExp(r'url=(?<v>https://cdn\.test/[^&]+)');
    expect(VideoSniffer.streamCandidate(url, match: match),
        (url: 'https://cdn.test/a.m3u8', deferred: false));
    expect(VideoSniffer.streamCandidate(url, match: match,
        nested: RegExp(r'player\.test'), embedded: true), isNull);
    expect(VideoSniffer.streamCandidate('https://cdn.test/a.mp4',
        match: RegExp('mp4')), (url: 'https://cdn.test/a.mp4', deferred: false));
    expect(VideoSniffer.streamCandidate(url, match: RegExp(r'(?<v>player)')), isNull);
  });

  test('a stream found inside a player url waits for the signed one', () {
    // Animeko's default pattern, as 稀饭动漫 uses it.
    var match = RegExp(
      r'(?<v>http(s)?:\/\/(?!.*http(s)?:\/\/).+((\.mp4)|(\.mkv)|(m3u8)).*'
      r'(\?.+)?)|(akamaized)|(bilivideo.com)',
    );
    const player = 'https://player.test/index.php?code=a&url='
        'https://cdn.test/01.mp4';
    expect(VideoSniffer.streamCandidate(player, match: match),
        (url: 'https://cdn.test/01.mp4', deferred: true));
    // After the delay it is taken as it is.
    expect(VideoSniffer.streamCandidate('https://cdn.test/01.mp4',
        match: match, kind: 'embedded'),
        (url: 'https://cdn.test/01.mp4', deferred: false));
    const signed = 'https://cdn.test/01.mp4?sign=abc&t=1';
    expect(VideoSniffer.streamCandidate(signed, match: match),
        (url: signed, deferred: false));
    // A match inside the url without a v group plays the whole url.
    const cdn = 'https://x.akamaized.net/stream';
    expect(VideoSniffer.streamCandidate(cdn, match: match),
        (url: cdn, deferred: false));
  });

  group('isStream', () {
    test('streams by extension, not segments or pages', () {
      for (var url in [
        'https://cdn.example.com/a/index.m3u8',
        'https://cdn.example.com/a/index.M3U8?token=1',
        'https://cdn.example.com/a/manifest.mpd',
        'https://cdn.example.com/a/video.mp4?t=1#x',
        'http://cdn.example.com/a/video.flv',
      ]) {
        expect(VideoSniffer.isStream(url), isTrue, reason: url);
      }
      for (var url in [
        'https://cdn.example.com/a/seg_001.ts',
        'https://cdn.example.com/a/chunk.m4s',
        'https://example.com/play.html?file=a.mp4',
        'https://example.com/player.js',
        'blob:https://example.com/abc',
        'data:video/mp4;base64,AAAA',
      ]) {
        expect(VideoSniffer.isStream(url), isFalse, reason: url);
      }
    });

    test('custom match and exclude', () {
      var match = RegExp(r'/api/stream\?id=');
      expect(
        VideoSniffer.isStream('https://e.com/api/stream?id=1', match: match),
        isTrue,
      );
      expect(
        VideoSniffer.isStream('https://e.com/a.m3u8', match: match),
        isFalse,
      );
      expect(
        VideoSniffer.isStream(
          'https://ads.e.com/pre.mp4',
          exclude: RegExp(r'ads\.'),
        ),
        isFalse,
      );
    });

    test('confirmed streams need no extension, unless there is a match', () {
      const url = 'https://e.com/api/play?id=1';
      expect(VideoSniffer.isStream(url), isFalse);
      expect(VideoSniffer.isStream(url, confirmed: true), isTrue);
      expect(
        VideoSniffer.isStream(url, confirmed: true, match: RegExp(r'\.m3u8')),
        isFalse,
      );
      expect(
        VideoSniffer.isStream(url, confirmed: true, exclude: RegExp('api')),
        isFalse,
      );
      expect(
        VideoSniffer.isStream('blob:https://e.com/1', confirmed: true),
        isFalse,
      );
    });
  });

  test('stream urls embedded in iframe player urls', () {
    expect(
      VideoSniffer.embeddedStream(
        'https://player.e.com/?url=https%3A%2F%2Fcdn.e.com%2Fa%2Findex.m3u8&next=1',
      ),
      'https://cdn.e.com/a/index.m3u8',
    );
    expect(
      VideoSniffer.embeddedStream(
        'https://player.e.com/m3u8.php?id=1&v=https://cdn.e.com/b.mp4?sign=x',
      ),
      'https://cdn.e.com/b.mp4?sign=x',
    );
    expect(
      VideoSniffer.embeddedStream('https://player.e.com/?url=/a.m3u8'),
      isNull,
    );
    expect(VideoSniffer.embeddedStream('https://e.com/play/1.html'), isNull);
    expect(VideoSniffer.embeddedStream('https://e.com/?a=%E0%A4%A'), isNull);
    expect(
      VideoSniffer.embeddedStream(
        'https://player.e.com/?url=https://ads.e.com/a.mp4',
        exclude: RegExp(r'ads\.'),
      ),
      isNull,
    );
  });

  group('streamCandidate', () {
    test('prefers a reported stream over the stream in its query', () {
      const url = 'https://jx.example.com/hls/index.m3u8'
          '?url=https://cdn.example.com/a.m3u8';
      expect(
        VideoSniffer.streamCandidate(url, embedded: true),
        (url: url, deferred: false),
      );
    });

    test('prefers confirmed streams without an extension', () {
      const url = 'https://jx.example.com/play'
          '?url=https://cdn.example.com/a.m3u8';
      for (var kind in ['m3u8', 'media', 'embedded']) {
        expect(
          VideoSniffer.streamCandidate(url, kind: kind, embedded: true),
          (url: url, deferred: false),
          reason: kind,
        );
      }
    });

    test('defers query streams only in embedded mode', () {
      const url = 'https://jx.example.com/player.html'
          '?url=https://cdn.example.com/a.m3u8';
      expect(VideoSniffer.streamCandidate(url), isNull);
      expect(
        VideoSniffer.streamCandidate(url, embedded: true),
        (url: 'https://cdn.example.com/a.m3u8', deferred: true),
      );
      expect(
        VideoSniffer.streamCandidate(
          url,
          embedded: true,
          exclude: RegExp(r'cdn\.example\.com'),
        ),
        isNull,
      );
    });

    test('keeps custom match and exclude rules for reported streams', () {
      const url = 'https://jx.example.com/api/play?id=1';
      expect(
        VideoSniffer.streamCandidate(url, match: RegExp(r'/api/play')),
        (url: url, deferred: false),
      );
      expect(
        VideoSniffer.streamCandidate(url, kind: 'media', match: RegExp('hls')),
        isNull,
      );
      expect(
        VideoSniffer.streamCandidate(url, kind: 'media', exclude: RegExp('api')),
        isNull,
      );
    });
  });

  test('referrer policies, legacy values and lists', () {
    expect(VideoSniffer.referrerPolicy('never'), 'no-referrer');
    expect(VideoSniffer.referrerPolicy(' No-Referrer '), 'no-referrer');
    expect(VideoSniffer.referrerPolicy('always'), 'unsafe-url');
    expect(VideoSniffer.referrerPolicy('origin'), 'origin');
    expect(
      VideoSniffer.referrerPolicy('origin-when-crossorigin'),
      'origin-when-cross-origin',
    );
    expect(
      VideoSniffer.referrerPolicy('default'),
      'strict-origin-when-cross-origin',
    );
    // The last valid value wins: meta tags in order, then a fetch call's.
    expect(VideoSniffer.referrerPolicy('never,origin'), 'origin');
    expect(VideoSniffer.referrerPolicy('never,unknown,'), 'no-referrer');
    expect(VideoSniffer.referrerPolicy('unknown'), isNull);
    expect(VideoSniffer.referrerPolicy(''), isNull);
    expect(VideoSniffer.referrerPolicy(null), isNull);
  });

  group('refererFor', () {
    const page = 'https://player.e.com/play/1?id=2#t=3';
    const cdn = 'https://v.bdxiguavod.com/video/abc/';
    const same = 'https://player.e.com/video.mp4';
    String? referer(String policy, [String stream = cdn]) =>
        VideoSniffer.refererFor(page, stream, policy);

    test('page url without a policy, as before', () {
      expect(
        VideoSniffer.refererFor(page, cdn),
        'https://player.e.com/play/1?id=2',
      );
      expect(referer('unknown'), 'https://player.e.com/play/1?id=2');
      expect(referer('always'), 'https://player.e.com/play/1?id=2');
      expect(
        VideoSniffer.refererFor('https://u:p@e.com:8443/a', cdn),
        'https://e.com:8443/a',
      );
    });

    test('none for no-referrer', () {
      expect(referer('never'), isNull);
      expect(referer('no-referrer'), isNull);
      expect(referer('origin,never'), isNull);
    });

    test('origin only for origin policies', () {
      expect(referer('origin'), 'https://player.e.com/');
      expect(referer('origin', same), 'https://player.e.com/');
      expect(referer('strict-origin'), 'https://player.e.com/');
      expect(referer('origin-when-cross-origin'), 'https://player.e.com/');
      expect(referer('default'), 'https://player.e.com/');
      expect(
        referer('origin-when-cross-origin', same),
        'https://player.e.com/play/1?id=2',
      );
    });

    test('same-origin and downgrades', () {
      expect(referer('same-origin'), isNull);
      expect(referer('same-origin', same), 'https://player.e.com/play/1?id=2');
      const http = 'http://cdn.e.com/a.mp4';
      expect(referer('strict-origin', http), isNull);
      expect(referer('strict-origin-when-cross-origin', http), isNull);
      expect(referer('no-referrer-when-downgrade', http), isNull);
      expect(
        referer('no-referrer-when-downgrade'),
        'https://player.e.com/play/1?id=2',
      );
      expect(referer('origin', http), 'https://player.e.com/');
    });

    test('none from pages that are not http', () {
      expect(VideoSniffer.refererFor('about:srcdoc', cdn), isNull);
      expect(VideoSniffer.refererFor('about:blank', cdn, 'always'), isNull);
    });
  });

  test('replays referer, origin, user agent and cookie only', () {
    expect(
      VideoSniffer.replayHeaders({
        'referer': 'https://e.com/play/1',
        'ORIGIN': 'https://e.com',
        'User-Agent': 'UA',
        'cookie': 'a=1',
        'Accept': '*/*',
        'Range': 'bytes=0-',
      }),
      {
        'Referer': 'https://e.com/play/1',
        'Origin': 'https://e.com',
        'User-Agent': 'UA',
        'Cookie': 'a=1',
      },
    );
    expect(VideoSniffer.typeOf('https://e.com/a.m3u8?x'), VideoStreamType.hls);
    expect(VideoSniffer.typeOf('https://e.com/a.flv'), VideoStreamType.auto);
  });

  group('resolveWebSources', () {
    var info = VideoPlayInfo.fromJson({
      'headers': {'Referer': 'https://site.com/'},
      'sources': [
        {'name': 'Line 1', 'url': 'https://site.com/play/1', 'type': 'web'},
        {'name': 'Line 2', 'url': 'https://cdn.com/b.mp4'},
        {
          'name': 'Line 3',
          'url': 'https://site.com/play/3',
          'type': 'web',
          'headers': {'X-Line': '3'},
        },
      ],
    });

    test('replaces pages by their streams and drops failed ones', () async {
      var pages = <String, Map<String, String>>{};
      var resolved = await info.resolveWebSources((url, headers) async {
        pages[url] = headers;
        if (url.endsWith('/3')) throw 'No video found';
        return (
          url: 'https://cdn.com/a.m3u8',
          headers: {'referer': 'https://player.com/embed'},
          type: VideoStreamType.hls,
        );
      });
      // Pages are loaded with the source's headers.
      expect(pages['https://site.com/play/1'], {'Referer': 'https://site.com/'});
      expect(pages['https://site.com/play/3'], {
        'Referer': 'https://site.com/',
        'X-Line': '3',
      });
      expect(resolved.sources.map((s) => s.name), ['Line 1', 'Line 2']);
      var first = resolved.sources.first;
      expect(first.url, 'https://cdn.com/a.m3u8');
      expect(first.type, VideoStreamType.hls);
      // The page's referer wins over the play info's one.
      expect(resolved.headersFor(first), {
        'referer': 'https://player.com/embed',
      });
      expect(resolved.hasWebSources, isFalse);
    });

    test('no referer when the page sent none', () async {
      var resolved = await info.resolveWebSources(
        (url, headers) async => (
          url: 'https://v.bdxiguavod.com/video/abc/',
          headers: {'User-Agent': 'UA'},
          type: VideoStreamType.auto,
        ),
      );
      // Not even the play info's one.
      expect(resolved.headersFor(resolved.sources.first), {'User-Agent': 'UA'});
      expect(resolved.headersFor(resolved.sources[1]), {
        'Referer': 'https://site.com/',
      });
    });

    test('an empty source header removes the shared one', () {
      var info = VideoPlayInfo.fromJson({
        'headers': {'Referer': 'https://site.com/', 'X-A': '1'},
        'sources': [
          {
            'url': 'https://cdn.com/a.mp4',
            'headers': {'referer': '', 'X-B': '2'},
          },
        ],
      });
      expect(info.headersFor(info.sources.first), {'X-A': '1', 'X-B': '2'});
    });

    test('throws when no source is left', () async {
      var only = VideoPlayInfo.fromJson({
        'url': 'https://site.com/play/1',
        'type': 'web',
      });
      expect(
        () => only.resolveWebSources((_, _) async => throw 'No video found'),
        throwsA('No video found'),
      );
    });
  });
}
