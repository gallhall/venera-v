import 'dart:async';

import 'package:dio/dio.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/bangumi/bangumi.dart';
import 'package:venera/foundation/bangumi/bangumi_match_cache.dart';
import 'package:venera/foundation/bangumi/bangumi_source_load.dart';
import 'package:venera/foundation/bangumi/subject_source_matcher.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/video/subject_downloads.dart';

/// The sources a subject is searched and played in: video sources with a
/// search page, of [enabled], that are [configured] for search.
/// Hanime1 remains available directly from its own source.
List<ComicSource> subjectVideoSources(Iterable<ComicSource> enabled,
    Iterable<Object?> configured) => [
  for (var s in enabled)
    if (s.isVideoSource && s.key != 'hanime1' &&
        s.searchPageData != null && configured.contains(s.key))
      s,
];

/// [subjectVideoSources] of the app's enabled sources; with [all], also
/// those not configured for search.
List<ComicSource> appSubjectVideoSources({bool all = false}) {
  var enabled = ComicSource.enabled();
  return subjectVideoSources(enabled, all ? enabled.map((s) => s.key)
      : appdata.settings['searchSources'] as List? ?? const []);
}

/// Whether the app shows raw (untranslated) BT releases.
bool get appShowsRaw => appdata.settings['btShowRaw'] == true;

/// A matcher for [subjectId] with the app's search, memory and match cache.
/// [showRaw] defaults to the app setting.
SubjectSourceMatcher appSubjectSourceMatcher(int subjectId,
    {bool Function()? showRaw}) => SubjectSourceMatcher(
  subjectId: subjectId,
  search: ComicSourceSearch(),
  memory: BangumiManagerMemory(BangumiManager()),
  cache: BangumiMatchCache(appdata.implicitData),
  loadDetails: loadBangumiDetails,
  showRaw: showRaw ?? () => appShowsRaw,
  saveCache: appdata.writeImplicitData,
);

typedef SubjectMatches = ({List<Comic> candidates, List<Comic> matched});

/// Loads the 播放上下文 of a subject for a player opened away from its
/// subject page: the subject and its episodes from Bangumi, else from the
/// downloads while offline, and the sources matched before on the subject
/// page, without searching.
class PlaybackContextLoader {
  final Future<BangumiSubject> Function(int id) subject;
  final Future<List<BangumiEpisode>> Function(int id) episodes;

  /// The episodes known from the downloads, for offline.
  final List<BangumiEpisode> Function(int id) offlineEpisodes;

  /// The sources matched before, with [opened] first among the candidates.
  final SubjectMatches Function(BangumiSubject subject, Comic opened) matches;

  /// Optional cancellable online loader that shares a single [totalTimeout]
  /// budget across subject and episode requests.
  final Future<({BangumiSubject subject, List<BangumiEpisode> episodes})>
      Function(int id, CancelToken cancelToken, Duration timeout)?
      loadOnline;

  final Duration totalTimeout;

  const PlaybackContextLoader({
    required this.subject,
    required this.episodes,
    required this.offlineEpisodes,
    required this.matches,
    this.cachedSubject,
    this.cachedEpisodes,
    this.refreshMetadata,
    this.loadOnline,
    this.totalTimeout = const Duration(seconds: 8),
  });

  /// Optional cached metadata lookups for instant SWR playback startup.
  final Future<BangumiCacheEntry<BangumiSubject>?> Function(int id)?
      cachedSubject;
  final Future<BangumiCacheEntry<List<BangumiEpisode>>?> Function(int id)?
      cachedEpisodes;

  /// Optional non-blocking background refresh triggered when cached metadata is
  /// stale. Errors must be swallowed and must never affect active playback.
  final Future<void> Function(int id)? refreshMetadata;

  /// The loader of the app: reads [BangumiMetaCache] immediately (SWR), falls
  /// back to Bangumi with an 8 s shared timeout cancelled via [CancelToken],
  /// then stale cache / downloads / empty episodes.
  factory PlaybackContextLoader.app() {
    var manager = BangumiManager();
    const timeout = Duration(seconds: 8);
    return PlaybackContextLoader(
      cachedSubject: manager.cachedSubject,
      cachedEpisodes: manager.cachedEpisodes,
      refreshMetadata: (id) async {
        final cancelToken = CancelToken();
        try {
          await Future.wait([
            manager.fetchSubject(
              id,
              cancelToken: cancelToken,
              totalTimeout: timeout,
            ).then<void>((_) {}, onError: (_) {}),
            manager.fetchEpisodes(
              id,
              cancelToken: cancelToken,
              totalTimeout: timeout,
            ).then<void>((_) {}, onError: (_) {}),
          ]);
        } finally {
          if (!cancelToken.isCancelled) cancelToken.cancel('done');
        }
      },
      subject: (id) => manager.fetchSubject(id, totalTimeout: timeout),
      episodes: (id) => manager.fetchEpisodes(id, totalTimeout: timeout),
      loadOnline: (id, cancelToken, budget) async {
        final deadline = DateTime.now().add(budget);
        BangumiSubject? s;
        Object? subjectError;
        final cachedS = await manager.cachedSubject(id);
        if (cachedS != null) {
          s = cachedS.value;
          if (cachedS.stale) {
            unawaited(manager.fetchSubject(id, totalTimeout: budget)
                .then<void>((_) {}, onError: (_) {}));
          }
        } else {
          try {
            s = await manager.fetchSubject(
              id,
              cancelToken: cancelToken,
              totalTimeout: budget,
            );
          } catch (e) {
            subjectError = e;
          }
        }
        final remaining = deadline.difference(DateTime.now());
        List<BangumiEpisode>? list;
        final cachedE = await manager.cachedEpisodes(id);
        if (cachedE != null) {
          list = cachedE.value;
          if (cachedE.stale) {
            unawaited(manager.fetchEpisodes(id, totalTimeout: budget)
                .then<void>((_) {}, onError: (_) {}));
          }
        } else if (remaining > Duration.zero && !cancelToken.isCancelled) {
          try {
            list = await manager.fetchEpisodes(
              id,
              cancelToken: cancelToken,
              totalTimeout: remaining,
            );
          } catch (_) {
            // Fall through to offline/empty episodes while preserving [s].
          }
        }
        if (s == null) {
          throw subjectError ??
              TimeoutException('Playback context timed out', budget);
        }
        return (subject: s, episodes: list ?? const <BangumiEpisode>[]);
      },
      totalTimeout: timeout,
      offlineEpisodes: offlineSubjectEpisodes,
      matches: (subject, opened) => SubjectSourceMatcher.cached(
        subject: subject,
        opened: opened,
        enabled: appSubjectVideoSources(),
        search: ComicSourceSearch(),
        memory: BangumiManagerMemory(manager),
        cache: BangumiMatchCache(appdata.implicitData),
        showRaw: appShowsRaw,
        allowStale: true,
      ),
    );
  }

