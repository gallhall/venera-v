import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:photo_view/photo_view.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/pages/comic_details_page/comic_page.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/consts.dart';
import 'package:venera/foundation/bangumi/bangumi.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/foundation/sync/sync_service.dart';
import 'package:venera/foundation/watch_later.dart';
import 'package:venera/network/cloudflare.dart';
import 'package:venera/foundation/bangumi/playback_context.dart';
import 'package:venera/foundation/bangumi/subject_source_matcher.dart';
import 'package:venera/utils/translations.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/pages/watch_later_page.dart';
import 'bangumi_panel.dart';
import 'anime_cache_page.dart';
import 'package:venera/foundation/video/subject_downloads.dart';
import 'package:venera/foundation/video/video_episode.dart';

import 'bangumi_play.dart';
import 'bangumi_search_page.dart';

class BangumiSubjectTile extends StatelessWidget {
  const BangumiSubjectTile({super.key, required this.subject, this.onTap});
  final BangumiSubject subject;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => ListTile(
    onTap: onTap,
    leading: subject.image.isEmpty
        ? null
        : SizedBox(
            width: 48,
            height: 72,
            child: AnimatedImage(
              image: CachedImageProvider(subject.image),
              width: 48,
              height: 72,
            ),
          ),
    title: Text(subject.displayName),
    subtitle: Text(
      [
        if (subject.nameCn.isNotEmpty) subject.name,
        subject.platform,
        subject.date,
        '@n episodes'.tlParams({'n': subject.eps}),
        if (subject.score > 0)
          '${subject.score.toStringAsFixed(1)}${subject.rank > 0 ? '  #${subject.rank}' : ''}',
      ].where((s) => s.isNotEmpty).join(' · '),
    ),
    isThreeLine: true,
  );
}

// Comic grids allocate nonnegative IDs; Bangumi covers use negative IDs.
int _nextBangumiHeroID = -1;

int nextBangumiCoverHeroID() => _nextBangumiHeroID--;

class BangumiSubjectPage extends StatefulWidget {
  const BangumiSubjectPage({
    super.key,
    required this.subjectId,
    this.preview,
    this.heroID,
    this.initialCover,
    this.initialCoverProvider,
    this.initialTitle,
    this.autoContinue = false,
  });
  final int subjectId;
  final BangumiSubject? preview;
  final int? heroID;
  final String? initialCover;
  final ImageProvider? initialCoverProvider;
  final String? initialTitle;
  final bool autoContinue;
  @override
  State<BangumiSubjectPage> createState() => _BangumiSubjectPageState();
}

