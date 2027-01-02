import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/bangumi/bangumi.dart';
import 'package:venera/foundation/bangumi/bangumi_match_cache.dart';
import 'package:venera/foundation/bangumi/playback_context.dart';
import 'package:venera/foundation/bangumi/subject_source_matcher.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/foundation/video/video_episode.dart';
import 'package:venera/foundation/video/watch_progress.dart';
import 'package:venera/network/bangumi_ech.dart';
import 'package:venera/pages/bangumi/bangumi_play.dart';
import 'package:venera/utils/translations.dart';

class _MemoryMetaStorage implements BangumiMetaStorage {
  final data = <String, String>{};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value, Duration retain) async {
    data[key] = value;
  }
}

class _FakeSearch implements SubjectSourceSearch {
  Future<({Res<List<Comic>> res, bool onlyWithoutChineseSubtitles})> Function(
    ComicSource source,
    String query,
  )? onPage;
  bool clearCalled = false;

  @override
  void clearSearchCache(ComicSource source) {
    clearCalled = true;
  }

  @override
  Future<Comic?> exact(
    ComicSource source,
    int subjectId,
    List<String> keywords,
  ) async => null;

  @override
  void forgetEpisodes(ComicSource source, String id) {}

  @override
  bool isRss(ComicSource source) => false;

  @override
  Future<({Res<List<Comic>> res, bool onlyWithoutChineseSubtitles})> page(
    ComicSource source,
    String query, {
    List<String>? options,
  }) {
    if (onPage != null) return onPage!(source, query);
    return Future.value((
      res: const Res<List<Comic>>([]),
      onlyWithoutChineseSubtitles: false,
    ));
  }

  @override
  Future<List<Comic>> rssMerged(
    ComicSource source,
    List<String> keywords,
    List<String> names,
    void Function(bool only) onFiltered,
  ) async => const [];

  @override
  bool supportsSubject(ComicSource source) => false;
}

class _FakeMemory implements SubjectSourceMemory {
  BangumiSourceChoice? choice;
  BangumiManualChoice? manual;
  final bindings = <String, BangumiBinding>{};
  final keywords = <String, String>{};

  @override
  void bind(String sourceKey, String id, BangumiBinding binding) {
    bindings['$sourceKey:$id'] = binding;
  }

  @override
  BangumiBinding? bindingOf(String sourceKey, String id) =>
      bindings['$sourceKey:$id'];

  @override
  void chooseSource(int subjectId, String sourceKey, String id) {
    choice = (sourceKey: sourceKey, id: id);
  }

  @override
  List<String> customAliases(int subjectId) => const [];

  @override
  BangumiManualChoice? manualSourceChoice(int subjectId, String sourceKey) =>
      manual;

  @override
  void rememberKeyword(int subjectId, String sourceKey, String keyword) {
    keywords['$subjectId@$sourceKey'] = keyword;
  }

  @override
  void rememberSourceResult(int subjectId, Comic comic) {}

  @override
  BangumiSourceChoice? sourceChoice(int subjectId) => choice;

  @override
  String? sourceKeyword(int subjectId, String sourceKey) =>
      keywords['$subjectId@$sourceKey'];
}

class _Details with HistoryMixin {
  _Details({this.id = 'src-video'});

  @override
  final String id;
  @override
  String get title => 'Video';
  @override
  String? get subTitle => null;
  @override
  String get cover => '';
  @override
  ComicType get historyType => ComicType.fromKey('src');
}

class _MapStore implements WatchHistoryStore {
  final saved = <(String, int), History>{};
  final removed = <(String, int)>[];

  @override
  History? find(String id, ComicType type) => saved[(id, type.value)];

  @override
  void add(History history, {bool notifyLater = false}) {
    saved[(history.id, history.type.value)] = history;
  }

  @override
  void addAsync(History history) => add(history);

  @override
  void remove(String id, ComicType type) {
    removed.add((id, type.value));
    saved.remove((id, type.value));
  }
}

ComicSource _videoSource(String key) => ComicSource(
  key,
  key,
  null,
  null,
  null,
  null,
  const [],
  SearchPageData(null, (q, p, o) async => const Res([]), null),
  null,
  null,
  null,
  null,
  null,
  null,
  '',
  '',
  '',
  null,
  null,
  null,
  null,
  null,
  null,
  null,
  null,
  null,
  null,
  null,
  null,
  false,
  false,
  null,
  null,
  SourceMediaType.video,
);

