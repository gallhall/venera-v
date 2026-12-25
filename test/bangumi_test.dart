import 'dart:async';

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/bangumi/bangumi.dart';
import 'package:venera/foundation/bangumi/bangumi_source_load.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/utils/translations.dart';

/// Answers requests of [BangumiApi] with [handler], and records them.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);

  final (int, Object?) Function(RequestOptions options) handler;

  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    var (status, body) = handler(options);
    return ResponseBody.fromString(
      body == null ? '' : jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

BangumiApi _api(_Adapter adapter, {String? token}) {
  return BangumiApi(token: token, dio: Dio()..httpClientAdapter = adapter);
}

/// A user's collection on Bangumi.
class _FakeApi extends BangumiApi {
  _FakeApi(this.episodeList) : super(dio: Dio());

  final List<BangumiEpisode> episodeList;

  BangumiCollection? collected;

  final statuses = <int, int>{};

  final calls = <String>[];

  Object? failure;

  @override
  Future<List<BangumiEpisode>> episodes(
    int subjectId, {
    CancelToken? cancelToken,
    Duration? totalTimeout,
  }) async {
    calls.add('episodes');
    var error = failure;
    if (error != null) {
      throw error;
    }
    return episodeList;
  }

  @override
  Future<BangumiCollection?> collection(String username, int subjectId) async {
    return collected;
  }

  @override
  Future<void> updateCollection(
    int subjectId, {
    int? type,
    int? rate,
    int? epStatus,
  }) async {
    calls.add('collection type=$type ep=$epStatus');
    collected = BangumiCollection(
      type: type ?? collected!.type,
      epStatus: epStatus ?? collected?.epStatus ?? 0,
    );
  }

  @override
  Future<Map<int, int>> episodeStatuses(int subjectId) async {
    return Map.of(statuses);
  }

  @override
  Future<void> markEpisodes(
    int subjectId,
    List<int> episodeIds,
    int status,
  ) async {
    calls.add('episodes $episodeIds=$status');
    for (var id in episodeIds) {
      statuses[id] = status;
    }
  }
}

class _TestManager extends BangumiManager {
  _TestManager(this.testProgress, this.binding) : super.forTesting();

  final BangumiProgress testProgress;
  BangumiBinding? binding;
  bool enabled = true;
  bool loggedIn = true;

  @override
  bool get autoSync => enabled;

  @override
  bool get isLoggedIn => loggedIn;

  @override
  BangumiProgress get progress => testProgress;

  @override
  BangumiBinding? bindingOf(String sourceKey, String id) => binding;

  Future<BangumiSyncResult> finish({int number = 1}) => onFinished(
    sourceKey: 'source', id: 'video', title: '', position: number);
}

List<BangumiEpisode> _season(int count, {int firstSort = 1}) => [
  for (var i = 1; i <= count; i++)
    BangumiEpisode(id: 100 + i, ep: i, sort: (firstSort + i - 1).toDouble()),
];

void main() {
  group('Bangumi history and search history', () {
    test('history IDs are namespaced and parse only positive subject IDs', () {
      expect(bangumiHistoryId(42), 'bangumi:42');
      expect(bangumiSubjectIdFromHistory(bangumiHistoryId(42)), 42);
      expect(bangumiSubjectIdFromHistory(bangumiHistoryId(1)), 1);
      for (var id in [
        '',
        '42',
        'other:42',
        'bangumi:',
        'bangumi:0',
        'bangumi:-1',
        'bangumi:+1',
        'bangumi:01',
        'bangumi:1.5',
        'bangumi:42:1',
        'bangumi:42 ',
        'bangumi:42\n',
        'bangumi:999999999999999999999999999999',
      ]) {
        expect(bangumiSubjectIdFromHistory(id), isNull, reason: id);
      }
      expect(() => bangumiHistoryId(0), throwsArgumentError);
      expect(() => bangumiHistoryId(-1), throwsArgumentError);
    });
    test(
      'built-in type and badge survive source removal and serialization',
      () {
        var type = ComicType.fromKey('bangumi');
        expect(type.isBangumi, isTrue);
        expect(ComicType(type.value).sourceKey, 'bangumi');
        expect(ComicType(type.value).sourceName, 'Bangumi');
        expect(ComicType.local.isBangumi, isFalse);
        expect(ComicType.fromKey('other-source').isBangumi, isFalse);
        expect(ComicType.fromKey('Unknown:123').value, 123);
      },
    );
    test(
      'subject history carries video position and watched subject numbers',
      () {
        const subject = BangumiSubject(
          id: 42,
          type: 2,
          name: 'Original',
          nameCn: 'Chinese title',
          image: 'cover',
        );
        var history = bangumiSubjectHistory(
          subject,
          const BangumiLocalProgress(
            episode: 2,
            position: 80,
            duration: 100,
            watched: {1, 2},
          ),
        );
        expect(history.id, 'bangumi:42');
        expect(history.title, 'Chinese title');
        expect(history.cover, 'cover');
        expect(history.type, ComicType.bangumi);
        expect(history.sourceKey, 'bangumi');
        expect(history.isVideo, isTrue);
        expect(history.group, isNull);
        expect(history.readEpisode, {'1', '2'});
        expect(bangumiHistoryProgress(history).toJson(), {
          'episode': 2,
          'position': 80,
          'duration': 100,
          'watched': [1, 2],
        });
        expect(History.formatSeconds(history.page), '1:20');
        expect(history.description, contains('1:20'));
        expect(
          bangumiSubjectHistory(
            const BangumiSubject(id: 42, type: 2, name: 'Original'),
            const BangumiLocalProgress(),
          ).title,
          'Original',
        );
      },
    );
    test(
      'search keywords are trimmed, unique, recent first and capped at 50',
      () {
        expect(bangumiSearchHistory(null), isEmpty);
        expect(bangumiSearchHistory([' a ', 'b', 'a', '', 1], add: ' b '), [
          'b',
          'a',
        ]);
        expect(bangumiSearchHistory(['a', 'b'], add: '  '), ['a', 'b']);
        expect(bangumiSearchHistory(['a', 'b'], remove: ' a '), ['b']);
        expect(bangumiSearchHistory(['a'], clear: true), isEmpty);
        var list = bangumiSearchHistory(
          List.generate(60, (i) => '$i'),
          add: 'new',
        );
        expect(list.length, 50);
        expect(list.first, 'new');
        expect(list.last, '48');
      },
    );
  });
  test('trending parses wrapped and direct subjects, skips invalid items', () {
    var page = BangumiTrendingPage.fromJson({
      'data': [
        {
          'subject': {
            'id': 1,
            'name': 'a',
            'nameCN': 'cn',
            'rating': {'score': 8.2},
            'images': {'small': '//example.com/1'},
          },
          'count': 10,
        },
        {'id': 2, 'name': 'b'},
        {'subject': null},
        'bad',
      ],
      'total': 30,
    });
    expect(page.subjects.map((s) => s.id), [1, 2]);
    expect(page.subjects.first.displayName, 'cn');
    expect(page.subjects.first.score, 8.2);
    expect(page.subjects.first.image, 'https://example.com/1');
    expect(page.count, 4);
    expect(page.total, 30);
    expect(
      BangumiTrendingPage.fromJson([
        {'id': 3},
      ]).subjects.single.id,
      3,
    );
    expect(
      BangumiTrendingPage.fromJson({
        'items': [
          {'id': 4},
        ],
      }).subjects.single.id,
      4,
    );
    expect(BangumiTrendingPage.fromJson(null).count, 0);
  });
  test(
    'trending is public, uses configured next base and raw offset',
    () async {
      var old = appdata.settings['bangumiNextApiBase'];
      addTearDown(() => appdata.settings['bangumiNextApiBase'] = old);
      appdata.settings['bangumiNextApiBase'] = 'https://mirror.example/next/';
      var adapter = _Adapter(
        (_) => (
          200,
          [
            {
              'subject': {'id': 1},
            },
          ],
        ),
      );
      var page = await _api(adapter).trending(offset: 40);
      expect(page.subjects.single.id, 1);
      var request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.uri.path, '/next/p1/trending/subjects');
      expect(request.uri.queryParameters, {
        'type': '2',
        'limit': '20',
        'offset': '40',
      });
      expect(request.headers.containsKey('Authorization'), isFalse);
      var failed = _Adapter((_) => (503, {'title': 'Unavailable'}));
      await expectLater(
        _api(failed).trending(),
        throwsA(isA<BangumiException>()),
      );
    },
  );

  // Errors are translated; no translations are loaded in unit tests.
  AppTranslation.translations = {};

  group('subject names and source matching', () {
    test(
      'infobox aliases accept string and v records, ignore malformed fields',
      () {
        var subject = BangumiSubject.fromJson({
          'id': 1,
          'name_cn': 'Chinese',
          'name': 'Original',
          'infobox': [
            {'key': '\u522b\u540d', 'value': 'Alias'},
            {
              'key': '\u522b\u540d',
              'value': [
                {'k': 'en', 'v': ' English '},
                {'v': 'Alias'},
                {'v': 'Chinese'},
                {'v': ''},
                {'v': 42},
                null,
                'bad',
              ],
            },
            {'key': '\u4e2d\u6587\u540d', 'value': 'Other Chinese'},
            {'key': 'unrelated', 'value': 'Ignore'},
            {'key': '\u522b\u540d', 'value': 42},
            null,
          ],
        })!;
        expect(subject.aliases, ['Alias', 'English', 'Other Chinese']);
        expect(subject.allNames, [
          'Chinese',
          'Original',
          'Alias',
          'English',
          'Other Chinese',
        ]);
        expect(bangumiInfoboxAliases(null), isEmpty);
        expect(bangumiInfoboxAliases({'key': '\u522b\u540d'}), isEmpty);
        expect(
          const BangumiSubject(
            id: 2,
            type: 2,
            name: ' ',
            nameCn: 'Name',
            aliases: ['Name', ' Alias ', ''],
          ).allNames,
          ['Name', 'Alias'],
        );
      },
    );

    test(
      'numerals and season syntax agree for Chinese, digits and Roman suffixes',
      () {
        for (var title in [
          'Anime \u7b2c\u4e8c\u5b63',
          'Anime \u7b2c2\u5b63',
          'Anime II',
          'Anime \u2161',
          'Anime Season 2',
          'Anime S2',
        ]) {
          expect(BangumiTitleMatch.season(title), 2, reason: title);
          expect(BangumiTitleMatch.normalize(title), 'animes2', reason: title);
        }
        expect(BangumiTitleMatch.season('Anime \u7b2c\u5341\u4e8c\u5b63'), 12);
        expect(BangumiTitleMatch.numerals('\u4e00\u767e\u96f6\u4e8c'), '102');
        for (var numeral in [
          'I',
          'II',
          'III',
          'IV',
          'V',
          'VI',
          'VII',
          'VIII',
          'IX',
          'X',
        ]) {
          expect(
            BangumiTitleMatch.numerals('Anime $numeral'),
            'Anime ${['I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X'].indexOf(numeral) + 1}',
          );
        }
        expect(BangumiTitleMatch.normalize('Re:Zero'), 'rezero');
        expect(BangumiTitleMatch.numerals('Vivy OVA MIX'), 'Vivy OVA MIX');
        expect(BangumiTitleMatch.numerals('Spy x Family'), 'Spy x Family');
        expect(
          BangumiTitleMatch.searchKeyword('Hunter X Hunter'),
          'Hunter X Hunter',
        );
        expect(BangumiTitleMatch.best(['Anime II'], ['Anime', 'Anime S2']), 1);
        expect(BangumiTitleMatch.best(['Anime II'], ['Anime II [Dub]']), 0);
      },
    );

    test(
      'numbering labels do not turn trailing title numbers into seasons',
      () {
        for (var title in [
          'Kaiju No. 8',
          'Kaiju no 8',
          'Series Nr. 2',
          'Series # 2',
          'Lupin III: Part 6',
          'Series Pt 2',
          'Series PT. 2',
          'Series Vol 3',
          'Vol. 3',
          'Series Volume 3',
          'Series Ep 2',
          'Series Ep. 2',
          'Series Episode 2 [Dub]',
        ]) {
          expect(BangumiTitleMatch.season(title), 1, reason: title);
        }
        expect(BangumiTitleMatch.normalize('Kaiju No. 8'), 'kaijuno8');
        expect(BangumiTitleMatch.normalize('Vol. 3'), 'vol3');
        expect(
          BangumiTitleMatch.match(
            ['怪獣8号', '怪兽8号', 'Kaiju No. 8'],
            '怪兽8号',
          ).kind,
          BangumiMatchKind.exact,
        );
        for (var title in ['Series 2', 'Series II [Dub]', 'Counterpart 2']) {
          expect(BangumiTitleMatch.season(title), 2, reason: title);
        }
        expect(BangumiTitleMatch.normalize('Series II [Dub]'), 'seriess2dub');
      },
    );

    test(
      'rank exact then contains with fewer extras then fuzzy at inclusive 80%',
      () {
        expect(BangumiTitleMatch.levenshteinRate('abcde', 'abcdx'), 80);
        expect(
          BangumiTitleMatch.match(['abcde'], 'abcdx').kind,
          BangumiMatchKind.fuzzy,
        );
        expect(
          BangumiTitleMatch.match(['abcde'], 'abcxx').kind,
          BangumiMatchKind.none,
        );
        expect(
          BangumiTitleMatch.best(
            ['abcde'],
            ['abcdx', 'abcde extended', 'abcde TV', 'abcde'],
          ),
          3,
        );
        expect(
          BangumiTitleMatch.best(
            ['abcde'],
            ['abcdx', 'abcde extended', 'abcde TV'],
          ),
          2,
        );
        expect(
          BangumiTitleMatch.best(['abcde'], ['abcd']),
          0,
        ); // exactly 80%, not reciprocal containment
        expect(BangumiTitleMatch.match(['abcdef'], 'abc').matches, isFalse);
        expect(
          BangumiTitleMatch.best(['abcde'], ['abcxx', 'unrelated']),
          isNull,
        );
        expect(BangumiTitleMatch.best(['  '], ['Anything']), isNull);
        expect(BangumiTitleMatch.best(['Original', 'Alias'], ['Alias']), 0);
        expect(
          BangumiTitleMatch.best(['Anime Season 2', 'Alias'], ['Alias']),
          isNull,
        );
        expect(
          BangumiTitleMatch.best(['Anime Season 2', 'Alias'], ['Alias II']),
          0,
        );
      },
    );

    test(
      'marker words are stripped only for search, not for title matching',
      () {
        expect(
          BangumiTitleMatch.searchKeyword(
            '\u5267\u573a\u7248 Anime OVA OAD \u603b\u96c6\u7bc7 \u7535\u5f71',
          ),
          'Anime',
        );
        expect(BangumiTitleMatch.normalize('Anime OVA'), 'animeova');
        expect(
          BangumiTitleMatch.normalize('Anime OVA', forSearch: true),
          'anime',
        );
        expect(
          BangumiTitleMatch.match(['Anime OVA'], 'Anime').matches,
          isFalse,
        );
        expect(
          BangumiTitleMatch.searchKeyword('[Anime] Season 2'),
          'Anime Season 2',
        );
        // Chinese numerals in names are searched as written; matching
        // still treats 第二季 and 第2季 alike.
        expect(
          BangumiTitleMatch.searchKeyword('弹珠汽水瓶里的千岁同学 第2部分'),
          '弹珠汽水瓶里的千岁同学 第2部分',
        );
        expect(BangumiTitleMatch.searchKeyword('一拳超人 第三季'), '一拳超人 第三季');
        expect(
          bangumiKeywordChain(['七大罪', '千歳くんはラムネ瓶のなか']),
          ['七大罪', '千歳くんはラムネ瓶のなか'],
        );
        expect(
          BangumiTitleMatch.match(['一拳超人 第三季'], '一拳超人 第3季').matches,
          isTrue,
        );
      },
    );

    test(
      'bounded keyword chain prioritizes remembered, primary then custom and aliases',
      () {
        expect(
          bangumiKeywordChain(
            ['Chinese', 'Japanese', 'Alias1', 'Alias2'],
            remembered: 'Alias2',
            customAliases: ['Custom'],
          ),
          ['Alias2', 'Chinese', 'Japanese', 'Custom'],
        );
        expect(
          bangumiKeywordChain(
            [' Chinese ', 'Chinese OVA', 'Alias'],
            remembered: 'Chinese',
            customAliases: ['Custom'],
          ),
          ['Chinese', 'Custom', 'Alias'],
        );
        expect(bangumiKeywordChain(['', 'OVA', 'Alias'], limit: 0), isEmpty);
        expect(bangumiKeywordChain(['', 'OVA', 'Alias']), ['Alias']);
      },
    );

    test(
      'episode fallback is lazy, skips failed alternatives and stops after success',
      () async {
        var calls = <String>[];
        String? switched;
        var result = await bangumiLoadEpisode(
          ['preferred', 'broken', 'working', 'unused'],
          (source) async {
            calls.add(source);
            if (source == 'preferred') throw const FormatException('missing');
            if (source == 'broken') throw StateError('network');
            return source;
          },
          missingEpisode: (e) => e is FormatException,
          onSwitch: (s) => switched = s,
        );
        expect(result, 'working');
        expect(calls, ['preferred', 'broken', 'working']);
        expect(switched, 'working');
        calls.clear();
        await expectLater(
          bangumiLoadEpisode(['preferred', 'unused'], (source) async {
            calls.add(source);
            throw StateError('not an episode error');
          }, missingEpisode: (e) => e is FormatException),
          throwsStateError,
        );
        expect(calls, ['preferred']);
        var original = const FormatException('missing');
        await expectLater(
          bangumiLoadEpisode(['preferred', 'alternative'], (source) async {
            if (source == 'preferred') throw original;
            throw StateError('broken');
          }, missingEpisode: (e) => e is FormatException),
          throwsA(same(original)),
        );
      },
    );

    test('sources that never answer end the fallback', () async {
      var calls = <String>[];
      var never = Completer<String>();
      var result = await bangumiLoadEpisode(
        ['preferred', 'hanging', 'working'],
        (source) {
          calls.add(source);
          if (source == 'preferred') throw const FormatException('missing');
          if (source == 'hanging') return never.future;
          return Future.value(source);
        },
        missingEpisode: (e) => e is FormatException,
        timeout: const Duration(milliseconds: 20),
      );
      expect(result, 'working');
      expect(calls, ['preferred', 'hanging', 'working']);
      calls.clear();
      await expectLater(
        bangumiLoadEpisode(['slow', 'hanging', 'unused'], (source) {
          calls.add(source);
          return never.future;
        }, missingEpisode: (e) => e is FormatException,
            timeout: const Duration(milliseconds: 20),
            budget: const Duration(milliseconds: 30)),
        throwsA(isA<TimeoutException>()),
      );
      expect(calls.take(2), ['slow', 'hanging']);
    });

    test('an episode no source has says when it is expected', () {
      var date = DateTime(2026, 12, 2);
      expect('${BangumiEpisodeNotOut(9, date)}', contains('2026-12-02'));
      expect('${BangumiEpisodeNotOut(9, null)}', contains('9'));
      expect(BangumiEpisodeNotOut(9, null), isA<BangumiEpisodeUnavailable>());
    });
  });

  group('Bangumi-first playback', () {
    test('normalizes punctuation, brackets and case', () {
      expect(BangumiTitleMatch.normalize(' [Anime] A - B！'), 'animeab');
      expect(BangumiTitleMatch.best(['A B'], ['A B extra', '[A-B]']), 1);
    });
    test(
      'detects Chinese and English seasons and rejects a different season',
      () {
        for (var title in [
          '作品第二季',
          'Series 2nd Season',
          'Series S2',
          'Series Season 2',
        ]) {
          expect(BangumiTitleMatch.season(title), 2);
        }
        expect(
          BangumiTitleMatch.best(['作品第二季', 'Series'], ['Series', '作品第二季']),
          1,
        );
        expect(BangumiTitleMatch.best(['作品第二季'], ['作品第一季']), isNull);
      },
    );
    test(
      'uses containment then similarity; unrelated titles have no match',
      () {
        expect(BangumiTitleMatch.best(['abcdef'], ['abxxef', 'abcdef TV']), 1);
        expect(BangumiTitleMatch.best(['abcdef'], ['abxxef']), isNull);
        expect(BangumiTitleMatch.best(['abcdef'], ['xyz']), isNull);
      },
    );
    test('maps ep before sort and positions restart within each line', () {
      const target = BangumiEpisode(id: 1, ep: 2, sort: 14);
      expect(
        bangumiSourceEpisode(target, [
          (title: 'EP14', position: 1),
          (title: 'EP2', position: 2),
        ]),
        1,
      );
      expect(
        bangumiSourceEpisode(target, [
          (title: 'PV', position: 1),
          (title: 'episode', position: 1),
          (title: 'episode', position: 2),
        ]),
        2,
      );
      expect(bangumiSourceEpisode(target, [(title: 'EP14', position: 1)]), 0);
      expect(
        bangumiSourceEpisode(target, [(title: 'EP1', position: 1)], offset: 1),
        0,
      );
      expect(
        bangumiSourceEpisode(target, [(title: 'SP2', position: 1)]),
        isNull,
      );
    });
    test('progress serialization is stable and tolerates malformed data', () {
      var progress = BangumiLocalProgress.fromJson({
        'episode': 2,
        'position': 40,
        'duration': 100,
        'watched': [2, 1, 2, -1, 'bad'],
      });
      expect(progress.toJson(), {
        'episode': 2,
        'position': 40,
        'duration': 100,
        'watched': [1, 2],
      });
      expect(progress.finished, isFalse);
      expect(BangumiLocalProgress.fromJson(null).episode, 0);
      expect(BangumiLocalProgress.fromJson({'position': -4}).position, 0);
      expect(
        const BangumiLocalProgress(position: 100, duration: 100).finished,
        isTrue,
      );
    });
  });

  group('episode numbers', () {
    int? of(String title, [int position = 7]) =>
        BangumiEpisodeNumber.of(title, position);

    test('numbers with units', () {
      expect(of('第12集'), 12);
      expect(of('第 3 话 新的旅程2'), 3);
      expect(of('第105話'), 105);
      expect(of('EP08'), 8);
      expect(of('Episode 4'), 4);
      expect(of('S2E03'), 3);
      expect(of('Vol.3 Ch.25'), 25);
      expect(of('第３集'), 3);
    });

    test('bare numbers', () {
      expect(of('01'), 1);
      expect(of('[12]'), 12);
      expect(of('12 1080P'), 12);
      expect(of('第二季 03'), 3);
      expect(of('第2季 05'), 5);
      expect(of('01v2'), 1);
      expect(of('01-02'), 2);
      expect(of('2024年 10'), 10);
    });

    test('titles without a number use the position', () {
      expect(of('正片'), 7);
      expect(of('HD中字'), 7);
      expect(of(''), 7);
      expect(of('第十二集'), 7);
    });

    test('extras, volumes and decimals are not counted', () {
      expect(of('PV'), isNull);
      expect(of('SP1'), isNull);
      expect(of('OVA 2'), isNull);
      expect(of('第12集 预告'), isNull);
      expect(of('番外篇'), isNull);
      expect(of('第3卷'), isNull);
      expect(of('Vol.2'), isNull);
      expect(of('12.5'), isNull);
      expect(of('第12.5集'), isNull);
    });

    test('words that only contain extras are not extras', () {
      expect(of('SPY×FAMILY 第3集'), 3);
      expect(of('Opening Night 2'), 2);
    });
  });

  test('episodes match by their number in the subject, then the series', () {
    var episodes = [
      ..._season(12, firstSort: 26),
      const BangumiEpisode(id: 1, type: 1, ep: 1, sort: 1),
    ];
    expect(BangumiEpisodeNumber.match(episodes, 1)?.id, 101);
    expect(BangumiEpisodeNumber.match(episodes, 26)?.id, 101);
    expect(BangumiEpisodeNumber.match(episodes, 37)?.id, 112);
    expect(BangumiEpisodeNumber.match(episodes, 13), isNull);
  });

  group('episode mapping', () {
    const binding = BangumiBinding(
      subjectId: 1,
      type: BangumiSubjectType.anime,
      name: 'a',
    );

    for (var offset in [-12, 0, 1]) {
      test('maps source numbers and titles with offset $offset', () {
        var linked = binding.copyWith(offset: offset);
        expect(linked.subjectNumber(14), 14 + offset);
        expect(linked.subjectNumberOf('EP14', 2), 14 + offset);
        expect(linked.subjectNumberOf('The beginning', 14), 14 + offset);
        expect(linked.subjectNumberOf('SP1', 14), isNull);
        expect(linked.subjectNumberOf('EP12.5', 14), isNull);
        expect(linked.subjectNumber(1), 1 + offset);
        expect(linked.subjectNumberOf('EP1', 1), 1 + offset);
        expect(linked.offsetFor(1), offset);
        expect(linked.offsetFor(2), 0);
      });

      test('round trips source rows with offset $offset', () {
        var linked = binding.copyWith(offset: offset);
        var rows = [
          (title: 'EP13', position: 1),
          (title: 'EP14', position: 2),
          (title: 'The ending', position: 15),
        ];
        for (var i = 0; i < rows.length; i++) {
          var number = linked.subjectNumberOf(rows[i].title, rows[i].position)!;
          expect(
            bangumiSourceEpisode(
              BangumiEpisode(id: 100 + i, ep: number, sort: number.toDouble()),
              rows,
              offset: linked.offsetFor(binding.subjectId),
            ),
            i,
          );
        }
      });
    }

    test('keeps the binding and offset only for the same subject', () {
      const subject = BangumiSubject(
        id: 1,
        type: BangumiSubjectType.anime,
        name: 'updated',
        nameCn: 'translated',
        image: 'cover',
      );
      var linked = binding.copyWith(offset: -12);
      expect(BangumiBinding.forSubject(linked, subject), same(linked));
      for (var existing in [null, linked.copyWith(offset: 1)]) {
        const other = BangumiSubject(
          id: 2,
          type: BangumiSubjectType.book,
          name: 'b',
          nameCn: 'translated b',
          image: 'other cover',
        );
        var fresh = BangumiBinding.forSubject(existing, other);
        expect(fresh, isNot(same(existing)));
        expect(fresh.subjectId, other.id);
        expect(fresh.type, other.type);
        expect(fresh.name, other.name);
        expect(fresh.nameCn, other.nameCn);
        expect(fresh.image, other.image);
        expect(fresh.offset, 0);
      }
    });
  });

  group('json', () {
    test(
      'subject tags preserve names and counts without limiting API data',
      () {
        var subject = BangumiSubject.fromJson({
          'id': 42,
          'tags': [
            {'name': ' TV ', 'count': 120},
            {'name': 'Fantasy', 'count': 30},
            for (var i = 0; i < 12; i++) {'name': 'tag$i', 'count': i},
          ],
        })!;
        expect(subject.tags.length, 14);
        expect(subject.tags.first.name, 'TV');
        expect(subject.tags.first.count, 120);
        expect(subject.tags[1].name, 'Fantasy');
        expect(subject.tags[1].count, 30);
        expect(const BangumiSubject(id: 1, type: 2, name: 'a').tags, isEmpty);
        expect(BangumiSubject.fromJson({'id': 1})!.tags, isEmpty);
        expect(
          BangumiSubject.fromJson({'id': 1, 'tags': 'bad'})!.tags,
          isEmpty,
        );
      },
    );

    test(
      'tag parsing ignores invalid names and tolerates malformed counts',
      () {
        var subject = BangumiSubject.fromJson({
          'id': 42,
          'tags': [
            null,
            'bad',
            {},
            {'name': 42},
            {'name': '  '},
            {'name': 'missing'},
            {'name': 'negative', 'count': -3},
            {'name': 'string', 'count': '5'},
            {'name': 'fraction', 'count': 3.9},
            {'name': 'infinite', 'count': double.infinity},
            {'name': 'nan', 'count': double.nan},
          ],
        })!;
        expect(subject.tags.map((tag) => tag.name), [
          'missing',
          'negative',
          'string',
          'fraction',
          'infinite',
          'nan',
        ]);
        expect(subject.tags.map((tag) => tag.count), [0, 0, 0, 3, 0, 0]);
        expect(BangumiTag.fromJson(null), isNull);
        expect(BangumiTag.fromJson({'name': ''}), isNull);
      },
    );

    test('comments include the user, collection status, rating and time', () {
      var comment = BangumiComment.fromJson({
        'id': 54667778,
        'user': {
          'username': 'myccyycy',
          'nickname': 'Dimpurr',
          'avatar': {'small': 'http://lain.bgm.tv/avatar.jpg'},
        },
        'type': 4,
        'rate': 6,
        'comment': '短评',
        'updatedAt': 1792953876,
      })!;
      expect(comment.id, 54667778);
      expect(comment.user.displayName, 'Dimpurr');
      expect(comment.user.avatar, 'https://lain.bgm.tv/avatar.jpg');
      expect(comment.type, BangumiCollectionType.onHold);
      expect(comment.rate, 6);
      expect(comment.comment, '短评');
      expect(
        comment.time,
        DateTime.fromMillisecondsSinceEpoch(1792953876000, isUtc: true),
      );
    });

    test('comments tolerate missing or malformed optional fields', () {
      var comment = BangumiComment.fromJson({
        'id': 1,
        'user': {
          'username': 'user',
          'avatar': {'medium': '//lain.bgm.tv/avatar.jpg'},
        },
        'type': null,
        'rate': 'bad',
        'comment': 42,
        'updatedAt': 'bad',
      })!;
      expect(comment.user.displayName, 'user');
      expect(comment.user.avatar, 'https://lain.bgm.tv/avatar.jpg');
      expect(comment.type, 0);
      expect(comment.rate, 0);
      expect(comment.comment, '');
      expect(comment.time, isNull);
      expect(BangumiComment.fromJson({'id': 2})!.user.avatar, '');
      expect(
        BangumiComment.fromJson({'id': 2, 'updatedAt': 1e20})!.time,
        isNull,
      );
      expect(BangumiComment.fromJson({'id': 'bad'}), isNull);
      expect(BangumiComment.fromJson(null), isNull);
    });

    test('Bangumi covers replace only empty or failed source covers', () {
      const binding = BangumiBinding(
        subjectId: 1,
        type: BangumiSubjectType.anime,
        name: 'a',
        image: 'https://lain.bgm.tv/cover.jpg',
      );
      expect(binding.coverFor('source.jpg'), 'source.jpg');
      expect(binding.coverFor(''), binding.image);
      expect(binding.coverFor('source.jpg', sourceFailed: true), binding.image);
      const noCover = BangumiBinding(subjectId: 2, type: 1, name: 'b');
      expect(noCover.coverFor(''), '');
      expect(noCover.coverFor('source.jpg', sourceFailed: true), 'source.jpg');
    });

    test('subjects of the v0 API', () {
      var subject = BangumiSubject.fromJson({
        'id': 411427,
        'type': 2,
        'name': 'SPY×FAMILY Season 2',
        'name_cn': '间谍过家家 第二季',
        'date': '2023-10-07',
        'platform': 'TV',
        'images': {'common': 'https://lain.bgm.tv/r/400/pic/cover/l/x.jpg'},
        'rating': {'rank': 1234, 'score': 7.6},
        'eps': 12,
      })!;
      expect(subject.displayName, '间谍过家家 第二季');
      expect(subject.score, 7.6);
      expect(subject.rank, 1234);
      expect(subject.eps, 12);
      expect(subject.date, '2023-10-07');
      expect(subject.image, 'https://lain.bgm.tv/r/400/pic/cover/l/x.jpg');
    });

    test('subjects of the calendar', () {
      var subject = BangumiSubject.fromJson({
        'id': 418229,
        'type': 2,
        'name': '魔法少女育成計画 restart',
        'name_cn': '',
        'air_date': '2026-10-05',
        'rating': {'total': 135, 'score': 6.2},
        'rank': 5694,
        'images': {'common': 'http://lain.bgm.tv/pic/cover/c/52/fe/x.jpg'},
      })!;
      expect(subject.displayName, '魔法少女育成計画 restart');
      expect(subject.rank, 5694);
      expect(subject.date, '2026-10-05');
      expect(subject.image, 'https://lain.bgm.tv/pic/cover/c/52/fe/x.jpg');
    });

    test('episodes without a number', () {
      var episode = BangumiEpisode.fromJson({
        'id': 8,
        'type': 0,
        'ep': 0,
        'sort': 6,
      })!;
      expect(episode.ep, isNull);
      expect(episode.number, 6);
    });

    test('bindings', () {
      var binding = BangumiBinding.fromJson(
        jsonDecode(
          jsonEncode(
            const BangumiBinding(
              subjectId: 1,
              type: BangumiSubjectType.book,
              name: 'a',
              offset: -2,
            ).toJson(),
          ),
        ),
      )!;
      expect(binding.subjectId, 1);
      expect(binding.isBook, isTrue);
      expect(binding.offset, -2);
      expect(BangumiBinding.fromJson({'name': 'a'}), isNull);
    });
  });

  group('api', () {
    test('configured bases retain proxy paths and search paging', () async {
      var oldBase = appdata.settings['bangumiApiBase'];
      var oldNext = appdata.settings['bangumiNextApiBase'];
      addTearDown(() {
        appdata.settings['bangumiApiBase'] = oldBase;
        appdata.settings['bangumiNextApiBase'] = oldNext;
      });
      appdata.settings['bangumiApiBase'] = 'https://mirror.example/api/';
      appdata.settings['bangumiNextApiBase'] = 'https://mirror.example/next/';
      var adapter = _Adapter((_) => (200, {'data': [], 'total': 0}));
      var api = _api(adapter);
      await api.search('anime', BangumiSubjectType.anime, offset: 20);
      expect(adapter.requests.last.uri.path, '/api/v0/search/subjects');
      expect(adapter.requests.last.uri.queryParameters['offset'], '20');
      expect(adapter.requests.last.headers['User-Agent'], BangumiApi.userAgent);
      await api.comments(42);
      expect(adapter.requests.last.uri.path, '/next/p1/subjects/42/comments');
      await api.episodeComments(123);
      expect(adapter.requests.last.uri.path, '/next/p1/episodes/123/comments');
    });

    test('connection failures suggest proxy and API settings', () async {
      var adapter = _Adapter(
        (options) => throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionTimeout,
        ),
      );
      await expectLater(
        _api(adapter).calendar(),
        throwsA(
          isA<BangumiException>()
              .having((e) => e.statusCode, 'no response', isNull)
              .having(
                (e) => e.message,
                'actionable message',
                contains('Bangumi'),
              ),
        ),
      );
    });

    test('loads public episode comments from the next API', () async {
      var adapter = _Adapter((o) => (200, [
        {'id': 2, 'content': 'Later'},
        {'id': 1, 'content': 'First', 'replies': [
          {'id': 3, 'content': 'Reply'},
        ]},
      ]));
      var comments = await _api(adapter).episodeComments(123);
      expect(comments.map((c) => c.id), [1, 2]);
      expect(comments.first.replies.single.content, 'Reply');
      var request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.uri.host, 'next.bgm.tv');
      expect(request.uri.path, '/p1/episodes/123/comments');
      expect(request.headers.containsKey('Authorization'), isFalse);
      var failed = _Adapter((o) => (503, {'title': 'Unavailable'}));
      expect(() => _api(failed).episodeComments(123),
          throwsA(isA<BangumiException>()));
    });

    test('existing subject short review only updates comment text', () async {
      final adapter = _Adapter((_) => (204, null));
      final api = _api(adapter, token: 'personal-token');
      await api.saveSubjectReview(42, 'Review',
        initialCollectionType: BangumiCollectionType.doing,
      );
      final request = adapter.requests.single;
      expect(request.uri.path, '/v0/users/-/collections/42');
      expect(request.method, 'PATCH');
      expect(request.data, {'comment': 'Review'});
      expect(request.headers['Authorization'], 'Bearer personal-token');
      expect(request.extra['maskDataInLog'], isTrue);
    });

    test('clears the short review or changes its status independently', () async {
      final adapter = _Adapter((_) => (204, null));
      final api = _api(adapter, token: 'personal-token');
      await api.saveSubjectReview(42, '');
      await api.saveSubjectReview(42, null, type: BangumiCollectionType.done);
      expect(adapter.requests.map((request) => request.method), ['PATCH', 'PATCH']);
      expect(adapter.requests.map((request) => request.data), [
        {'comment': ''},
        {'type': BangumiCollectionType.done},
      ]);
    });

    test('deletes an episode comment by ID on official Bangumi', () async {
      final oldNext = appdata.settings['bangumiNextApiBase'];
      addTearDown(() => appdata.settings['bangumiNextApiBase'] = oldNext);
      appdata.settings['bangumiNextApiBase'] = 'https://mirror.example/';
      final adapter = _Adapter((_) => (200, {}));
      await _api(adapter, token: 'personal-token').deleteEpisodeComment(12);
      final request = adapter.requests.single;
      expect(request.method, 'DELETE');
      expect(request.uri.toString(), 'https://next.bgm.tv/p1/episodes/-/comments/12');
      expect(request.headers['Authorization'], 'Bearer personal-token');
      expect(request.followRedirects, isFalse);
    });

    test('updates or clears a subject rating without changing its review', () async {
      final adapter = _Adapter((_) => (204, null));
      final api = _api(adapter, token: 'personal-token');
      await api.saveSubjectReview(42, null, rate: 8);
      await api.saveSubjectReview(42, null, rate: 0);
      expect(adapter.requests.map((request) => request.method), ['PATCH', 'PATCH']);
      expect(adapter.requests.map((request) => request.data), [
        {'rate': 8},
        {'rate': 0},
      ]);
    });

    test('first subject short review only creates with a selected status', () async {
      final adapter = _Adapter((request) =>
          request.method == 'PATCH' ? (404, {'title': 'subject not collected'}) : (204, null));
      final api = _api(adapter, token: 'personal-token');
      await expectLater(
        api.saveSubjectReview(42, 'Review'),
        throwsA(isA<BangumiException>().having((e) => e.statusCode, 'status', 404)),
      );
      expect(adapter.requests.single.method, 'PATCH');
      adapter.requests.clear();
      await api.saveSubjectReview(42, 'Review',
        initialCollectionType: BangumiCollectionType.doing,
      );
      expect(adapter.requests.map((r) => r.method), ['PATCH', 'POST']);
      expect(adapter.requests.last.data, {
        'type': BangumiCollectionType.doing, 'comment': 'Review',
      });
    });

    test('creates a collection for a first rating without a review', () async {
      final adapter = _Adapter((request) => request.method == 'PATCH'
          ? (404, {'title': 'subject not collected'})
          : (204, null));
      final api = _api(adapter, token: 'personal-token');
      await api.saveSubjectReview(42, null,
        rate: 7,
        initialCollectionType: BangumiCollectionType.doing,
      );
      expect(adapter.requests.map((request) => request.method), ['PATCH', 'POST']);
      expect(adapter.requests.last.data, {
        'type': BangumiCollectionType.doing,
        'rate': 7,
      });
    });

    test('posts the comment and verification only to official Bangumi', () async {
      final oldNext = appdata.settings['bangumiNextApiBase'];
      addTearDown(() => appdata.settings['bangumiNextApiBase'] = oldNext);
      appdata.settings['bangumiNextApiBase'] = 'https://mirror.example/';
      final adapter = _Adapter((_) => (200, {'id': 9}));
      await _api(adapter, token: 'personal-token').postEpisodeComment(
        123, content: 'My comment', turnstileToken: 'verified',
      );
      final request = adapter.requests.single;
      expect(request.uri.toString(), 'https://next.bgm.tv/p1/episodes/123/comments');
      expect(request.method, 'POST');
      expect(request.data, {'content': 'My comment', 'turnstileToken': 'verified'});
      expect(request.headers['Authorization'], 'Bearer personal-token');
      expect(request.extra['maskDataInLog'], isTrue);
      expect(request.followRedirects, isFalse);
    });

    test('posts an episode reply with the parent comment ID', () async {
      final adapter = _Adapter((_) => (200, {'id': 9}));
      final api = _api(adapter, token: 'personal-token');
      await api.postEpisodeComment(
        123,
        content: 'My reply',
        turnstileToken: 'verified',
        replyTo: 456,
      );
      final request = adapter.requests.single;
      expect(request.uri.toString(), 'https://next.bgm.tv/p1/episodes/123/comments');
      expect(request.method, 'POST');
      expect(request.data, {
        'content': 'My reply',
        'turnstileToken': 'verified',
        'replyTo': 456,
      });
      expect(request.extra['maskDataInLog'], isTrue);
    });

    test('posting preserves missing scope and requires a confirmed ID', () async {
      final adapter = _Adapter((request) => request.uri.path.contains('/123/')
          ? (403, {'code': 'MISSING_SCOPE'})
          : (200, {'message': 'Unexpected response'}));
      final api = _api(adapter);
      await expectLater(
        api.postEpisodeComment(123, content: 'Text', turnstileToken: 'verified'),
        throwsA(isA<BangumiException>()
            .having((e) => e.code, 'code', 'MISSING_SCOPE')),
      );
      await expectLater(
        api.postEpisodeComment(124, content: 'Text', turnstileToken: 'verified'),
        throwsA(isA<BangumiException>()),
      );
    });

    test('loads public comments with paging and no token', () async {
      var adapter = _Adapter(
        (o) => (
          200,
          {
            'data': [
              {'id': 1, 'comment': 'a'},
              {'id': 2, 'comment': 'b'},
              'broken',
            ],
            'total': 1638,
          },
        ),
      );
      var api = _api(adapter);
      var page = await api.comments(411427);
      expect(page.data.map((c) => c.id), [1, 2]);
      expect(page.total, 1638);
      expect(page.count, 3);
      var request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.uri.scheme, 'https');
      expect(request.uri.host, 'next.bgm.tv');
      expect(request.uri.path, '/p1/subjects/411427/comments');
      expect(request.uri.queryParameters, {'limit': '20', 'offset': '0'});
      expect(request.headers.containsKey('Authorization'), isFalse);
      expect(request.headers['User-Agent'], BangumiApi.userAgent);
      expect(request.headers['cache-time'], 'no');
      await api.comments(411427, offset: 40, limit: 10);
      expect(adapter.requests.last.uri.queryParameters, {
        'limit': '10',
        'offset': '40',
      });
    });

    test('comments handle empty pages and request errors', () async {
      var adapter = _Adapter((o) => (200, {'data': [], 'total': 0}));
      var page = await _api(adapter).comments(1);
      expect(page.data, isEmpty);
      expect(page.total, 0);
      expect(page.count, 0);
      var failed = _Adapter((o) => (503, {'title': 'Unavailable'}));
      expect(() => _api(failed).comments(1), throwsA(isA<BangumiException>()));
    });

    test('searches subjects of a type with the token', () async {
      var adapter = _Adapter(
        (o) => (
          200,
          {
            'data': [
              {'id': 1, 'type': 2, 'name': 'a'},
              'broken',
            ],
          },
        ),
      );
      var results = await _api(adapter, token: 'secret').search('a', 2);
      expect(results.map((e) => e.id), [1]);
      var request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.uri.path, '/v0/search/subjects');
      expect((request.data as Map)['filter'], {
        'type': [2],
      });
      expect(request.headers['Authorization'], 'Bearer secret');
      expect(request.headers['User-Agent'], BangumiApi.userAgent);
    });

    test('a subject not in the collection is null', () async {
      var adapter = _Adapter((o) => (404, {'title': 'Not Found'}));
      expect(await _api(adapter).collection('user', 1), isNull);
    });

    test('errors carry the message of Bangumi', () async {
      var adapter = _Adapter(
        (o) => (400, {'title': 'Bad Request', 'description': 'x'}),
      );
      expect(
        () => _api(adapter).updateCollection(1, type: 3),
        throwsA(
          isA<BangumiException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having((e) => e.message, 'message', 'Bangumi: Bad Request'),
        ),
      );
    });

    test('only the given fields of a collection change', () async {
      var adapter = _Adapter((o) => (204, null));
      await _api(adapter).updateCollection(1, epStatus: 5);
      expect(adapter.requests.single.method, 'PATCH');
      expect(adapter.requests.single.data, {'ep_status': 5});
      // Only POST creates a collection, which needs a type.
      await _api(adapter).updateCollection(1, type: 3, epStatus: 5);
      expect(adapter.requests.last.method, 'POST');
      expect(adapter.requests.last.data, {'type': 3, 'ep_status': 5});
    });

    test('loads every page of episodes', () async {
      var adapter = _Adapter((o) {
        var offset = o.queryParameters['offset'] as int;
        var count = offset == 0 ? 200 : 50;
        return (
          200,
          {
            'total': 250,
            'data': [
              for (var i = 0; i < count; i++)
                {'id': offset + i, 'type': 0, 'ep': offset + i + 1, 'sort': 1},
            ],
          },
        );
      });
      var episodes = await _api(adapter).episodes(1);
      expect(episodes.length, 250);
      expect(adapter.requests.length, 2);
      expect(adapter.requests.first.queryParameters['type'], 0);
    });

    test('the calendar is by weekday', () async {
      var adapter = _Adapter(
        (o) => (
          200,
          [
            {
              'weekday': {'id': 7},
              'items': [
                {'id': 1, 'type': 2, 'name': 'a'},
              ],
            },
            {
              'weekday': {'id': 1},
              'items': [
                {'id': 2, 'type': 2, 'name': 'b'},
                {'id': 3, 'type': 2, 'name': 'c'},
              ],
            },
          ],
        ),
      );
      var days = await _api(adapter).calendar();
      expect(days.length, 7);
      expect(days[0].map((e) => e.id), [2, 3]);
      expect(days[6].map((e) => e.id), [1]);
      expect(days[3], isEmpty);
    });
  });

  group('onFinished results', () {
    const anime = BangumiBinding(
      subjectId: 1, type: BangumiSubjectType.anime, name: 'a');
    const book = BangumiBinding(
      subjectId: 2, type: BangumiSubjectType.book, name: 'b');

    test('returns marked anime and deduplicates by subject and number', () async {
      var api = _FakeApi(_season(3));
      var manager = _TestManager(BangumiProgress(api, 'user'), anime);
      var result = await manager.finish(number: 2);
      expect(result, isA<BangumiSyncMarked>()
          .having((r) => r.number, 'number', 2)
          .having((r) => r.isBook, 'isBook', isFalse));
      var count = api.calls.length;
      expect(await manager.finish(number: 2), isA<BangumiSyncSkipped>());
      expect(api.calls.length, count);
      expect(await manager.onFinished(
        sourceKey: 'other', id: 'other', title: '', position: 2),
        isA<BangumiSyncSkipped>());
      expect(api.calls.length, count);
    });

    test('returns marked chapters and keeps already-read chapters deduped', () async {
      var api = _FakeApi([]);
      var manager = _TestManager(BangumiProgress(api, 'user'), book);
      expect(await manager.finish(number: 5), isA<BangumiSyncMarked>()
          .having((r) => r.number, 'number', 5)
          .having((r) => r.isBook, 'isBook', isTrue));
      expect(await manager.finish(number: 3), isA<BangumiSyncSkipped>());
      api.collected = const BangumiCollection(type: 3, epStatus: 0);
      expect(await manager.finish(number: 3), isA<BangumiSyncSkipped>());
      expect(api.calls, ['collection type=3 ep=5']);
    });

    test('returns skipped before progress for disabled, unlinked or invalid', () async {
      var api = _FakeApi(_season(3));
      var manager = _TestManager(BangumiProgress(api, 'user'), anime);
      manager.enabled = false;
      expect(await manager.finish(), isA<BangumiSyncSkipped>());
      manager.enabled = true;
      manager.loggedIn = false;
      expect(await manager.finish(), isA<BangumiSyncSkipped>());
      manager.loggedIn = true;
      manager.binding = null;
      expect(await manager.finish(), isA<BangumiSyncSkipped>());
      manager.binding = anime;
      expect(await manager.finish(number: 0), isA<BangumiSyncSkipped>());
      expect(api.calls, isEmpty);
    });

    test('nothing to mark on anime can be retried when an episode appears', () async {
      var api = _FakeApi(_season(3));
      var manager = _TestManager(BangumiProgress(api, 'user'), anime);
      expect(await manager.finish(number: 4), isA<BangumiSyncSkipped>());
      api.episodeList.add(const BangumiEpisode(id: 104, ep: 4, sort: 4));
      expect(await manager.finish(number: 4), isA<BangumiSyncMarked>());
    });

    test('returns the failure and removes dedupe so it can be retried', () async {
      var error = StateError('offline');
      var api = _FakeApi(_season(3))..failure = error;
      var manager = _TestManager(BangumiProgress(api, 'user'), anime);
      expect(await manager.finish(), isA<BangumiSyncFailed>()
          .having((r) => r.error, 'error', same(error)));
      api.failure = null;
      expect(await manager.finish(), isA<BangumiSyncMarked>());
    });
  });

  group('progress', () {
    const anime = BangumiBinding(
      subjectId: 1,
      type: BangumiSubjectType.anime,
      name: 'a',
    );
    const book = BangumiBinding(
      subjectId: 2,
      type: BangumiSubjectType.book,
      name: 'b',
    );

    test('watching an episode starts watching the anime', () async {
      var api = _FakeApi(_season(3));
      var progress = BangumiProgress(api, 'user');
      expect(await progress.markFinished(anime, 2), 2);
      expect(api.calls, [
        'episodes',
        'collection type=3 ep=null',
        'episodes [102]=2',
      ]);
    });

    test('an anime being watched stays as it is', () async {
      var api = _FakeApi(_season(3))
        ..collected = const BangumiCollection(type: 3);
      await BangumiProgress(api, 'user').markFinished(anime, 1);
      expect(api.calls, ['episodes', 'episodes [101]=2']);
    });

    test('uses the Bangumi number even with a source offset', () async {
      var api = _FakeApi(_season(12, firstSort: 13))
        ..collected = const BangumiCollection(type: 3);
      var progress = BangumiProgress(api, 'user');
      expect(await progress.markFinished(anime.copyWith(offset: -12), 2), 2);
      expect(api.calls.last, 'episodes [102]=2');
      expect(await progress.markFinished(anime, 40), isNull);
    });

    test('maps the title once before marking the episode', () async {
      var api = _FakeApi(_season(12, firstSort: 13))
        ..collected = const BangumiCollection(type: 3);
      var progress = BangumiProgress(api, 'user');
      var binding = anime.copyWith(offset: -12);
      var number = binding.subjectNumberOf('EP14', 2);
      expect(number, 2);
      expect(await progress.markFinished(binding, number!), 2);
      expect(api.calls, ['episodes', 'episodes [102]=2']);
    });

    test('ignores nonpositive Bangumi numbers before loading progress', () async {
      var api = _FakeApi(_season(3));
      var progress = BangumiProgress(api, 'user');
      var binding = anime.copyWith(offset: 12);
      expect(await progress.markFinished(binding, 0), isNull);
      expect(await progress.markFinished(binding, -1), isNull);
      expect(api.calls, isEmpty);
    });

    test('the anime is watched once every episode is', () async {
      var api = _FakeApi(_season(2))
        ..collected = const BangumiCollection(type: 3);
      var progress = BangumiProgress(api, 'user');
      await progress.markFinished(anime, 2);
      expect(api.collected!.type, BangumiCollectionType.doing);
      await progress.markFinished(anime, 1);
      expect(api.collected!.type, BangumiCollectionType.doing);
      await progress.markFinished(anime, 2);
      expect(api.collected!.type, BangumiCollectionType.done);
      // The episodes are loaded once.
      expect(api.calls.where((c) => c == 'episodes').length, 1);
    });

    test('chapters of a book only move forward', () async {
      var api = _FakeApi([]);
      var progress = BangumiProgress(api, 'user');
      expect(await progress.markFinished(book, 5), 5);
      expect(api.calls.last, 'collection type=3 ep=5');
      expect(await progress.markFinished(book, 3), isNull);
      expect(await progress.markFinished(book, 6), 6);
      expect(api.calls.last, 'collection type=null ep=6');
    });

    test('progress set by hand marks and clears episodes', () async {
      var api = _FakeApi(_season(4))
        ..collected = const BangumiCollection(type: 3)
        ..statuses.addAll({101: 2, 104: 2});
      await BangumiProgress(api, 'user').setProgress(anime, 2);
      expect(api.calls.sublist(1), ['episodes [102]=2', 'episodes [104]=0']);
    });

    test('a book set by hand can go back', () async {
      var api = _FakeApi([])
        ..collected = const BangumiCollection(type: 3, epStatus: 9);
      await BangumiProgress(api, 'user').setProgress(book, 4);
      expect(api.calls, ['collection type=null ep=4']);
    });
  });
}