  /// The context of [subjectId] at episode [number] (the first episode if
  /// not given), played from [opened] if given. Offline, the subject is
  /// made of [title] and [cover].
  Future<BangumiPlaybackContext> load(int subjectId, {
    Comic? opened,
    int? number,
    String title = '',
    String cover = '',
  }) async {
    BangumiCacheEntry<BangumiSubject>? cachedS;
    BangumiCacheEntry<List<BangumiEpisode>>? cachedE;
    if (cachedSubject != null) {
      try {
        cachedS = await cachedSubject!(subjectId);
      } catch (_) {}
    }
    if (cachedEpisodes != null) {
      try {
        cachedE = await cachedEpisodes!(subjectId);
      } catch (_) {}
    }

    BangumiSubject s;
    List<BangumiEpisode> list;
    if (cachedS != null && cachedE != null) {
      // SWR: return usable cache immediately; refresh stale entries in the
      // background without blocking playback.
      s = cachedS.value;
      list = cachedE.value;
      if ((cachedS.stale || cachedE.stale) && refreshMetadata != null) {
        unawaited(refreshMetadata!(subjectId).then<void>((_) {}, onError: (_) {}));
      }
    } else {
      final cancelToken = CancelToken();
      final timer = Timer(totalTimeout, () {
        if (!cancelToken.isCancelled) {
          cancelToken.cancel(
            TimeoutException('Playback context timed out', totalTimeout),
          );
        }
      });
      try {
        if (loadOnline != null) {
          final online = await Future.any([
            loadOnline!(subjectId, cancelToken, totalTimeout),
            cancelToken.whenCancel.then<
              ({BangumiSubject subject, List<BangumiEpisode> episodes})
            >((err) => throw err),
          ]);
          s = online.subject;
          list = online.episodes.isNotEmpty
              ? online.episodes
              : (cachedE?.value ?? offlineEpisodes(subjectId));
        } else {
          BangumiSubject? fetchedS = cachedS?.value;
          fetchedS ??= await subject(subjectId);
          s = fetchedS;
          list = cachedE?.value ?? await episodes(subjectId);
        }
      } catch (_) {
        if (!cancelToken.isCancelled) {
          cancelToken.cancel('Playback context failed');
        }
        s = cachedS?.value ?? BangumiSubject(
          id: subjectId,
          type: BangumiSubjectType.anime,
          name: title,
          image: cover,
        );
        list = cachedE?.value ?? offlineEpisodes(subjectId);
      } finally {
        timer.cancel();
      }
    }
    SubjectMatches found = (candidates: [?opened], matched: const []);
    try {
      // Without an opened 作品, a placeholder: removed below.
      found = matches(s, opened ??
          Comic(s.displayName, '', '', null, null, '', '', null, null));
    } catch (_) {
      // Without matched sources only the downloads play.
    }
    bool real(Comic c) => c.sourceKey.isNotEmpty;
    return BangumiPlaybackContext(
      subject: s,
      episodes: list,
      candidates: found.candidates.where(real).toList(),
      matchedCandidates: found.matched.where(real).toList(),
      number: number ?? list.firstOrNull?.number ?? 1,
    );
  }
}

/// The episodes of [subjectId] known from its downloads. A BT download
/// lists all of them; another only those it downloaded.
List<BangumiEpisode> offlineSubjectEpisodes(int subjectId) {
  var result = <int, BangumiEpisode>{};
  var downloads = SubjectDownloads.of(subjectId);
  for (var download in downloads.values) {
    var identity = download.identity;
    if (!identity.listsSubject || identity.subjectId != subjectId) {
      continue;
    }
    for (var chapter in download.video.chapters?.allChapters.keys ?? const <String>[]) {
      if (identity.episodeOf(chapter) case var episode?) {
        result.putIfAbsent(episode.id, () => episode);
      }
    }
  }
  for (var e in downloads.entries) {
    result.putIfAbsent(e.key, () => e.value.episode ??
        BangumiEpisode(id: e.key, sort: 0));
  }
  return result.values.toList()..sort((a, b) => a.number.compareTo(b.number));
}