const _sampleSubject = BangumiSubject(
  id: 554779,
  type: BangumiSubjectType.anime,
  name: 'Sample Original',
  nameCn: '示例番剧',
  image: 'https://img.example/cover.jpg',
  score: 8.2,
  rank: 120,
  eps: 12,
  volumes: 0,
  date: '2026-10-01',
  summary: 'Summary text',
  platform: 'TV',
  tags: [BangumiTag(name: '奇幻', count: 42)],
  aliases: ['Sample Alias'],
);

const _sampleEpisodes = [
  BangumiEpisode(id: 1001, ep: 1, sort: 1, name: 'Ep 1', nameCn: '第一话'),
  BangumiEpisode(id: 1002, ep: 2, sort: 2, name: 'Ep 2', nameCn: '第二话'),
];

void main() {
  test('BangumiSubject toJson/fromJson round-trips all metadata fields', () {
    final json = _sampleSubject.toJson();
    final decoded = BangumiSubject.fromJson(jsonDecode(jsonEncode(json)));
    expect(decoded, isNotNull);
    expect(decoded!.id, _sampleSubject.id);
    expect(decoded.type, _sampleSubject.type);
    expect(decoded.name, _sampleSubject.name);
    expect(decoded.nameCn, _sampleSubject.nameCn);
    expect(decoded.image, _sampleSubject.image);
    expect(decoded.score, _sampleSubject.score);
    expect(decoded.rank, _sampleSubject.rank);
    expect(decoded.eps, _sampleSubject.eps);
    expect(decoded.date, _sampleSubject.date);
    expect(decoded.summary, _sampleSubject.summary);
    expect(decoded.platform, _sampleSubject.platform);
    expect(decoded.tags.single.name, '奇幻');
    expect(decoded.tags.single.count, 42);
    expect(decoded.aliases, ['Sample Alias']);
  });

  group('BangumiMetaCache', () {
    late DateTime clock;
    late _MemoryMetaStorage storage;
    late BangumiMetaCache cache;

    setUp(() {
      clock = DateTime.utc(2026, 12, 25, 12);
      storage = _MemoryMetaStorage();
      cache = BangumiMetaCache(storage: storage, now: () => clock);
    });

    test('persists, reloads cold, marks stale past TTL, and expires past retention', () async {
      expect(await cache.writeSubject(554779, _sampleSubject), isTrue);
      expect(await cache.writeEpisodes(554779, _sampleEpisodes), isTrue);

      cache.clearMemory();
      final freshS = await cache.readSubject(554779);
      final freshE = await cache.readEpisodes(554779);
      expect(freshS?.value.displayName, '示例番剧');
      expect(freshS?.stale, isFalse);
      expect(freshE?.value.map((e) => e.id), [1001, 1002]);
      expect(freshE?.stale, isFalse);

      clock = clock.add(const Duration(hours: 7));
      expect((await cache.readEpisodes(554779))?.stale, isTrue);
      expect((await cache.readSubject(554779))?.stale, isFalse);

      clock = clock.add(const Duration(hours: 20));
      expect((await cache.readSubject(554779))?.stale, isTrue);

      clock = clock.add(const Duration(days: 91));
      expect(await cache.readSubject(554779), isNull);
      expect(await cache.readEpisodes(554779), isNull);
    });

    test('invalid, mismatched, corrupt, and empty writes never overwrite valid cache', () async {
      expect(await cache.writeSubject(554779, _sampleSubject), isTrue);
      expect(await cache.writeEpisodes(554779, _sampleEpisodes), isTrue);

      expect(
        await cache.writeSubject(
          554779,
          const BangumiSubject(id: 999, type: 2, name: 'Wrong'),
        ),
        isFalse,
      );
      expect(
        await cache.writeSubject(
          554779,
          const BangumiSubject(id: 554779, type: 2, name: ''),
        ),
        isFalse,
      );
      expect(await cache.writeEpisodes(554779, const []), isFalse);
      expect(
        await cache.writeEpisodes(
          554779,
          const [BangumiEpisode(id: 0, ep: 1, sort: 1)],
        ),
        isFalse,
      );

      expect((await cache.readSubject(554779))?.value.displayName, '示例番剧');
      expect((await cache.readEpisodes(554779))?.value.length, 2);

      storage.data[BangumiMetaCache.subjectKey(42)] = '{not json';
      expect(await cache.readSubject(42), isNull);
    });
  });

  group('BangumiOutageCooldown', () {
    test('scopes cooldown per endpoint, ignores 4xx/cancel, and stays separate from EchBackoff', () {
      var now = DateTime.utc(2026, 12, 25, 12);
      final cooldown = BangumiOutageCooldown(
        threshold: 2,
        duration: const Duration(seconds: 45),
        now: () => now,
      );
      final echBackoff = EchBackoff();
      final timeout = BangumiException(
        null,
        'timeout',
        cause: DioException.receiveTimeout(
          timeout: const Duration(seconds: 8),
          requestOptions: RequestOptions(path: '/v0/episodes'),
        ),
      );

      // 4xx and cancel never count toward outage cooldown.
      cooldown.recordFailure(
        BangumiOutageCooldown.scopeEpisodes,
        const BangumiException(404, 'Not found'),
      );
      cooldown.recordFailure(
        BangumiOutageCooldown.scopeEpisodes,
        DioException.requestCancelled(
          requestOptions: RequestOptions(path: '/v0/episodes'),
          reason: 'popped',
        ),
      );
      expect(cooldown.inCooldown(BangumiOutageCooldown.scopeEpisodes), isFalse);

      cooldown.recordFailure(BangumiOutageCooldown.scopeEpisodes, timeout);
      expect(cooldown.inCooldown(BangumiOutageCooldown.scopeEpisodes), isFalse);
      cooldown.recordFailure(BangumiOutageCooldown.scopeEpisodes, timeout);

      // Episodes is cooled down; subject stays healthy; EchBackoff untouched.
      expect(cooldown.inCooldown(BangumiOutageCooldown.scopeEpisodes), isTrue);
      expect(cooldown.inCooldown(BangumiOutageCooldown.scopeSubject), isFalse);
      expect(echBackoff.allows('api.bgm.tv'), isTrue);

      now = now.add(const Duration(seconds: 46));
      expect(cooldown.inCooldown(BangumiOutageCooldown.scopeEpisodes), isFalse);

      cooldown.recordFailure(BangumiOutageCooldown.scopeSubject, timeout);
      cooldown.recordSuccess(BangumiOutageCooldown.scopeSubject);
      cooldown.recordFailure(BangumiOutageCooldown.scopeSubject, timeout);
      expect(cooldown.inCooldown(BangumiOutageCooldown.scopeSubject), isFalse);
    });
  });

  group('BangumiMatchCache allowStale & SubjectSourceMatcher preservation', () {
    test('allowStale returns stale valid entries but rejects malformed or mismatched showRaw', () {
      var now = DateTime.utc(2026, 12, 1);
      final data = <String, dynamic>{};
      final cache = BangumiMatchCache(data, now: () => now);
      cache.store(
        554779,
        'src',
        candidates: [
          {'id': 'a', 'title': '示例番剧', 'cover': ''},
        ],
        matchedId: 'a',
        exactIds: ['a'],
        keyword: '示例番剧',
        showRaw: false,
      );

      now = now.add(const Duration(days: 10));
      expect(cache.read(554779, 'src', showRaw: false), isNull);
      final stale = cache.read(
        554779,
        'src',
        showRaw: false,
        allowStale: true,
      );
      expect(stale?['matchedId'], 'a');
      expect(cache.isFresh(stale), isFalse);
      expect(
        cache.read(554779, 'src', showRaw: true, allowStale: true),
        isNull,
      );
    });

    test('failed re-search preserves previous valid cached match instead of deleting it', () async {
      final now = DateTime.utc(2026, 12, 25);
      final data = <String, dynamic>{};
      final cache = BangumiMatchCache(data, now: () => now);
      cache.store(
        554779,
        'src',
        candidates: [
          {'id': 'cached-1', 'title': '示例番剧', 'cover': ''},
        ],
        matchedId: 'cached-1',
        exactIds: ['cached-1'],
        keyword: '示例番剧',
      );

      final search = _FakeSearch()
        ..onPage = (source, query) => Future.error(Exception('network down'));
      final memory = _FakeMemory();
      final matcher = SubjectSourceMatcher(
        subjectId: 554779,
        search: search,
        memory: memory,
        cache: cache,
        loadDetails: (_) async => throw Exception('offline'),
        showRaw: () => false,
      );
      matcher.setSubject(_sampleSubject);
      final src = _videoSource('src');
      matcher.syncSources([src]);
      await Future<void>.delayed(Duration.zero);

      // Force a manual re-search while the source is failing.
      await matcher.searchRow(matcher.rows.single);

      expect(cache.read(554779, 'src')?['matchedId'], 'cached-1');
      expect(matcher.rows.single.matched?.id, 'cached-1');
      expect(matcher.current?.id, 'cached-1');
      matcher.dispose();
    });

    test('late response after stop() is ignored and null subject does not crash', () async {
      final completer =
          Completer<({Res<List<Comic>> res, bool onlyWithoutChineseSubtitles})>();
      final search = _FakeSearch()..onPage = (_, _) => completer.future;
      final matcher = SubjectSourceMatcher(
        subjectId: 554779,
        search: search,
        memory: _FakeMemory(),
        cache: BangumiMatchCache({}),
        loadDetails: (_) async => throw Exception('unused'),
        showRaw: () => false,
      );
      // Deliberately do NOT set subject.
      matcher.syncSources([_videoSource('src')]);
      matcher.stop();
      completer.complete((
        res: Res([
          Comic('示例番剧', '', 'late', null, null, '', 'src', null, null),
        ]),
        onlyWithoutChineseSubtitles: false,
      ));
      await Future<void>.delayed(Duration.zero);
      expect(matcher.rows.single.results, isEmpty);
      expect(matcher.current, isNull);
    });
  });

  group('PlaybackContextLoader SWR & outage fallback', () {
    test('returns stale cache immediately without waiting for hung online API and refreshes in background', () async {
      final hung = Completer<BangumiSubject>();
      var refreshed = false;
      final savedAt = DateTime.utc(2026, 12, 1);
      final loader = PlaybackContextLoader(
        cachedSubject: (_) async => BangumiCacheEntry(
          value: _sampleSubject,
          savedAt: savedAt,
          stale: true,
        ),
        cachedEpisodes: (_) async => BangumiCacheEntry(
          value: _sampleEpisodes,
          savedAt: savedAt,
          stale: true,
        ),
        refreshMetadata: (_) async {
          refreshed = true;
        },
        subject: (_) => hung.future,
        episodes: (_) async => throw TimeoutException('down'),
        offlineEpisodes: (_) => const [],
        matches: (s, opened) => (
          candidates: [opened],
          matched: const [],
        ),
        totalTimeout: const Duration(seconds: 5),
      );

      final ctx = await loader.load(
        554779,
        opened: Comic('src', '', 'x', null, null, '', 'src', null, null),
      );
      await Future<void>.delayed(Duration.zero);
      expect(ctx.subject.displayName, '示例番剧');
      expect(ctx.episodes.map((e) => e.id), [1001, 1002]);
      expect(refreshed, isTrue);
      expect(hung.isCompleted, isFalse);
    });

    test('preserves cached subject when online episodes fail and falls back to offline downloads', () async {
      final loader = PlaybackContextLoader(
        cachedSubject: (_) async => BangumiCacheEntry(
          value: _sampleSubject,
          savedAt: DateTime.now(),
          stale: false,
        ),
        cachedEpisodes: (_) async => null,
        subject: (_) async => throw Exception('should not be called'),
        episodes: (_) async => throw TimeoutException('episodes down'),
        offlineEpisodes: (_) => const [
          BangumiEpisode(id: 1001, ep: 1, sort: 1),
        ],
        matches: (s, opened) => (candidates: [opened], matched: const []),
      );

      final ctx = await loader.load(554779);
      expect(ctx.subject.displayName, '示例番剧');
      expect(ctx.episodes.map((e) => e.id), [1001]);
    });

    test('withMetadata updates subject/episodes without changing active episode or candidates', () {
      final candidate = Comic('src', '', 'x', null, null, '', 'src', null, null);
      final original = BangumiPlaybackContext(
        subject: const BangumiSubject(id: 554779, type: 2, name: 'Fallback'),
        episodes: const [],
        candidates: [candidate],
        matchedCandidates: [candidate],
        number: 2,
        reliableMapping: false,
      );
      final updated = original.withMetadata(
        subject: _sampleSubject,
        episodes: _sampleEpisodes,
      );
      expect(updated.subject.displayName, '示例番剧');
      expect(updated.episodes.length, 2);
      expect(updated.number, 2);
      expect(updated.candidates, [candidate]);
      expect(updated.reliableMapping, isFalse);
    });
  });

  group('Source-only episode matching & watch progress safety', () {
    test('matches numbered main episodes with offset and rejects extras/SP/OVA/unnumbered', () {
      const chapters = [
        VideoEpisode('pv', 'PV1 预告', 'A'),
        VideoEpisode('sp', 'SP 特别篇', 'A'),
        VideoEpisode('ep1', '第01话', 'A'),
        VideoEpisode('ep2', '第02话', 'A'),
        VideoEpisode('ep2b', '第02话', 'B'),
        VideoEpisode('ep25', '第02.5话 总集篇', 'A'),
        VideoEpisode('none', '花絮', 'A'),
      ];
      expect(
        findSourceEpisodeIndexByNumber(chapters, 2, preferredGroup: 'B'),
        4,
      );
      expect(findSourceEpisodeIndexByNumber(chapters, 1), 2);
      expect(
        findSourceEpisodeIndexByNumber(chapters, 13, offset: 12),
        2,
      );
      expect(findSourceEpisodeIndexByNumber(chapters, 0), isNull);
    });

    test('unreliable Bangumi mapping writes only to source history and never calls remote sync', () async {
      final store = _MapStore();
      var syncCalls = 0;
      var cleared = false;
      final context = BangumiPlaybackContext(
        subject: _sampleSubject,
        episodes: const [],
        candidates: const [],
        number: 1,
        reliableMapping: false,
      );
      final progress = BangumiWatchProgress(
        sourceKey: () => 'src',
        details: () => _Details(id: 'src-123'),
        episodes: () => const [
          VideoEpisode('sp-id', 'SP 特别篇', 'A'),
        ],
        current: () => 0,
        store: store,
        sync: ({
          required sourceKey,
          required id,
          required title,
          required position,
        }) async {
          syncCalls++;
          return const BangumiSyncSkipped();
        },
        bangumi: () => context,
        initialPosition: () => const Duration(seconds: 99),
        localProgress: (_) => const BangumiLocalProgress(),
        clearLegacyProgress: (_) => cleared = true,
      );

      progress.update(
        const Duration(seconds: 90),
        const Duration(seconds: 100),
        started: true,
      );
      await Future<void>.delayed(Duration.zero);

      expect(syncCalls, 0);
      expect(cleared, isFalse);
      expect(
        store.saved[(bangumiHistoryId(554779), ComicType.bangumi.value)],
        isNull,
      );
      final sourceHistory =
          store.saved[('src-123', ComicType.fromKey('src').value)];
      expect(sourceHistory, isNotNull);
      expect(sourceHistory!.page, 90);
      expect(sourceHistory.readEpisode, contains('1-1'));
    });
  });

  group('Unified progress resolution (normal -> outage -> recovery)', () {
    setUpAll(AppTranslation.init);

    History makeHistory({
      required String id,
      required ComicType type,
      required int ep,
      int? group,
      required int page,
      int maxPage = 1400,
      required int timeMs,
      List<String> readEpisode = const [],
    }) => History.fromMap({
      'id': id,
      'type': type.value,
      'title': '3432',
      'subtitle': '',
      'cover': '',
      'ep': ep,
      'group': group,
      'page': page,
      'max_page': maxPage,
      'time': timeMs,
      'readEpisode': readEpisode,
    });

    final fullEpisodes = [
      for (var i = 1; i <= 12; i++)
        BangumiEpisode(id: 2000 + i, ep: i, sort: i.toDouble(), name: 'Ep $i'),
    ];
    final sourceChapters = [
      for (var i = 1; i <= 12; i++)
        VideoEpisode('ch-$i', '第${i.toString().padLeft(2, '0')}话', 'A'),
      const VideoEpisode('sp-1', 'SP 特别篇', 'A'),
    ];
    const binding = BangumiBinding(
      subjectId: 554779,
      type: BangumiSubjectType.anime,
      name: 'Sample Original',
      nameCn: '示例番剧',
    );

    test('Bangumi Ep 5 -> outage Ep 8 -> recovery picks Ep 8; rewatch Ep 2 wins by timestamp', () {
      // Bangumi normal watched Ep 5 at t=1000.
      final bgmH = makeHistory(
        id: bangumiHistoryId(554779),
        type: ComicType.bangumi,
        ep: 5,
        page: 1200,
        timeMs: 1000,
        readEpisode: ['1', '2', '3', '4', '5'],
      );
      // During outage, degraded playback watched Ep 8 at t=2000 (later).
      final srcH = makeHistory(
        id: '3432',
        type: ComicType.fromKey('srcA'),
        ep: 8,
        group: 1,
        page: 600,
        timeMs: 2000,
        readEpisode: ['1-6', '1-7', '1-8', '1-13'], // 1-13 is SP, ignored
      );

      // Recovery: both independent records stay untouched; effective picks Ep 8.
      final afterRecovery = resolveEffectiveWatchProgress(
        subjectId: 554779,
        bangumiHistory: bgmH,
        bangumiEpisodes: fullEpisodes,
        sourceHistories: [
          BoundSourceHistory(
            sourceKey: 'srcA',
            sourceId: '3432',
            binding: binding,
            history: srcH,
            chapters: sourceChapters,
          ),
        ],
      );
      expect(afterRecovery.origin, EffectiveProgressOrigin.sourceMapped);
      expect(afterRecovery.bangumiNumber, 8);
      expect(afterRecovery.resumePosition, const Duration(seconds: 600));
      expect(afterRecovery.watched, containsAll([1, 2, 3, 4, 5, 6, 7, 8]));
      expect(afterRecovery.watched.contains(13), isFalse);
      // Original Bangumi history record is NOT overwritten.
      expect(bgmH.ep, 5);

      // User rewatches Ep 2 at t=3000 -> picks Ep 2 (most recent, NOT max 8).
      final rewatchH = makeHistory(
        id: bangumiHistoryId(554779),
        type: ComicType.bangumi,
        ep: 2,
        page: 120,
        timeMs: 3000,
        readEpisode: ['1', '2', '3', '4', '5'],
      );
      final afterRewatch = resolveEffectiveWatchProgress(
        subjectId: 554779,
        bangumiHistory: rewatchH,
        bangumiEpisodes: fullEpisodes,
        sourceHistories: [
          BoundSourceHistory(
            sourceKey: 'srcA',
            sourceId: '3432',
            binding: binding,
            history: srcH,
            chapters: sourceChapters,
          ),
        ],
      );
      expect(afterRewatch.origin, EffectiveProgressOrigin.bangumi);
      expect(afterRewatch.bangumiNumber, 2);
      expect(afterRewatch.resumePosition, const Duration(seconds: 120));
    });

    test('group-local indices cannot be mapped without their chapters', () {
      final eff = resolveEffectiveWatchProgress(
        subjectId: 554779,
        bangumiEpisodes: fullEpisodes,
        sourceHistories: [
          BoundSourceHistory(
            sourceKey: 'srcB',
            sourceId: 'b',
            binding: binding,
            history: makeHistory(
              id: 'b', type: ComicType.fromKey('srcB'), ep: 1, group: 2,
              page: 300, timeMs: 2500,
            ),
          ),
        ],
      );
      expect(eff.isSourceOnly, isTrue);
      expect(eff.sourceGroup, 2);
      expect(eff.resumePosition, const Duration(seconds: 300));
    });

    test('switch source & offset mapping pick most recent reliable record', () {
      final srcA = makeHistory(
        id: 'a',
        type: ComicType.fromKey('srcA'),
        ep: 6,
        group: 1,
        page: 100,
        timeMs: 1000,
      );
      final srcB = makeHistory(
        id: 'b',
        type: ComicType.fromKey('srcB'),
        ep: 1,
        group: 1,
        page: 300,
        timeMs: 2500,
      );
      final eff = resolveEffectiveWatchProgress(
        subjectId: 554779,
        bangumiEpisodes: fullEpisodes,
        sourceHistories: [
          BoundSourceHistory(
            sourceKey: 'srcA',
            sourceId: 'a',
            binding: binding,
            history: srcA,
            chapters: sourceChapters,
          ),
          BoundSourceHistory(
            sourceKey: 'srcB',
            sourceId: 'b',
            binding: binding.copyWith(offset: 6),
            history: srcB,
            chapters: const [VideoEpisode('b-1', '第01话', 'A')],
          ),
        ],
      );
      expect(eff.bangumiNumber, 7);
      expect(eff.sourceKey, 'srcB');
      expect(eff.resumePosition, const Duration(seconds: 300));
    });

    test('newer SP/OVA record stays sourceOnly and never falls back to older Bangumi Ep 5', () {
      final bgmH = makeHistory(
        id: bangumiHistoryId(554779),
        type: ComicType.bangumi,
        ep: 5,
        page: 900,
        timeMs: 1000,
      );
      final spH = makeHistory(
        id: '3432',
        type: ComicType.fromKey('srcA'),
        ep: 13,
        group: 1,
        page: 250,
        timeMs: 2000,
      );
      final eff = resolveEffectiveWatchProgress(
        subjectId: 554779,
        bangumiHistory: bgmH,
        bangumiEpisodes: fullEpisodes,
        sourceHistories: [
          BoundSourceHistory(
            sourceKey: 'srcA',
            sourceId: '3432',
            binding: binding,
            history: spH,
            chapters: sourceChapters,
          ),
        ],
      );
      expect(eff.isSourceOnly, isTrue);
      expect(eff.bangumiNumber, 0);
      expect(eff.sourceLabel, 'SP 特别篇');
      expect(eff.sourceEp, 13);
      expect(eff.resumePosition, const Duration(seconds: 250));
    });

    test('resumePosition is null at 0:00 and when finished', () {
      final zeroH = makeHistory(
        id: bangumiHistoryId(554779),
        type: ComicType.bangumi,
        ep: 2,
        page: 0,
        timeMs: 1000,
      );
      expect(
        resolveEffectiveWatchProgress(
          subjectId: 554779,
          bangumiHistory: zeroH,
          bangumiEpisodes: fullEpisodes,
        ).resumePosition,
        isNull,
      );
      final doneH = makeHistory(
        id: bangumiHistoryId(554779),
        type: ComicType.bangumi,
        ep: 2,
        page: 1400,
        maxPage: 1400,
        timeMs: 1000,
      );
      expect(
        resolveEffectiveWatchProgress(
          subjectId: 554779,
          bangumiHistory: doneH,
          bangumiEpisodes: fullEpisodes,
        ).resumePosition,
        isNull,
      );
    });

    test('resolveDisplayTitle skips bare numeric IDs when real title exists', () {
      expect(
        resolveDisplayTitle(
          candidates: [null, '', '3432', '示例番剧'],
          ids: ['3432', '554779'],
        ),
        '示例番剧',
      );
      expect(
        resolveDisplayTitle(
          candidates: ['554779', '3432'],
          ids: ['3432', '554779'],
        ),
        '554779',
      );
    });

    test('bindingsForSubject finds all bound sources including @ in id', () {
      final prefs = BangumiPreferences({});
      prefs.bind('srcA', 'id@part', binding);
      prefs.bind('srcB', 'other', const BangumiBinding(
        subjectId: 999,
        type: BangumiSubjectType.anime,
        name: 'Other',
      ));
      final found = prefs.bindingsForSubject(554779);
      expect(found.keys, [(sourceKey: 'srcA', id: 'id@part')]);
    });

    testWidgets('showToast replaces prior toast and deduplicates identical messages without overlap', (tester) async {
      late BuildContext toastContext;
      await tester.pumpWidget(
        MaterialApp(
          home: OverlayWidget(
            Builder(
              builder: (context) {
                toastContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      showToast(context: toastContext, message: 'First toast', seconds: 5);
      await tester.pump();
      expect(find.text('First toast'), findsOneWidget);

      showToast(context: toastContext, message: 'Second toast', seconds: 5);
      await tester.pump();
      expect(find.text('First toast'), findsNothing);
      expect(find.text('Second toast'), findsOneWidget);

      showToast(context: toastContext, message: 'Second toast', seconds: 5);
      await tester.pump();
      expect(find.text('Second toast'), findsOneWidget);

      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.text('Second toast'), findsNothing);
    });
  });
}