class _BangumiSubjectPageState extends State<BangumiSubjectPage>
    with AppDetailsMotion<BangumiSubjectPage>
    implements SessionParticipant {
  @override
  SessionMap get updateLocation => {
    'kind': 'subject',
    'subject': widget.subjectId,
    'reverse': reverseEpisodes,
    'expanded': unmatchedExpanded,
  };
  final manager = BangumiManager();
  BangumiSubject? subject;
  List<BangumiEpisode> episodes = [];
  late final matcher = appSubjectSourceMatcher(widget.subjectId);
  List<SubjectSourceRow> get sources => matcher.rows;
  Comic? get current => matcher.current;
  List<Comic> get candidates => matcher.candidates;
  List<Comic> get matchedCandidates => matcher.matchedCandidates;
  List<String> get allNames => matcher.allNames;
  String? subjectError, episodesError, playError;
  bool subjectLoading = true, episodesLoading = true, playing = false;
  bool get loading => subjectLoading || episodesLoading;
  bool _subjectLoadedFromApi = false;
  bool _subjectFromStaleCache = false;
  bool sourcesReady = false;
  bool _sourceMetadataAvailable = false;
  bool _initialMatchScheduled = false;
  bool _closing = false;
  int _subjectGen = 0;
  int _episodesGen = 0;
  int _collectionGen = 0;
  int _sourceDetailsGen = 0;
  (String, String)? _sourceDetailsKey;
  ComicDetails? _sourceDetails;
  List<VideoEpisode> _sourceEpisodes = const [];
  bool _sourceDetailsLoading = false;
  String? _sourceDetailsError;
  CancelToken? _subjectCancelToken;
  CancelToken? _episodesCancelToken;
  CancelToken? _collectionCancelToken;
  ModalRoute<dynamic>? _entryRoute;
  bool _showRaw = appdata.settings['btShowRaw'] == true;
  late bool _autoContinuePending = widget.autoContinue;
  bool unmatchedExpanded = false;
  @override
  final scrollController = ScrollController();
  late final Object coverHero = widget.heroID == null
      ? Object()
      : 'cover${widget.heroID}';
  late bool reverseEpisodes = appdata.settings['reverseChapterOrder'] ?? false;
  BangumiCollection? collection;
  String? collectionError, collectionToken;
  final sourceUpdates = ValueNotifier<int>(0);
  final _loadingSources = <SubjectSourceRow>{};

  bool get _hasActiveSkeleton =>
      (subjectLoading && subject == null) ||
      (episodesLoading && episodes.isEmpty) ||
      _sourceDetailsLoading ||
      _waitingForInitialMatch ||
      sources.any((row) => row.loading);

  bool _isCancelledError(Object error) =>
      error is DioException && CancelToken.isCancel(error) ||
      error is BangumiException &&
          error.cause is DioException &&
          CancelToken.isCancel(error.cause as DioException);

  @override
  void initState() {
    super.initState();
    matcher.addListener(onMatcherChanged);
    scrollController.addListener(onScroll);
    appdata.settings.addListener(onSettingsChanged);
    final saved = RestoredLocation.of(context);
    if (saved['reverse'] is bool) reverseEpisodes = saved['reverse'];
    unmatchedExpanded = saved['expanded'] == true;
    ComicSourceManager().addListener(onSettingsChanged);
    HistoryManager().addListener(onSettingsChanged);
    LocalFavoritesManager().addListener(onFavoritesChanged);
    WatchLater().addListener(onFavoritesChanged);
    subject = widget.preview;
    if (subject != null) matcher.setSubject(subject!);
    load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (_entryRoute != route) {
      _entryRoute?.animation?.removeStatusListener(_onEntryAnimationChanged);
      _entryRoute = route;
      route?.animation?.addStatusListener(_onEntryAnimationChanged);
    }
    _scheduleInitialMatch();
  }

  void _onEntryAnimationChanged(AnimationStatus status) {
    if (status == AnimationStatus.completed) _scheduleInitialMatch();
  }

  bool get _waitingForInitialMatch => _sourceMetadataAvailable && !sourcesReady;

  bool get _canStartInitialMatch =>
      mounted &&
      !_closing &&
      _waitingForInitialMatch &&
      !subjectLoading &&
      !SyncService.syncingSources &&
      (_entryRoute?.isCurrent ?? true) &&
      (_entryRoute?.animation?.isCompleted ?? true);

  void _scheduleInitialMatch() {
    if (_initialMatchScheduled || !_canStartInitialMatch) return;
    _initialMatchScheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      // Let the settled details frame reach the renderer before matching
      // cached titles or starting any requests.
      Timer.run(() {
        _initialMatchScheduled = false;
        if (!_canStartInitialMatch) return;
        setState(() => sourcesReady = true);
        syncSources();
        sourceUpdates.value++;
        _tryAutoContinue();
      });
    });
    binding.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _closing = true;
    _subjectGen++;
    _episodesGen++;
    _collectionGen++;
    _sourceDetailsGen++;
    _subjectCancelToken?.cancel('disposed');
    _episodesCancelToken?.cancel('disposed');
    _collectionCancelToken?.cancel('disposed');
    _entryRoute?.animation?.removeStatusListener(_onEntryAnimationChanged);
    appdata.settings.removeListener(onSettingsChanged);
    ComicSourceManager().removeListener(onSettingsChanged);
    HistoryManager().removeListener(onSettingsChanged);
    LocalFavoritesManager().removeListener(onFavoritesChanged);
    WatchLater().removeListener(onFavoritesChanged);
    scrollController.dispose();
    matcher.dispose();
    sourceUpdates.dispose();
    super.dispose();
  }

  void onMatcherChanged() {
    if (!mounted) return;
    setState(() {});
    sourceUpdates.value++;
    _maybeLoadCurrentSourceEpisodes();
    var settled = sources.any(
      (row) => !row.loading && _loadingSources.contains(row),
    );
    _loadingSources
      ..clear()
      ..addAll(sources.where((row) => row.loading));
    if (settled) {
      scheduleMicrotask(() {
        if (mounted) _tryAutoContinue();
      });
    }
  }

  void onSettingsChanged() {
    scheduleMicrotask(() {
      if (!mounted || _closing) return;
      if (sourcesReady) {
        syncSources();
      } else {
        _scheduleInitialMatch();
      }
      var showRaw = appdata.settings['btShowRaw'] == true;
      if (_showRaw != showRaw) {
        _showRaw = showRaw;
        matcher.showRawChanged();
      }
      if (collectionToken != manager.token) loadCollection();
      matcher.choiceChanged();
      setState(() {});
      sourceUpdates.value++;
    });
  }

  void _maybeLoadCurrentSourceEpisodes({bool force = false}) {
    final active = current;
    if (active == null) {
      if (_sourceDetailsKey != null) {
        _sourceDetailsGen++;
        _sourceDetailsKey = null;
        _sourceDetails = null;
        _sourceEpisodes = const [];
        _sourceDetailsLoading = false;
        _sourceDetailsError = null;
      }
      return;
    }
    // Load chapters whenever Bangumi episodes are missing, OR when this bound
    // source has a newer local watch history than Bangumi so we can verify its
    // episode mapping accurately.
    final needsForDegraded = episodes.isEmpty;
    final srcHistory = HistoryManager().find(
      active.id,
      ComicType.fromKey(active.sourceKey),
    );
    final bgmHistory = history;
    final needsForProgress = srcHistory != null &&
        srcHistory.ep >= 1 &&
        (bgmHistory == null || srcHistory.time.isAfter(bgmHistory.time));
    if (!needsForDegraded && !needsForProgress) return;
    final key = (active.sourceKey, active.id);
    if (!force &&
        _sourceDetailsKey == key &&
        (_sourceDetailsLoading ||
            _sourceDetails != null ||
            _sourceDetailsError != null)) {
      return;
    }
    final gen = ++_sourceDetailsGen;
    _sourceDetailsKey = key;
    _sourceDetails = null;
    _sourceEpisodes = const [];
    _sourceDetailsError = null;
    _sourceDetailsLoading = needsForDegraded;
    final future = matcher.detailsOf(active) ?? loadBangumiDetails(active);
    future.then((details) {
      if (!mounted ||
          _closing ||
          gen != _sourceDetailsGen ||
          _sourceDetailsKey != key) {
        return;
      }
      setState(() {
        _sourceDetails = details;
        _sourceEpisodes = VideoEpisode.fromDetails(details);
        _sourceDetailsLoading = false;
        _sourceDetailsError = null;
      });
    }, onError: (Object e) {
      if (!mounted ||
          _closing ||
          gen != _sourceDetailsGen ||
          _sourceDetailsKey != key) {
        return;
      }
      setState(() {
        _sourceDetailsLoading = false;
        _sourceDetailsError = e.toString();
      });
    });
  }

  Future<void> loadCollection() async {
    _collectionCancelToken?.cancel('superseded');
    final gen = ++_collectionGen;
    collectionToken = manager.token;
    var token = collectionToken;
    var user = manager.user;
    if (!manager.isLoggedIn || user == null) {
      if (mounted) {
        setState(() {
          collection = null;
          collectionError = null;
        });
      }
      return;
    }
    final cancelToken = CancelToken();
    _collectionCancelToken = cancelToken;
    try {
      var value = await manager.api.collection(user.username, widget.subjectId);
      if (mounted &&
          !_closing &&
          gen == _collectionGen &&
          !cancelToken.isCancelled &&
          token == manager.token) {
        setState(() {
          collection = value;
          collectionError = null;
        });
      }
    } catch (e) {
      if (_isCancelledError(e)) return;
      if (mounted &&
          !_closing &&
          gen == _collectionGen &&
          !cancelToken.isCancelled &&
          token == manager.token) {
        setState(() => collectionError = '$e');
      }
    }
  }

  Future<void> loadSubject({bool forceRefresh = false}) async {
    _subjectCancelToken?.cancel('superseded');
    final gen = ++_subjectGen;
    final cancelToken = CancelToken();
    _subjectCancelToken = cancelToken;
    final hasUsableSubject = subject != null;
    if (mounted) {
      setState(() {
        subjectError = null;
        if (!hasUsableSubject) subjectLoading = true;
      });
    }
    try {
      var value = await manager.fetchSubject(
        widget.subjectId,
        cancelToken: cancelToken,
        forceRefresh: forceRefresh,
      );
      if (!mounted || _closing || gen != _subjectGen || cancelToken.isCancelled) {
        return;
      }
      setState(() {
        subject = value;
        _subjectLoadedFromApi = true;
        _subjectFromStaleCache = false;
        subjectError = null;
      });
      matcher.setSubject(value);
      _sourceMetadataAvailable = true;
      _scheduleInitialMatch();
    } catch (e) {
      if (_isCancelledError(e)) return;
      if (mounted &&
          !_closing &&
          gen == _subjectGen &&
          !cancelToken.isCancelled) {
        setState(() {
          subjectError = e.toString();
          _sourceMetadataAvailable = true;
        });
        _scheduleInitialMatch();
      }
    } finally {
      if (mounted &&
          !_closing &&
          gen == _subjectGen &&
          !cancelToken.isCancelled) {
        setState(() => subjectLoading = false);
        _scheduleInitialMatch();
        _tryAutoContinue();
      }
    }
  }

  Future<void> loadEpisodes({bool forceRefresh = false}) async {
    _episodesCancelToken?.cancel('superseded');
    final gen = ++_episodesGen;
    final cancelToken = CancelToken();
    _episodesCancelToken = cancelToken;
    final hasCached = episodes.isNotEmpty;
    if (mounted) {
      setState(() {
        episodesError = null;
        if (!hasCached) episodesLoading = true;
      });
    }
    try {
      var all = await manager.fetchEpisodes(
        widget.subjectId,
        cancelToken: cancelToken,
        forceRefresh: forceRefresh,
      );
      if (!mounted ||
          _closing ||
          gen != _episodesGen ||
          cancelToken.isCancelled) {
        return;
      }
      if (all.isNotEmpty || episodes.isEmpty) {
        setState(() {
          episodes = all;
          episodesError = null;
        });
      }
      _tryAutoContinue();
    } catch (e) {
      if (_isCancelledError(e)) return;
      if (mounted &&
          !_closing &&
          gen == _episodesGen &&
          !cancelToken.isCancelled) {
        setState(() => episodesError = e.toString());
        _maybeLoadCurrentSourceEpisodes();
      }
    } finally {
      if (mounted &&
          !_closing &&
          gen == _episodesGen &&
          !cancelToken.isCancelled) {
        setState(() => episodesLoading = false);
        if (episodes.isEmpty) {
          _maybeLoadCurrentSourceEpisodes();
        }
        _tryAutoContinue();
      }
    }
  }

  Future<void> load() async {
    // SWR: hydrate from persistent local cache immediately without waiting for
    // Bangumi network requests, then refresh missing/stale entries in parallel.
    final cachedSubjectFuture = manager.cachedSubject(widget.subjectId);
    final cachedEpisodesFuture = manager.cachedEpisodes(widget.subjectId);
    unawaited(loadCollection());
    final cachedResults = await Future.wait<Object?>([
      cachedSubjectFuture,
      cachedEpisodesFuture,
    ]);
    if (!mounted || _closing) return;
    final cachedS = cachedResults[0] as BangumiCacheEntry<BangumiSubject>?;
    final cachedE =
        cachedResults[1] as BangumiCacheEntry<List<BangumiEpisode>>?;

    var needSubject = true;
    var needEpisodes = true;
    if (cachedS != null && !_subjectLoadedFromApi) {
      setState(() {
        subject = cachedS.value;
        _subjectFromStaleCache = cachedS.stale;
        subjectLoading = false;
      });
      matcher.setSubject(cachedS.value);
      _sourceMetadataAvailable = true;
      _scheduleInitialMatch();
      needSubject = cachedS.stale;
    }
    if (cachedE != null && episodes.isEmpty) {
      setState(() {
        episodes = cachedE.value;
        episodesLoading = false;
      });
      needEpisodes = cachedE.stale;
      _tryAutoContinue();
    }
    await Future.wait([
      if (needSubject) loadSubject(),
      if (needEpisodes) loadEpisodes(),
    ]);
  }

  void syncSources() {
    if (SyncService.syncingSources) return;
    matcher.syncSources(appSubjectVideoSources());
  }

  Widget resultTile(Comic comic, VoidCallback onTap) => Builder(
    builder: (context) => ListTile(
      selected:
          current?.sourceKey == comic.sourceKey && current?.id == comic.id,
      leading: comic.cover.isEmpty
          ? const Icon(PhosphorIconsRegular.filmStrip)
          : SizedBox(
              width: 40,
              height: 56,
              child: AnimatedImage(
                image: CachedImageProvider(
                  comic.cover,
                  sourceKey: comic.sourceKey,
                  cid: comic.id,
                ),
                width: 40,
                height: 56,
              ),
            ),
      title: Text(comic.title),
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.sm),
          color: BangumiTitleMatch.match(allNames, comic.title).matches
              ? context.colorScheme.primaryContainer
              : context.colorScheme.surfaceContainerLow,
        ),
        child: Text(matcher.matchLabel(comic), style: ts.s12),
      ),
      onTap: onTap,
    ),
  );

  Future<void> searchAlias(SubjectSourceRow row) async {
    var keyword = await showOptionsSheet<String>(
      context,
      title: 'Search with alias'.tl,
      options: {for (final name in allNames) name: name},
    );
    if (mounted && keyword != null) {
      await matcher.searchRow(row, keyword: keyword);
    }
  }

  Future<void> searchCustom(SubjectSourceRow row) async {
    await showInputDialog(
      context: context,
      title: 'Custom search keyword'.tl,
      initialValue: row.keyword,
      onConfirm: (value) {
        var keyword = value.trim();
        if (BangumiTitleMatch.searchKeyword(keyword).isEmpty) {
          return 'Enter a search keyword'.tl;
        }
        manager.addCustomAlias(widget.subjectId, keyword);
        matcher.searchRow(row, keyword: keyword);
        return null;
      },
    );
  }

  Future<void> play(
    BangumiEpisode episode, {
    bool retryCached = true,
    Duration? positionOverride,
  }) async {
    if (!canPlayEpisode(episode)) return;
    final eff = effectiveProgress;
    final resumePos = positionOverride ??
        (!eff.isSourceOnly && eff.bangumiNumber == episode.number
            ? eff.resumePosition
            : null);
    var download = SubjectDownloads.find(widget.subjectId, episode.id);
    if (download != null) {
      // Downloaded: played at once, from whichever source it came.
      await App.rootContext.to(
        () => downloadedBangumiPlayer(
          matcher.playbackContext(subject!, episodes, episode.number),
          download,
          position: resumePos,
        ),
      );
      return;
    }
    setState(() {
      playing = true;
      playError = null;
    });
    var candidate = current!;
    var refreshedDetails = matcher.detailsOf(candidate);
    try {
      await openBangumiPlayer(
        context,
        matcher.playbackContext(subject!, episodes, episode.number),
        candidate,
        details: refreshedDetails,
        position: resumePos,
      );
    } catch (e) {
      var recovered = await matcher.recover(
        candidate,
        e,
        retryCached: retryCached,
        hadDetails: refreshedDetails != null,
      );
      if (mounted && recovered != null) {
        setState(() => playing = false);
        await play(
          episode,
          retryCached: false,
          positionOverride: positionOverride,
        );
        return;
      }
      if (mounted) {
        setState(() => playError = e.toString());
        // Also where the episode was tapped, far below the error line.
        context.showMessage(message: e.toString());
      }
    } finally {
      if (mounted) {
        setState(() {
          playing = false;
        });
        matcher.reselectChoice();
      }
    }
  }

  History? get history => HistoryManager().find(
    bangumiHistoryId(widget.subjectId),
    ComicType.bangumi,
  );

  EffectiveWatchProgress get effectiveProgress => manager.effectiveProgress(
    widget.subjectId,
    bangumiEpisodes: episodes,
    chaptersBySource: {
      if (_sourceDetailsKey != null && _sourceEpisodes.isNotEmpty)
        _sourceDetailsKey!: _sourceEpisodes,
    },
  );

  BangumiEpisode? get continueEpisode {
    final eff = effectiveProgress;
    if (eff.isSourceOnly) return null;
    if (eff.bangumiNumber > 0) {
      return BangumiEpisodeNumber.match(episodes, eff.bangumiNumber);
    }
    return episodes.firstOrNull;
  }

  String _continueLabel(EffectiveWatchProgress eff) {
    if (eff.isSourceOnly) {
      final label = eff.sourceLabel ??
          'Episode @ep'.tlParams({'ep': eff.sourceEp ?? 1});
      return '${'Continue'.tl} \u00b7 $label';
    }
    if (eff.bangumiNumber > 0) {
      return '${'Continue'.tl} \u00b7 '
          '${'Episode @ep'.tlParams({'ep': eff.bangumiNumber})}';
    }
    return 'Play'.tl;
  }

  bool isDownloaded(BangumiEpisode episode) =>
      SubjectDownloads.find(widget.subjectId, episode.id) != null;

  /// A downloaded episode plays before any source is matched, also offline.
  bool canPlayEpisode(BangumiEpisode? episode) =>
      canPlay ||
      episode != null && !playing && subject != null && isDownloaded(episode);

  bool get canPlay =>
      current != null &&
      ComicSource.find(current!.sourceKey)?.isEnabled == true &&
      !playing &&
      candidates.any(
        (c) => c.sourceKey == current!.sourceKey && c.id == current!.id,
      ) &&
      (episodes.isNotEmpty || _sourceEpisodes.isNotEmpty);

  String _resolvedSubjectTitle([Comic? active, ComicDetails? details]) {
    final binding = active == null
        ? null
        : manager.bindingOf(active.sourceKey, active.id);
    return resolveDisplayTitle(
      candidates: [
        subject?.displayName,
        widget.initialTitle,
        binding?.displayName,
        history?.title,
        active?.title,
        details?.title,
      ],
      ids: [
        '${widget.subjectId}',
        if (active != null) active.id,
        if (details != null) details.id,
      ],
    );
  }

  Future<void> playSourceChapter(
    int index, {
    Duration? position,
    Comic? candidateOverride,
    ComicDetails? detailsOverride,
    List<VideoEpisode>? chaptersOverride,
  }) async {
    final active = candidateOverride ?? current;
    final details = detailsOverride ?? _sourceDetails;
    final chapters = chaptersOverride ?? _sourceEpisodes;
    if (active == null ||
        details == null ||
        index < 0 ||
        index >= chapters.length) {
      return;
    }
    final h = chapters.toHistory(index);
    final validPos = position != null && position.inSeconds > 0
        ? position
        : null;
    // Bangumi episodes metadata is unavailable (or record is source-only):
    // save strictly to the playback source's own history without forging
    // Bangumi episode IDs.
    await openSourceEpisodePlayer(
      context,
      candidate: active,
      details: details,
      ep: h.ep,
      group: h.group,
      bangumi: null,
      displayTitle: _resolvedSubjectTitle(active, details),
      position: validPos,
    );
  }

  Future<void> _resumeSourceOnly(EffectiveWatchProgress eff) async {
    final key = eff.sourceKey;
    final id = eff.sourceId;
    final ep = eff.sourceEp;
    if (key == null || id == null || ep == null) {
      await pickSource();
      return;
    }
    if (_sourceDetailsKey == (key, id) &&
        _sourceDetails != null &&
        _sourceEpisodes.isNotEmpty) {
      final index = _sourceEpisodes.fromHistory(ep, eff.sourceGroup);
      if (index != null) {
        await playSourceChapter(index, position: eff.resumePosition);
        return;
      }
      if (mounted) {
        context.showMessage(
          message: 'This source has no matching episode. Try switching source.'.tl,
        );
      }
      return;
    }
    final binding = manager.bindingOf(key, id);
    final candidate = Comic(
      binding?.displayName ?? _resolvedSubjectTitle(),
      binding?.image ?? '',
      id,
      null,
      null,
      '',
      key,
      null,
      null,
    );
    try {
      final details = await loadBangumiDetails(candidate);
      if (!mounted || _closing) return;
      final chapters = VideoEpisode.fromDetails(details);
      final index = chapters.fromHistory(ep, eff.sourceGroup);
      if (index == null) {
        context.showMessage(
          message: 'This source has no matching episode. Try switching source.'.tl,
        );
        return;
      }
      await playSourceChapter(
        index,
        position: eff.resumePosition,
        candidateOverride: candidate,
        detailsOverride: details,
        chaptersOverride: chapters,
      );
    } catch (e) {
      if (mounted) context.showMessage(message: e.toString());
    }
  }

  void _tryAutoContinue() {
    if (!_autoContinuePending || _closing) {
      return;
    }
    if (effectiveProgress.isSourceOnly || canPlayEpisode(continueEpisode)) {
      _autoContinuePending = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_closing) {
          continueWatching();
        }
      });
    } else if (!loading && sourcesReady && matcher.allSettled) {
      _autoContinuePending = false;
    }
  }

  void playFirst() {
    var episode = episodes.firstOrNull;
    if (episode != null && canPlayEpisode(episode)) {
      play(episode, positionOverride: Duration.zero);
    } else if (episodes.isEmpty && _sourceEpisodes.isNotEmpty) {
      final active = current;
      final offset = active == null
          ? 0
          : (manager.bindingOf(active.sourceKey, active.id)
                  ?.offsetFor(widget.subjectId) ??
              0);
      var index = findSourceEpisodeIndexByNumber(
        _sourceEpisodes,
        1,
        offset: offset,
      );
      if (index == null) {
        for (var i = 0; i < _sourceEpisodes.length; i++) {
          final ch = _sourceEpisodes[i];
          if (ch.id == null) continue;
          final pos = _sourceEpisodes.toHistory(i).ep;
          if (BangumiEpisodeNumber.of(ch.title, pos) != null) {
            index = i;
            break;
          }
        }
      }
      playSourceChapter(index ?? 0);
    }
  }

  void continueWatching() {
    final eff = effectiveProgress;
    if (eff.isSourceOnly) {
      unawaited(_resumeSourceOnly(eff));
      return;
    }
    if (episodes.isNotEmpty) {
      final episode = eff.bangumiNumber > 0
          ? BangumiEpisodeNumber.match(episodes, eff.bangumiNumber)
          : episodes.firstOrNull;
      if (episode != null && canPlayEpisode(episode)) {
        play(
          episode,
          positionOverride: eff.bangumiNumber == episode.number
              ? eff.resumePosition
              : null,
        );
        return;
      }
      if (eff.bangumiNumber > 0 && mounted) {
        context.showMessage(
          message: 'This source has no matching episode. Try switching source.'.tl,
        );
      }
      return;
    }
    if (_sourceEpisodes.isNotEmpty) {
      if (eff.bangumiNumber > 0) {
        final active = current;
        int? index;
        if (eff.origin == EffectiveProgressOrigin.sourceMapped &&
            active != null &&
            eff.sourceKey == active.sourceKey &&
            eff.sourceId == active.id &&
            eff.sourceEp != null) {
          index = _sourceEpisodes.fromHistory(eff.sourceEp!, eff.sourceGroup);
        }
        final offset = active == null
            ? 0
            : (manager.bindingOf(active.sourceKey, active.id)
                    ?.offsetFor(widget.subjectId) ??
                0);
        index ??= findSourceEpisodeIndexByNumber(
          _sourceEpisodes,
          eff.bangumiNumber,
          offset: offset,
        );
        if (index != null) {
          playSourceChapter(index, position: eff.resumePosition);
          return;
        }
        if (mounted) {
          context.showMessage(
            message: 'This source has no matching episode. Try switching source.'.tl,
          );
          pickSource();
        }
        return;
      }
      playFirst();
    }
  }

  void copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    context.showMessage(message: 'Copied'.tl);
  }

  void showMoreActions() {
    showMenuX(
      App.rootContext,
      Offset(context.width - 16, context.padding.top),
      [
        MenuEntry(
          icon: PhosphorIconsRegular.copy,
          text: 'Copy Title'.tl,
          onClick: () => copy(subject!.displayName),
        ),
        MenuEntry(
          icon: PhosphorIconsRegular.copy,
          text: 'Copy ID'.tl,
          onClick: () => copy('${widget.subjectId}'),
        ),
        MenuEntry(
          icon: PhosphorIconsRegular.link,
          text: 'Copy URL'.tl,
          onClick: () => copy(subject!.url),
        ),
      ],
      title: subject!.displayName,
    );
  }

  Future<void> openCollection() async {
    await showSubPage(
      App.rootContext,
      BangumiPanel(
        sourceKey: current?.sourceKey ?? '',
        id: current?.id ?? '',
        subject: current == null ? subject : null,
        title: subject!.displayName,
        isVideo: true,
      ),
    );
    if (mounted) await loadCollection();
  }

  Future<void> showComments() async {
    await context.to(
      () => BangumiCommentsPage(binding: BangumiBinding.fromSubject(subject!)),
    );
    if (mounted) await loadCollection();
  }

  void viewCover() {
    var subject = this.subject!;
    App.rootContext.to(
      () => Scaffold(
        appBar: Appbar(title: Text(subject.displayName)),
        body: PhotoView(
          imageProvider: CachedImageProvider(subject.image),
          heroAttributes: PhotoViewHeroAttributes(tag: coverHero),
          minScale: PhotoViewComputedScale.contained,
          maxScale: PhotoViewComputedScale.covered * 3,
          backgroundDecoration: BoxDecoration(
            color: context.colorScheme.surface,
          ),
        ),
      ),
    );
  }

  Future<void> pickSource() async {
    await showSubPage(
      App.rootContext,
      SubPage(
        title: 'Playback sources'.tl,
        body: Builder(
          builder: (sheetContext) => ValueListenableBuilder<int>(
            valueListenable: sourceUpdates,
            builder: (context, _, _) => ListView(
              children: sourceList((comic) {
                matcher.select(comic);
                Navigator.pop(sheetContext);
              }),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> download() async {
    final active = current;
    await showSubPage(
      context,
      AnimeCachePage(
        subjectId: widget.subjectId,
        playbackSource: active == null
            ? null
            : (sourceKey: active.sourceKey, id: active.id),
        title:
            subject?.displayName ?? widget.initialTitle ?? 'Episode cache'.tl,
        initialEpisodeId: continueEpisode?.id,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    resolveCoverTint(
      (subject?.image ?? '').isEmpty
          ? null
          : CachedImageProvider(subject!.image),
      Theme.of(context).brightness,
    );
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) return;
        _closing = true;
        _subjectGen++;
        _episodesGen++;
        _collectionGen++;
        _sourceDetailsGen++;
        _subjectCancelToken?.cancel('popped');
        _episodesCancelToken?.cancel('popped');
        _collectionCancelToken?.cancel('popped');
        matcher.stop();
      },
      child: Theme(
        data: posterTheme(Theme.of(context), coverTint),
        child: Builder(builder: _buildPage),
      ),
    );
  }

  Widget _buildPage(BuildContext context) {
    var subject = this.subject;
    final appbarTitle = AppAnimatedVisibility(
      visible: showAppbarTitle,
      child: Text(subject?.displayName ?? widget.initialTitle ?? 'Bangumi'),
    );
    final appbarActions = [
      IconButton(
        icon: const Icon(PhosphorIconsRegular.arrowSquareOut),
        tooltip: 'Open in Bangumi'.tl,
        onPressed: () =>
            launchUrlString('https://bgm.tv/subject/${widget.subjectId}'),
      ),
      if (subject != null)
        IconButton(
          icon: const Icon(PhosphorIconsRegular.dotsThree),
          tooltip: 'More'.tl,
          onPressed: showMoreActions,
        ),
    ];
    final showDescriptionSkeleton =
        subject == null
            ? subjectLoading
            : subjectLoading &&
                  !_subjectLoadedFromApi &&
                  subject.summary.trim().isEmpty;
    final showInfoSkeleton =
        subject == null
            ? subjectLoading
            : subjectLoading &&
                  !_subjectLoadedFromApi &&
                  subject.tags.isEmpty &&
                  subject.platform.isEmpty &&
                  subject.eps == 0;
    return Scaffold(
      floatingActionButton: showFAB
          ? FloatingActionButton(
              onPressed: () => AppMotion.scrollTo(context, scrollController, 0),
              child: const Icon(PhosphorIconsRegular.arrowUp),
            )
          : null,
      body: SkeletonScope(
        active: _hasActiveSkeleton,
        child: Stack(
          children: [
            SmoothCustomScrollView(
              controller: scrollController,
              slivers: <Widget>[
                buildTitleOrSkeleton(subject, context),
                if (subject == null && subjectError != null)
                  SliverToBoxAdapter(
                    child: AppErrorView.inline(
                      message: subjectError!,
                      retry: () => loadSubject(forceRefresh: true),
                    ),
                  ),
                if (subject != null && _subjectFromStaleCache && subjectError != null)
                  SliverToBoxAdapter(
                    child: AppErrorView.inline(
                      message: subjectError!,
                      retry: () => loadSubject(forceRefresh: true),
                    ),
                  ),
                buildActions(context, subject),
                if (collectionError != null)
                  SliverToBoxAdapter(
                    child: AppErrorView.inline(
                      message: collectionError!,
                      retry: loadCollection,
                    ),
                  ),
                if (showDescriptionSkeleton ||
                    (subject != null &&
                        (subject.summary.trim().isNotEmpty ||
                            subjectError != null)))
                  SliverLazyToBoxAdapter(
                    child: SectionCard(
                      icon: PhosphorIconsRegular.note,
                      title: 'Description'.tl,
                      body: SkeletonReveal(
                        loading: showDescriptionSkeleton,
                        placeholder: const DescriptionSkeleton(),
                        child: subject == null
                            ? const SizedBox.shrink()
                            : (subjectError != null &&
                                  subject.summary.trim().isEmpty)
                            ? AppErrorView.inline(
                                message: subjectError!,
                                retry: () => loadSubject(forceRefresh: true),
                              )
                            : DescriptionBody(text: subject.summary),
                      ),
                    ),
                  ),
                if (showInfoSkeleton || subject != null)
                  SliverLazyToBoxAdapter(
                    child: SectionCard(
                      icon: PhosphorIconsRegular.info,
                      title: 'Information'.tl,
                      body: SkeletonReveal(
                        loading: showInfoSkeleton,
                        placeholder: const InformationSkeleton(),
                        child: subject == null
                            ? const SizedBox.shrink()
                            : buildInfoBody(subject, context),
                      ),
                    ),
                  ),
                buildEpisodes(),
                buildSources(),
                SliverPadding(
                  padding: EdgeInsets.only(bottom: context.padding.bottom + 80),
                ),
              ].map((sliver) => SliverAppContentWidth(sliver: sliver)).toList(),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: FloatingDetailsAppBar(
                title: appbarTitle,
                actions: appbarActions,
                solid: showAppbarTitle,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildTitleOrSkeleton(BangumiSubject? subject, BuildContext context) {
    if (subject != null) return buildTitle(subject, context);
    final previewCover =
        widget.initialCoverProvider ??
        ((widget.initialCover ?? '').isEmpty
            ? null
            : CachedImageProvider(widget.initialCover!));
    return SliverLazyToBoxAdapter(
      child: PosterHeader(
        topInset:
            MediaQuery.paddingOf(context).top +
            MediaQuery.textScalerOf(context).scale(56),
        backdrop: previewCover,
        cover: Hero(
          tag: coverHero,
          child: previewCover != null
              ? AnimatedImage(
                  image: previewCover,
                  width: double.infinity,
                  height: double.infinity,
                  fit: BoxFit.cover,
                )
              : SkeletonBox(radius: AppRadius.sm),
        ),
        title: widget.initialTitle != null && widget.initialTitle!.isNotEmpty
            ? SelectableText(
                widget.initialTitle!,
                style: ts.s20.copyWith(fontWeight: FontWeight.w600),
              )
            : const SkeletonLine(widthFactor: 0.78, height: 24),
        details: [
          if (subjectLoading) ...[
            const SkeletonLine(widthFactor: 0.45, height: 14),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                const AppBadge('Bangumi', highlighted: true),
                SkeletonBox(width: 78, height: 22, radius: AppRadius.sm),
                SkeletonBox(width: 64, height: 22, radius: AppRadius.sm),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget buildTitle(BangumiSubject subject, BuildContext context) {
    return SliverLazyToBoxAdapter(
      child: PosterHeader(
        topInset:
            MediaQuery.paddingOf(context).top +
            MediaQuery.textScalerOf(context).scale(56),
        backdrop: subject.image.isEmpty
            ? null
            : CachedImageProvider(subject.image),
        cover: GestureDetector(
          onTap: subject.image.isEmpty ? null : viewCover,
          child: Hero(
            tag: coverHero,
            child: ColoredBox(
              color: context.colorScheme.primaryContainer,
              child: subject.image.isEmpty
                  ? const SizedBox()
                  : AnimatedImage(
                      image: CachedImageProvider(subject.image),
                      width: double.infinity,
                      height: double.infinity,
                    ),
            ),
          ),
        ),
        title: SelectableText(
          subject.displayName,
          style: ts.s20.copyWith(fontWeight: FontWeight.w600),
        ),
        details: [
          if (subject.nameCn.isNotEmpty && subject.name != subject.nameCn)
            SelectableText(
              subject.name,
              style: ts.s14.copyWith(
                color: context.colorScheme.onSurfaceVariant,
              ),
            ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              const AppBadge('Bangumi', highlighted: true),
              if (subject.date.isNotEmpty) AppBadge(subject.date),
              if (subject.score > 0)
                AppBadge('${'Score'.tl}: ${subject.score.toStringAsFixed(1)}'),
            ],
          ),
        ],
      ),
    );
  }

  void onFavoritesChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void openLocalFavorites() async {
    var subject = this.subject;
    if (subject == null) {
      return;
    }
    await showLocalFavoritePanel(
      App.rootContext,
      bangumiSubjectFavorite(subject),
    );
    onFavoritesChanged();
  }

  void quickFavorite() {
    var subject = this.subject;
    var folder = appdata.settings['quickFavorite'];
    if (subject == null || folder is! String) {
      return;
    }
    LocalFavoritesManager().addComic(folder, bangumiSubjectFavorite(subject));
    App.rootContext.showMessage(message: 'Added'.tl);
  }

  Widget buildActions(BuildContext context, BangumiSubject? subject) {
    var mobile = context.width < changePoint;
    var progress = effectiveProgress;
    var hasHistory = progress.hasProgress;
    var hasSubject = subject != null;
    var canContinue = progress.isSourceOnly || canPlayEpisode(continueEpisode) || canPlay;
    var continueDownloaded = !canPlay && canPlayEpisode(continueEpisode);
    final playLoading =
        playing ||
        (!canPlay &&
            !continueDownloaded &&
            !progress.isSourceOnly &&
            (episodesLoading ||
                _sourceDetailsLoading ||
                _waitingForInitialMatch ||
                sources.any((s) => s.loading)));
    var playLabel = _continueLabel(progress);
    return SliverLazyToBoxAdapter(
      child: Column(
        children: [
          Builder(
            builder: (context) {
              final actions = <Widget>[
                if (hasHistory && !mobile)
                  ActionPill(
                    primary: true,
                    icon: const Icon(PhosphorIconsRegular.play),
                    text: playLabel,
                    onPressed: canContinue ? continueWatching : pickSource,
                    disabled: playLoading || (!hasSubject && !canContinue),
                    isLoading: playLoading,
                    showLoadingIndicator: false,
                  ),
                if (!mobile || hasHistory)
                  ActionPill(
                    primary: !hasHistory,
                    icon: const Icon(PhosphorIconsRegular.playCircle),
                    text: 'Play'.tl,
                    onPressed: canPlayEpisode(episodes.firstOrNull) || canPlay
                        ? playFirst
                        : pickSource,
                    disabled: playLoading || (!hasSubject && !canPlay),
                    isLoading: playLoading,
                    showLoadingIndicator: false,
                  ),
                // Narrow layouts have a Download button below these instead.
                if (!mobile)
                  ActionPill(
                    icon: const Icon(PhosphorIconsRegular.downloadSimple),
                    text: 'Download'.tl,
                    disabled: !hasSubject,
                    onPressed: hasSubject ? download : null,
                  ),
                ActionPill(
                  icon: const Icon(PhosphorIconsRegular.heart),
                  activeIcon: const Icon(PhosphorIconsFill.heart),
                  isActive: LocalFavoritesManager().isExist(
                    bangumiHistoryId(widget.subjectId),
                    ComicType.bangumi,
                  ),
                  text: 'Favorite'.tl,
                  disabled: !hasSubject,
                  onPressed: hasSubject ? openLocalFavorites : null,
                  onLongPressed: hasSubject ? quickFavorite : null,
                ),
                ActionPill(
                  icon: const Icon(PhosphorIconsRegular.clock),
                  activeIcon: const Icon(PhosphorIconsFill.clock),
                  isActive: WatchLater().contains(
                    bangumiHistoryId(widget.subjectId),
                    ComicType.bangumi,
                  ),
                  text: 'Watch Later'.tl,
                  disabled: !hasSubject,
                  onPressed: hasSubject
                      ? () => toggleWatchLater(
                          WatchLaterItem(
                            id: bangumiHistoryId(widget.subjectId),
                            type: ComicType.bangumi,
                            title: subject.displayName,
                            subtitle: subject.platform,
                            cover: subject.image,
                          ),
                        )
                      : null,
                ),
                ActionPill(
                  icon: const Icon(PhosphorIconsRegular.bookmarkSimple),
                  activeIcon: const Icon(PhosphorIconsFill.bookmarkSimple),
                  isActive: collection != null,
                  text: 'Bangumi collection and progress'.tl,
                  disabled: !hasSubject,
                  onPressed: hasSubject ? openCollection : null,
                ),
                ActionPill(
                  icon: const Icon(PhosphorIconsRegular.chatCircleText),
                  text: 'Subject short reviews'.tl,
                  disabled: !hasSubject,
                  onPressed: hasSubject ? showComments : null,
                ),
                ActionPill(
                  icon: const Icon(PhosphorIconsRegular.televisionSimple),
                  activeIcon: const Icon(PhosphorIconsRegular.screencast),
                  isActive: current != null,
                  text:
                      ComicSource.find(current?.sourceKey ?? '')?.name ??
                      'Playback sources'.tl,
                  disabled: !hasSubject && !sourcesReady && sources.isEmpty,
                  onPressed: pickSource,
                ),
                ActionPill(
                  icon: const Icon(PhosphorIconsRegular.shareNetwork),
                  text: 'Share'.tl,
                  disabled: !hasSubject,
                  onPressed: hasSubject
                      ? () => Share.shareText(
                          '${subject.displayName}\n${subject.url}',
                        )
                      : null,
                ),
              ];
              return DetailActions(
                actions: actions,
                compact: mobile,
                onDownload: hasSubject ? download : null,
                onStart: canContinue ? continueWatching : null,
                startLabel: playLabel,
                loading: playLoading || (!hasSubject && !canContinue),
                showLoadingIndicator: false,
              );
            },
          ),
          if (progress.hasProgress)
            DetailProgressCard(
              video: true,
              position: progress.position,
              total: progress.duration,
              description: progress.history?.description ??
                  progress.sourceLabel ??
                  '',
              onTap: canContinue ? continueWatching : null,
            ),
          if (playError != null) AppErrorView.inline(message: playError!),
          if (playError != null)
            TextButton.icon(
              onPressed: pickSource,
              icon: const Icon(PhosphorIconsRegular.arrowsLeftRight),
              label: Text('Switch source'.tl),
            ),
        ],
      ).paddingTop(4),
    );
  }

  Widget buildInfoBody(BangumiSubject subject, BuildContext context) {
    var tags = List<BangumiTag>.of(subject.tags)
      ..sort((a, b) {
        var count = b.count.compareTo(a.count);
        return count != 0 ? count : a.name.compareTo(b.name);
      });
    Widget tag(String text, {VoidCallback? onTap}) {
      if (onTap == null) return AppTag(label: text);
      return AppTag(
        label: text,
        onTap: onTap,
        onLongPress: () => copy(text),
        onSecondaryTapDown: (details) =>
            showMenuX(context, details.globalPosition, [
              MenuEntry(
                icon: PhosphorIconsRegular.eye,
                text: 'View'.tl,
                onClick: onTap,
              ),
              MenuEntry(
                icon: PhosphorIconsRegular.copy,
                text: 'Copy'.tl,
                onClick: () => copy(text),
              ),
            ], title: subject.displayName),
      );
    }

    (String?, Widget) infoRow(String label, List<Widget> values) =>
        (label, Wrap(spacing: 8, runSpacing: 8, children: values));
    (String?, Widget) row(String label, String value) =>
        infoRow(label, [tag(value)]);
    return DetailInformation(
      rows: [
        if (subject.score > 0)
          (
            null,
            Row(
              children: [
                StarRating(value: subject.score / 2, size: 24),
                const SizedBox(width: 8),
                Text(subject.score.toStringAsFixed(1)),
              ],
            ),
          ),
        if (subject.platform.isNotEmpty) row('Platform'.tl, subject.platform),
        if (subject.date.isNotEmpty) row('Air date'.tl, subject.date),
        if (subject.eps > 0) row('Episodes'.tl, '${subject.eps}'),
        if (subject.rank > 0) row('Ranking'.tl, '#${subject.rank}'),
        if (tags.isNotEmpty)
          infoRow('Tags'.tl, [
            for (var value in tags.take(10))
              tag(
                value.name,
                onTap: () => context.to(
                  () => BangumiSearchPage(keyword: value.name),
                ),
              ),
          ]),
      ],
    );
  }

  Widget buildEpisodes() {
    var progress = effectiveProgress;
    final selected = episodes.indexWhere(
      (episode) => progress.bangumiNumber == episode.number,
    );
    final selectedIndex = selected < 0
        ? null
        : (reverseEpisodes ? episodes.length - selected - 1 : selected);
    final active = current;
    final activeOffset = active == null
        ? 0
        : (manager.bindingOf(active.sourceKey, active.id)
                ?.offsetFor(widget.subjectId) ??
            0);
    final activeHistory = active == null
        ? null
        : HistoryManager().find(active.id, ComicType.fromKey(active.sourceKey));
    final selectedSourceIndex = episodes.isEmpty && _sourceEpisodes.isNotEmpty
        ? (progress.sourceKey == active?.sourceKey &&
                  progress.sourceId == active?.id &&
                  progress.sourceEp != null
              ? _sourceEpisodes.fromHistory(
                  progress.sourceEp!,
                  progress.sourceGroup,
                )
              : (progress.bangumiNumber > 0
                    ? findSourceEpisodeIndexByNumber(
                        _sourceEpisodes,
                        progress.bangumiNumber,
                        offset: activeOffset,
                      )
                    : null))
        : null;
    return SliverSectionCard(
      icon: PhosphorIconsRegular.listNumbers,
      title: 'Episodes'.tl,
      collapseKey: 'chapters',
      leadingActions: [
        IconButton(
          tooltip: 'Order'.tl,
          iconSize: 20,
          color: context.colorScheme.onSurfaceVariant,
          visualDensity: VisualDensity.compact,
          icon: Transform.flip(
            flipY: reverseEpisodes,
            child: const Icon(PhosphorIconsRegular.sortAscending),
          ),
          onPressed: () => setState(() => reverseEpisodes = !reverseEpisodes),
        ),
      ],
      slivers: [
        if (episodesLoading && episodes.isEmpty)
          const SliverToBoxAdapter(child: EpisodesSkeleton())
        else if (episodes.isNotEmpty) ...[
          if (episodesError != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppErrorView.inline(
                  message: episodesError!,
                  retry: () => loadEpisodes(forceRefresh: true),
                ),
              ),
            ),
          _SliverReveal(
            sliver: SliverEpisodeGrid(
              count: episodes.length,
              allLabelsShort: false,
              selectedIndex: selectedIndex,
              itemBuilder: (index) {
                final episode =
                    episodes[reverseEpisodes
                        ? episodes.length - index - 1
                        : index];
                final name = episode.nameCn.isEmpty
                    ? episode.name
                    : episode.nameCn;
                var title = 'Episode @ep'.tlParams({'ep': episode.number});
                if (name.isNotEmpty) {
                  title += ' \u00b7 $name';
                }
                return EpisodeGridItem(
                  label: title,
                  selected: progress.bangumiNumber == episode.number,
                  watched: progress.watched.contains(episode.number),
                  downloaded: isDownloaded(episode),
                  onTap: canPlayEpisode(episode) ? () => play(episode) : null,
                );
              },
            ),
          ),
        ] else ...[
          if (episodesError != null)
            SliverToBoxAdapter(
              child: AppErrorView.inline(
                message: episodesError!,
                retry: () => loadEpisodes(forceRefresh: true),
              ),
            ),
          if (_sourceDetailsLoading)
            const SliverToBoxAdapter(child: EpisodesSkeleton())
          else if (_sourceEpisodes.isNotEmpty)
            _SliverReveal(
              sliver: SliverEpisodeGrid(
                count: _sourceEpisodes.length,
                allLabelsShort: false,
                selectedIndex: selectedSourceIndex == null
                    ? null
                    : (reverseEpisodes
                          ? _sourceEpisodes.length - selectedSourceIndex - 1
                          : selectedSourceIndex),
                itemBuilder: (index) {
                  final i = reverseEpisodes
                      ? _sourceEpisodes.length - index - 1
                      : index;
                  final chapter = _sourceEpisodes[i];
                  final isSelected = selectedSourceIndex == i;
                  final historyKey = _sourceEpisodes.historyKey(i);
                  final isWatched =
                      activeHistory?.readEpisode.contains(historyKey) == true;
                  return EpisodeGridItem(
                    label: chapter.title,
                    selected: isSelected,
                    watched: isWatched,
                    onTap: () => playSourceChapter(
                      i,
                      position: isSelected ? progress.resumePosition : null,
                    ),
                  );
                },
              ),
            )
          else if (_sourceDetailsError != null)
            SliverToBoxAdapter(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppErrorView.inline(
                    message: _sourceDetailsError!,
                    retry: () => _maybeLoadCurrentSourceEpisodes(force: true),
                  ),
                  TextButton.icon(
                    onPressed: pickSource,
                    icon: const Icon(PhosphorIconsRegular.arrowsLeftRight),
                    label: Text('Switch source'.tl),
                  ),
                ],
              ),
            )
          else if (episodesError == null)
            SliverToBoxAdapter(child: AppEmptyView.inline('No results'.tl))
          else
            SliverToBoxAdapter(
              child: TextButton.icon(
                onPressed: pickSource,
                icon: const Icon(PhosphorIconsRegular.arrowsLeftRight),
                label: Text('Switch source'.tl),
              ),
            ),
        ],
      ],
    );
  }

  Widget sourceCard(SubjectSourceRow row, void Function(Comic) onPick) {
    if (!row.source.isPlaybackSupported) {
      return AppCard(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: ListTile(
          enabled: false,
          leading: const Icon(PhosphorIconsRegular.televisionSimple),
          title: Text(row.source.name),
          subtitle: Text(
            'Web page sniffing is not supported on Linux; this source is unavailable'
                .tl,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
    }
    var chosen = row.chosen;
    return _PlaySourceCard(
      key: ValueKey(row.source.key),
      row: row,
      playing:
          current?.sourceKey == row.source.key && current?.id == chosen?.id,
      match: chosen == null ? null : matcher.matchLabel(chosen),
      matches:
          chosen != null &&
          BangumiTitleMatch.match(allNames, chosen.title).matches,
      onSelect: chosen == null ? null : () => onPick(chosen),
      onRetry: () => matcher.searchRow(row),
      details: () => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (row.keyword.isNotEmpty)
            Text(
              'Search keyword: @keyword'.tlParams({'keyword': row.keyword}),
              style: ts.s12.copyWith(
                color: context.colorScheme.onSurfaceVariant,
              ),
            ).paddingHorizontal(16),
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: () => matcher.searchRow(row),
                icon: const Icon(PhosphorIconsRegular.arrowClockwise, size: 18),
                label: Text('Retry'.tl),
              ),
              TextButton.icon(
                onPressed: () => searchAlias(row),
                icon: const Icon(PhosphorIconsRegular.translate, size: 18),
                label: Text('Search with alias'.tl),
              ),
              TextButton.icon(
                onPressed: () => searchCustom(row),
                icon: const Icon(PhosphorIconsRegular.pencilSimple, size: 18),
                label: Text('Custom search keyword'.tl),
              ),
            ],
          ).paddingHorizontal(8),
          Text(
            'All results (@n)'.tlParams({'n': row.results.length}),
            style: ts.s12.copyWith(color: context.colorScheme.onSurfaceVariant),
          ).paddingHorizontal(16),
          if (row.results.isEmpty)
            row.loading
                ? const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SourceResultTileSkeleton(),
                      SourceResultTileSkeleton(),
                    ],
                  )
                : AppEmptyView.inline('No results'.tl),
          for (var comic in row.results) resultTile(comic, () => onPick(comic)),
        ],
      ),
    );
  }

  List<Widget> sourceList(void Function(Comic) onPick) {
    var unmatched = sources.where(
      (row) =>
          row.source.isPlaybackSupported && row.chosen == null && !row.loading,
    );
    return [
      SectionCard(
        icon: PhosphorIconsRegular.televisionSimple,
        title: 'Playback sources'.tl,
        bodyPadding: const EdgeInsets.symmetric(vertical: 8),
        actions: [
          TextButton.icon(
            onPressed: () {
              for (var row in sources) {
                matcher.searchRow(row);
              }
            },
            icon: const Icon(PhosphorIconsRegular.arrowClockwise, size: 18),
            label: Text('Rematch sources'.tl),
          ),
          Text(
            '${sources.where((row) => row.chosen != null).length}/${sources.length}',
            style: ts.s12.copyWith(color: context.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(width: 8),
        ],
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (sources.isEmpty)
              if (subjectLoading || _waitingForInitialMatch) ...[
                const SourceCardSkeleton(),
                const SourceCardSkeleton(),
              ] else
                AppCard(
                  child: ListTile(title: Text('Please add some sources'.tl)),
                ),
            for (var row in sources.where(
              (row) => !row.source.isPlaybackSupported,
            ))
              sourceCard(row, onPick),
            for (var row in sources.where(
              (row) => row.source.isPlaybackSupported && row.chosen != null,
            ))
              sourceCard(row, onPick),
            for (var row in sources.where(
              (row) =>
                  row.source.isPlaybackSupported &&
                  row.chosen == null &&
                  row.loading,
            ))
              sourceCard(row, onPick),
            if (unmatched.isNotEmpty)
              _UnmatchedSources(
                expanded: unmatchedExpanded,
                count: unmatched.length,
                onToggle: () {
                  setState(() => unmatchedExpanded = !unmatchedExpanded);
                  sourceUpdates.value++;
                },
                children: () => [
                  for (var row in unmatched) sourceCard(row, onPick),
                ],
              ),
          ],
        ),
      ),
    ];
  }

  Widget buildSources() {
    return SliverToBoxAdapter(
      child: Column(children: sourceList(matcher.select)),
    );
  }
}

class _PlaySourceCard extends StatefulWidget {
  const _PlaySourceCard({
    super.key,
    required this.row,
    required this.playing,
    required this.match,
    required this.matches,
    required this.onSelect,
    required this.onRetry,
    required this.details,
  });

  final SubjectSourceRow row;
  final bool playing, matches;
  final String? match;
  final VoidCallback? onSelect;
  final VoidCallback onRetry;
  final Widget Function() details;

  @override
  State<_PlaySourceCard> createState() => _PlaySourceCardState();
}

class _PlaySourceCardState extends State<_PlaySourceCard> {
  bool expanded = false;

  void toggle() {
    setState(() => expanded = !expanded);
  }

  @override
  Widget build(BuildContext context) {
    var row = widget.row;
    var chosen = row.chosen;
    var colors = context.colorScheme;
    // Sites behind a Cloudflare challenge work once it is passed in a webview.
    var cloudflare = chosen == null && row.error != null && !row.loading
        ? CloudflareException.fromString(row.error!)
        : null;
    return AppCard(
      highlighted: widget.playing,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        children: [
          InkWell(
            onTap: widget.onSelect ?? toggle,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  if (chosen != null && chosen.cover.isNotEmpty)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      child: AnimatedImage(
                        image: CachedImageProvider(
                          chosen.cover,
                          sourceKey: chosen.sourceKey,
                          cid: chosen.id,
                        ),
                        width: 40,
                        height: 56,
                      ),
                    )
                  else
                    const AppIconBox(PhosphorIconsRegular.televisionSimple),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          row.source.name,
                          style: ts.s16.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        if (row.loading && chosen == null && row.error == null)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 2),
                            child: SkeletonLine(widthFactor: 0.65, height: 12),
                          )
                        else
                          Text(
                            chosen?.title ??
                                (cloudflare != null
                                    ? 'Cloudflare verification required'.tl
                                    : row.error) ??
                                (row.onlyWithoutChineseSubtitles
                                    ? 'Only releases without Chinese subtitles'
                                          .tl
                                    : 'No matching result'.tl),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: ts.s12.copyWith(
                              color: chosen == null && row.error != null
                                  ? colors.error
                                  : colors.onSurfaceVariant,
                            ),
                          ),
                        if (widget.match != null || widget.playing) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              if (widget.match != null)
                                AppBadge(
                                  widget.match!,
                                  highlighted: widget.matches,
                                ),
                              if (widget.playing)
                                AppBadge('Playing'.tl, highlighted: true),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (row.loading)
                    const Padding(
                      padding: EdgeInsets.all(10),
                      child: SkeletonBox(
                        width: 20,
                        height: 20,
                        radius: AppRadius.pill,
                      ),
                    )
                  else if (cloudflare != null)
                    FilledButton.tonal(
                      onPressed: () =>
                          passCloudflare(cloudflare, widget.onRetry),
                      child: Text('Verify'.tl),
                    )
                  else
                    IconButton(
                      tooltip: expanded ? 'Collapse'.tl : 'Expand'.tl,
                      onPressed: toggle,
                      icon: AnimatedChevron(expanded: expanded),
                    ),
                ],
              ),
            ),
          ),
          CollapsibleBody(
            expanded: expanded,
            builder: (context) => widget.details(),
          ),
        ],
      ),
    );
  }
}

class _SliverReveal extends StatefulWidget {
  const _SliverReveal({required this.sliver});

  final Widget sliver;

  @override
  State<_SliverReveal> createState() => _SliverRevealState();
}

class _SliverRevealState extends State<_SliverReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppDuration.overlay,
  );
  late final Animation<double> _opacity = CurvedAnimation(
    parent: _controller,
    curve: AppCurves.fade,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final duration = AppDuration.fade(context, AppDuration.overlay);
    if (duration == Duration.zero) {
      _controller.value = 1.0;
    } else {
      _controller.duration = duration;
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SliverFadeTransition(opacity: _opacity, sliver: widget.sliver);
  }
}

class _UnmatchedSources extends StatefulWidget {
  const _UnmatchedSources({
    required this.expanded,
    required this.count,
    required this.onToggle,
    required this.children,
  });

  final bool expanded;
  final int count;
  final VoidCallback onToggle;
  final List<Widget> Function() children;

  @override
  State<_UnmatchedSources> createState() => _UnmatchedSourcesState();
}

class _UnmatchedSourcesState extends State<_UnmatchedSources> {
  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTile(
        title: Text(
          'Unmatched sources (@n)'.tlParams({'n': widget.count}),
          style: ts.s14.copyWith(fontWeight: FontWeight.w600),
        ),
        trailing: AnimatedChevron(expanded: widget.expanded),
        onTap: widget.onToggle,
      ),
      CollapsibleBody(
        expanded: widget.expanded,
        builder: (context) => Column(children: widget.children()),
      ),
    ],
  );
}
