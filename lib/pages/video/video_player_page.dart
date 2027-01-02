import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/window_frame.dart';
import 'package:venera/foundation/animeko/animeko_source.dart';
import 'package:venera/foundation/animeko/rss_preferences.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_page_route.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/bangumi/bangumi.dart';
import 'package:venera/foundation/bangumi/release_lines.dart';
import 'package:venera/foundation/bangumi/playback_context.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/danmaku/bilibili_danmaku_api.dart';
import 'package:venera/foundation/danmaku/danmaku_match_memory.dart';
import 'package:venera/foundation/danmaku/danmaku_provider.dart'
    show BilibiliDanmakuProvider, BilibiliEpisodeLookup;
import 'package:venera/foundation/danmaku/danmaku_session.dart';
import 'package:venera/foundation/duration_records.dart';
import 'package:venera/foundation/reading_activity.dart';
import 'package:venera/foundation/bangumi/work_subject.dart';
import 'package:venera/foundation/video/episode_playback_signals.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/bangumi/episode_correspondence.dart';
import 'package:venera/foundation/video/download_identity.dart';
import 'package:venera/foundation/video/subject_downloads.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/torrent/torrent_streamer.dart';
import 'package:venera/foundation/video/episode_playback.dart';
import 'package:venera/foundation/video/video_episode.dart';
import 'package:venera/foundation/video/watch_progress.dart';
import 'package:venera/foundation/video/anime4k.dart';
import 'package:venera/foundation/video/play_info_source.dart';
import 'package:venera/foundation/video/player_service.dart';
import 'package:venera/foundation/video/now_playing.dart';
import 'package:venera/foundation/video/resolution_label.dart';
import 'package:venera/foundation/video/stream_lease.dart';
import 'package:venera/foundation/video/system_subtitle_fonts.dart';
import 'package:venera/foundation/video/playback_event_scope.dart';
import 'package:venera/foundation/video/playback_session.dart';
import 'package:venera/pages/video/danmaku_icon.dart';
import 'package:venera/pages/video/danmaku_overlay.dart';
import 'package:venera/pages/video/danmaku_sheet.dart';
import 'package:venera/pages/comments/comments.dart';
import 'package:venera/pages/video/episode_comments.dart';
import 'package:venera/pages/video/bilibili_episode_comments.dart';
import 'package:venera/pages/video/playback_levels.dart';
import 'package:venera/pages/video/video_controls.dart';
import 'package:venera/pages/video/anime4k_picker.dart';
import 'package:venera/pages/video/bt_episode_list.dart';
import 'package:venera/pages/bangumi/bangumi_play.dart';
import 'package:venera/pages/bangumi/bangumi_panel.dart';
import 'package:venera/pages/watch_later_page.dart'
    show showWatchLaterStartedToast;
import 'package:venera/pages/bangumi/bangumi_subject_page.dart';
import 'package:venera/utils/translations.dart';
import 'package:venera/pages/bangumi/bangumi_sync_message.dart';
import 'package:window_manager/window_manager.dart';

export 'package:venera/foundation/video/video_episode.dart';

/// Plays the episodes of a video source.
class VideoPlayerPage extends StatefulWidget {
  const VideoPlayerPage({
    super.key,
    required this.sourceKey,
    required this.details,
    this.initialEp,
    this.initialGroup,
    this.history,
    this.bangumi,
    this.displayTitle,
    this.initialPosition,
    this.startFullscreen = false,
  });

  final String sourceKey;

  final ComicDetails details;

  /// Episode to start with, 1-based. Counted within [initialGroup] if it is
  /// set, otherwise over all episodes. Defaults to the episode in the
  /// history.
  final int? initialEp;

  final int? initialGroup;

  /// Updated while playing. Loaded from [HistoryManager] if null.
  final History? history;

  final BangumiPlaybackContext? bangumi;

  /// Human-readable title override for degraded playback when [bangumi] is
  /// absent and the source's `details.title` may be a bare numeric ID.
  final String? displayTitle;

  final Duration? initialPosition;

  final bool startFullscreen;

  /// Creates the media_kit player.
  @visibleForTesting
  static PlayerService Function() createPlayer = PlayerService.create;

  @override
  State<VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends State<VideoPlayerPage>
    implements SessionParticipant {
  @override
  SessionMap get updateLocation {
    final ep = episodes.toHistory(current);
    final position =
        playback.currentValidPosition ??
        active?.currentPosition ??
        initialPosition ??
        Duration.zero;
    if (active != null &&
        (playback.canSaveCurrentPosition || playback.pendingSeek != null)) {
      saveHistory(position: position, sync: true);
    }
    return {
      'kind': 'video',
      if (bangumi case final context?) ...{
        'subject': context.subject.id,
        'number': context.number,
      },
      'source': sourceKey,
      'id': details.id,
      'ep': ep.ep,
      'group': ep.group,
      'milliseconds': position.inMilliseconds,
      'stream': playInfo?.sources.elementAtOrNull(sourceIndex)?.name,
    };
  }

  /// 跨集播放: what is played and every way it changes.
  late final playback = EpisodePlayback(
    sourceKey: widget.sourceKey,
    details: widget.details,
    bangumi: widget.bangumi,
    initialPosition: widget.initialPosition,
    engines: _PlaybackEngines(this),
    loadTarget: loadBangumiTarget,
    resumeAt: (index) => watchProgress.resumeAt(index),
    saveProgress: saveHistory,
    lastDuration: () => duration,
    autoSwitch: () => autoSwitch,
    startupLimit: () {
      var seconds = appdata.settings['videoAutoSwitchTimeout'];
      return Duration(seconds: seconds is int ? seconds : 20);
    },
    preferredStream: (sourceKey, videoId) =>
        _takeRestoredStream(sourceKey, videoId) ??
        AnimePlaybackMemory.readStream(
          appdata.implicitData,
          LineMemory.key(sourceKey, videoId),
        ),
    onStreamPicked: (sourceKey, videoId, streamName) {
      AnimePlaybackMemory.rememberStream(
        appdata.implicitData,
        LineMemory.key(sourceKey, videoId),
        streamName,
      );
      appdata.writeImplicitData();
    },
    onEvent: onEpisodeEvent,
  );

  bool _restoredStreamRead = false;
  String? _takeRestoredStream(String key, String id) {
    if (_restoredStreamRead ||
        key != widget.sourceKey ||
        id != widget.details.id) {
      return null;
    }
    _restoredStreamRead = true;
    return RestoredLocation.of(context)['stream'] as String?;
  }

  String get _animeMemoryKey {
    final subjectId =
        bangumi?.subject.id ?? WorkSubject().of(sourceKey, details.id)?.id;
    return subjectId != null
        ? bangumiHistoryId(subjectId)
        : LineMemory.key(sourceKey, details.id);
  }

  String get sourceKey => playback.sourceKey;
  ComicDetails get details => playback.details;
  List<VideoEpisode> get episodes => playback.episodes;
  BangumiPlaybackContext? get bangumi => playback.bangumi;
  Duration? get initialPosition => playback.initialPosition;
  int contentTab = 0;
  bool _visitedComments = false;
  bool _showBilibiliComments = false;

  ComicSource? get source => playback.source;

  EpisodeCorrespondence get correspondence => playback.correspondence;

  ReleaseChapterMap? get btReleases => correspondence.releases;

  /// The media_kit player.
  PlayerService? player;

  PlayerService? listenedPlayer;

  PlayerService? get active => playback.active as PlayerService?;
  VideoPlayInfo? get playInfo => playback.playInfo;
  int get sourceIndex => playback.streamIndex;
  bool get isLoading => playback.isLoading;
  String? get error => playback.error;
  bool get started => playback.started;
  Duration get openedAt => playback.openedAt;
  StreamLease? get lease => playback.lease;

  String? engineError;

  final subscriptions = <StreamSubscription>[];

  int get current => playback.current;

  final _playbackEvents = PlaybackEventScope();

  late final nowPlaying = NowPlaying(onCommand: onNowPlayingCommand);
  Timer? nowPlayingTimer;
  int nowPlayingToken = 0;
  bool nowPlayingDisposed = false;

  void refreshNowPlaying({Duration? position}) {
    if (nowPlayingDisposed || !nowPlaying.isSupported) {
      return;
    }
    nowPlayingTimer?.cancel();
    final p = active;
    final token = ++nowPlayingToken;
    if (p == null) {
      return;
    }
    if (p.isPlaying) {
      nowPlayingTimer = Timer(const Duration(seconds: 5), () {
        refreshNowPlaying();
      });
    }
    final state = NowPlayingState(
      title: bangumi != null ? bangumiEpisodeTitle : episodeLabel(episode),
      artist: pageTitle,
      duration: p.currentDuration,
      position: position ?? p.currentPosition,
      playing: p.isPlaying,
      speed: p.currentRate,
      canPrevious: hasPrevious,
      canNext: hasNext,
    );
    unawaited(updateNowPlayingArtwork(state, p, token));
  }

  Future<void> updateNowPlayingArtwork(
    NowPlayingState state,
    PlayerService p,
    int token,
  ) async {
    String? path;
    try {
      final subject = bangumi?.subject;
      final cover = subject?.image ?? details.cover;
      if (cover.startsWith('file://')) {
        final file = File(cover.substring(7));
        if (await file.exists()) {
          path = file.path;
        }
      } else if (cover.isNotEmpty) {
        // Use the same key as ImageDownloader.loadThumbnail; never fetch.
        final key = subject != null
            ? '$cover@null'
            : '$cover@$sourceKey@${details.id}';
        path = (await CacheManager().findCache(key))?.path;
      }
    } catch (e) {
      Log.info('Video', 'Now Playing cover unavailable: $e');
    }
    if (nowPlayingDisposed ||
        !mounted ||
        token != nowPlayingToken ||
        !identical(active, p)) {
      return;
    }
    await nowPlaying.update(
      NowPlayingState(
        title: state.title,
        artist: state.artist,
        duration: state.duration,
        position: state.position,
        playing: state.playing,
        speed: state.speed,
        canPrevious: state.canPrevious,
        canNext: state.canNext,
        artworkPath: path,
      ),
    );
  }

  Future<void> onNowPlayingCommand(String name, double? position) async {
    if (!mounted || nowPlayingDisposed) {
      return;
    }
    if (name == 'next' && hasNext) {
      await playback.move(1);
      return;
    }
    if (name == 'previous' && hasPrevious) {
      await playback.move(-1);
      return;
    }
    final p = active;
    if (p == null) {
      return;
    }
    switch (name) {
      case 'play':
        await p.play();
      case 'pause':
        await p.pause();
      case 'toggle':
        await p.playOrPause();
      case 'seek' || 'forward' || 'backward':
        final seconds = name == 'seek'
            ? position
            : p.currentPosition.inMicroseconds /
                      Duration.microsecondsPerSecond +
                  (name == 'forward' ? 10 : -10);
        if (seconds == null || !seconds.isFinite) {
          return;
        }
        var target = Duration(
          microseconds: (seconds * Duration.microsecondsPerSecond).round(),
        );
        if (target < Duration.zero) {
          target = Duration.zero;
        }
        if (p.currentDuration > Duration.zero && target > p.currentDuration) {
          target = p.currentDuration;
        }
        danmaku.seek(target);
        playback.notifySeek(target);
        try {
          await p.seek(target);
        } catch (_) {
          playback.cancelPendingSeek(target);
          rethrow;
        }
        refreshNowPlaying(position: target);
        return;
    }
    refreshNowPlaying();
  }

  bool get autoSwitch => appdata.settings['videoAutoSwitch'] != false;

  double rate = 1.0;

  PlayerTracks tracks = PlayerTracks.empty;

  /// Read by the player controls, which keep their own state: refreshed
  /// after every build of this page.
  late final controls = ValueNotifier<PlayerControls>(buildControls());

  late final _danmakuMemory = DanmakuMatchMemory(
    appdata.implicitData,
    save: appdata.writeImplicitData,
  );
  late final _bilibiliProvider = BilibiliDanmakuProvider(BilibiliDanmakuApi());
  late final _bilibiliEpisodes = BilibiliEpisodeLookup(
    _bilibiliProvider,
    _danmakuMemory,
  );

  late final danmaku = DanmakuSession(
    (message) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.showMessage(message: message);
        }
      });
    },
    bilibiliProvider: _bilibiliProvider,
    memory: _danmakuMemory,
  );

  var _danmakuOverlayKey = GlobalKey<VideoDanmakuOverlayState>();
  int _lastDanmakuSeek = -1;
  int _lastDanmakuRevision = -1;
  int _airborneGeneration = 0;
  Duration? _airborneUndo;
  Timer? _airborneTimer;
  bool _airborneSeeking = false;

  bool get _canUseAirborne {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return mounted &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed) &&
        started &&
        !isLocked &&
        !playback.switching &&
        !playback.recovering &&
        error == null &&
        danmaku.enabled &&
        !danmaku.loading;
  }

  void updateDanmakuControls() {
    if (mounted) {
      if (_lastDanmakuSeek != danmaku.seekRevision ||
          _lastDanmakuRevision != danmaku.revision ||
          !danmaku.enabled ||
          danmaku.loading) {
        _clearAirborneNotice();
      }
      _lastDanmakuSeek = danmaku.seekRevision;
      _lastDanmakuRevision = danmaku.revision;
      setState(() {});
    }
  }

  void _clearAirborneNotice() {
    _airborneGeneration++;
    _airborneTimer?.cancel();
    _airborneTimer = null;
    _airborneUndo = null;
  }

  void _showAirborneUndo(Duration previous) {
    setState(() {
      _clearAirborneNotice();
      _airborneUndo = previous;
      _airborneTimer = Timer(const Duration(seconds: 6), () {
        if (mounted) {
          _danmakuOverlayKey.currentState?.discardAirborneFrame();
          setState(_clearAirborneNotice);
        }
      });
    });
  }

  bool _startAirborneSeek(Duration target, {bool undo = false}) {
    final p = active;
    if (p == null ||
        !_canUseAirborne ||
        _airborneSeeking ||
        target < Duration.zero ||
        target >= p.currentDuration) {
      return false;
    }
    final previous = p.currentPosition;
    if ((target - previous).abs() < const Duration(milliseconds: 500)) {
      return false;
    }
    unawaited(_seekAirborne(p, target, previous, undo: undo));
    return true;
  }

  Future<void> _seekAirborne(
    VideoPlayback p,
    Duration target,
    Duration previous, {
    required bool undo,
  }) async {
    _airborneSeeking = true;
    final overlay = _danmakuOverlayKey.currentState;
    danmaku.seek(
      target,
      style: undo ? DanmakuSeekStyle.undoAirborne : DanmakuSeekStyle.airborne,
    );
    final generation = _airborneGeneration;
    playback.notifySeek(target);
    try {
      await p.seek(target);
    } catch (_) {
      playback.cancelPendingSeek(target);
      if (mounted &&
          identical(p, active) &&
          generation == _airborneGeneration) {
        overlay?.cancelAirborneSeek(previous);
        if (_canUseAirborne) {
          context.showMessage(message: 'Could not jump to airborne point'.tl);
        }
      }
      return;
    } finally {
      _airborneSeeking = false;
    }
    if (!undo &&
        _canUseAirborne &&
        identical(p, active) &&
        generation == _airborneGeneration) {
      _showAirborneUndo(previous);
    } else if (!undo) {
      overlay?.discardAirborneFrame();
    }
  }

  void loadDanmaku() {
    var b = bangumi;
    var index = b == null ? current : bangumiIndex;
    var e = index >= 0 ? b?.episodes.elementAtOrNull(index) : null;
    var key = b == null
        ? jsonEncode([sourceKey, details.id])
        : 'bangumi:${b.subject.id}';
    danmaku.setTarget(
      DanmakuTarget(
        key: key,
        episodeKey: '$key:${b?.number ?? episode.id ?? current}',
        title: pageTitle,
        names: b == null
            ? [pageTitle, if (details.title != pageTitle) details.title]
            : [b.subject.displayName, ...b.subject.allNames],
        airDate: DateTime.tryParse(b?.subject.date ?? ''),
        episodeCount: b?.episodes.length ?? episodes.length,
        subjectId: b?.subject.id,
        ep:
            e?.ep ??
            (b == null
                ? BangumiEpisodeNumber.of(
                    episode.title,
                    episodes.toHistory(current).ep,
                  )
                : null),
        sort: e?.sort,
        index: index,
      ),
    );
  }

  VideoEpisode get episode => playback.episode;

  int get bangumiIndex => playback.bangumiIndex;

  bool get hasPrevious => playback.hasPrevious;

  bool get hasNext => playback.hasNext;

  /// Android phones show the player from the top edge without an app bar;
  /// the player then has its own back button.
  bool get isEdgeToEdge => App.isAndroid;

  /// Whether the page has no app bar, set on each build.
  bool showPlayerBack = false;

  late final WatchProgress watchProgress = BangumiWatchProgress(
    sourceKey: () => sourceKey,
    details: () => details,
    episodes: () => episodes,
    current: () => current,
    initialHistory: widget.history,
    bangumi: () => bangumi,
    linked: () => linkedVideo,
    initialPosition: () => initialPosition,
    titleOverride: () => _resolvePageTitle(),
    onSync: showBangumiSyncResult,
    sync:
        ({required sourceKey, required id, required title, required position}) {
          var b = bangumi;
          return BangumiManager().onFinished(
            sourceKey: sourceKey,
            id: id,
            title: title,
            position: position,
            // A batch title (or an absolute release number) does not identify
            // the Bangumi episode being watched: the live context does.
            subjectNumber: b != null && correspondence.isBT ? b.number : null,
          );
        },
  );

  History get history => watchProgress.history;

  SubjectDownload? get playingDownload => playback.playingDownload;

  /// The Bangumi episode playing, while there is a subject.
  BangumiEpisode? get bangumiEpisode =>
      bangumi?.episodes.where((e) => e.number == bangumi!.number).firstOrNull;

  (String, String)? _linkedFor;
  BangumiLinkedVideo? _linkedVideo;

  /// This video as a download of a Bangumi subject: a BT download is stored
  /// under the subject's id, another one under a source linked to it.
  BangumiLinkedVideo? get linkedVideo {
    var key = (sourceKey, details.id);
    if (_linkedFor == key) {
      return _linkedVideo;
    }
    _linkedFor = key;
    return _linkedVideo = _findLinkedVideo();
  }

  BangumiLinkedVideo? _findLinkedVideo() {
    if (localVideo == null) {
      return null;
    }
    var subjectId = bangumiSubjectIdFromHistory(details.id);
    BangumiBinding? binding;
    if (subjectId == null) {
      binding = BangumiManager().bindingOf(sourceKey, details.id);
      if (binding == null || binding.isBook) {
        return null;
      }
      subjectId = binding.subjectId;
    }
    var existing = HistoryManager().find(
      bangumiHistoryId(subjectId),
      ComicType.bangumi,
    );
    var identity = binding == null
        ? DownloadIdentity.read(
            localVideo!.baseDir,
            videoId: localVideo!.id,
            chapters: localVideo!.chapters?.allChapters ?? const {},
          )
        : null;
    return BangumiLinkedVideo(
      subjectId: subjectId,
      title: resolveDisplayTitle(
        candidates: [
          existing?.title,
          binding?.displayName,
          BangumiManager().metaCache.peekSubject(subjectId)?.value.displayName,
          widget.displayTitle,
          details.title,
        ],
        ids: [details.id, '$subjectId'],
      ),
      cover: existing?.cover ?? details.cover,
      previous: (details.id, ComicType.fromKey(sourceKey)),
      number: (index) {
        var e = episodes.elementAtOrNull(index);
        if (e == null) {
          return null;
        }
        if (identity != null) {
          // A BT download stored under its subject: its chapters are the
          // subject's episodes.
          var episode = identity.episodeOf(e.id);
          return episode == null || episode.type != 0 ? null : episode.number;
        }
        return EpisodeCorrespondence(
          chapters: episodes,
          offset: binding!.offsetFor(subjectId!),
        ).numberAt(index);
      },
    );
  }

  /// Saves the progress while playing.
  Timer? historyTimer;

  late final playbackSignals = EpisodePlaybackSignals(playback);

  /// Pauses, and stops loading ahead, when the app is left on a phone.
  /// Android cuts the network of an app in the background about 5 s later
  /// (there is no media foreground service); mpv, which loads ahead even
  /// when paused, would then go through every remaining HLS segment,
  /// failing each six times: thousands of log lines in a few seconds.
  /// Loading resumes on coming back; playback stays paused.
  late final backgroundPause = AppLifecycleListener(
    onHide: () {
      if (mounted) {
        _danmakuOverlayKey.currentState?.discardAirborneFrame();
        setState(_clearAirborneNotice);
      }
      if (!App.isMobile) return;
      var p = active;
      // Not a stream that fails to start: auto source switching would
      // reopen it, playing, while the user is away.
      playback.holdStartupWatch();
      p?.pause();
      p?.holdBuffering(true);
    },
    onShow: () {
      if (App.isMobile) active?.holdBuffering(false);
    },
  );

  /// 阅读活动: takes the work off 稍后看 when it starts playing and keeps
  /// its 时长记录, one per episode.
  late final activity = ReadingActivity.anime(
    signals: playbackSignals,
    work: () => durationWork,
    episode: () => durationEpisode,
    onWatchLaterRemoved: showWatchLaterStartedToast,
  );

  /// The work recorded in 时长记录: the one of the history.
  DurationWork get durationWork {
    var h = history;
    var subjectId =
        bangumi?.subject.id ??
        linkedVideo?.subjectId ??
        WorkSubject().of(sourceKey, details.id)?.id;
    return DurationWork(
      id: h.id,
      type: h.type,
      title: h.title,
      cover: h.cover,
      subjectId: subjectId,
    );
  }

  /// The episode recorded in 时长记录, numbered as in the history.
  ({int ep, int? group}) get durationEpisode {
    if (bangumi case var b?) return (ep: b.number, group: null);
    if (linkedVideo?.number(current) case var n?) return (ep: n, group: null);
    return episodes.toHistory(current);
  }

  Duration duration = Duration.zero;

  /// Fullscreen is done by the page rather than by the engine's own route,
  /// so that gestures, the lock and the skip button also work in it.
  bool isFullscreen = false;
  final levels = PlaybackLevels(isIOS: App.isIOS);

  Size? videoSize;

  /// While locked, touches on the player are ignored until it is unlocked.
  bool isLocked = false;

  /// Whether the unlock button is visible while locked.
  bool showUnlock = false;

  Timer? unlockTimer;

  BoxFit fit = switch (appdata.settings['videoFit']) {
    'cover' => BoxFit.cover,
    'fill' => BoxFit.fill,
    _ => BoxFit.contain,
  };

  /// The skip range the position is in, if not skipped automatically.
  VideoSkip? currentSkip;

  /// Skip ranges of the current episode already handled, by index.
  final handledSkips = <int>{};

  bool _initialEpUnmatched = false;

  @override
  void initState() {
    super.initState();
    activity;
    backgroundPause;
    if (widget.startFullscreen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setFullscreen(true);
      });
    }
    int? index;
    if (widget.initialEp != null) {
      index = episodes.fromHistory(widget.initialEp!, widget.initialGroup);
      if (index == null) {
        _initialEpUnmatched = true;
        Log.warning(
          'Video',
          'Requested initial episode ${widget.initialEp} '
              '(group: ${widget.initialGroup}) not found in $sourceKey/${details.id}',
        );
      }
    } else if (linkedVideo case var linked?) {
      // The subject's history counts in Bangumi numbers.
      for (var i = 0; i < episodes.length && history.ep >= 1; i++) {
        if (linked.number(i) == history.ep) {
          index = i;
          break;
        }
      }
    } else if (history.ep >= 1) {
      index = episodes.fromHistory(history.ep, history.group);
    }
    playback.select(index ?? 0);
    playback.addListener(playbackChanged);
    danmaku.addListener(updateDanmakuControls);
    var savedRate = appdata.settings['videoPlaybackRate'];
    rate =
        AnimePlaybackMemory.readRate(appdata.implicitData, _animeMemoryKey) ??
        (savedRate is num ? savedRate.toDouble() : 1.0);
    if (_initialEpUnmatched) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.showMessage(
            message: 'This source has no matching episode. Try switching source.'.tl,
          );
        }
      });
      return;
    }
    if (ensureMediaKit() == null) {
      return;
    }
    // An update snapshot is more precise than the seconds stored in history.
    final startPos = widget.initialPosition != null &&
            widget.initialPosition!.inSeconds > 0
        ? widget.initialPosition
        : null;
    playback.loadEpisode(current, position: startPos);
  }

  /// The media_kit player, created on first use.
  PlayerService? ensureMediaKit() {
    if (player != null) return player;
    if (engineError != null) return null;
    PlayerService p;
    try {
      p = player = VideoPlayerPage.createPlayer();
      if (RestoredLocation.of(context)["kind"] == "video") {
        p.pauseNextOpen = true;
        p.onOpenedPaused = playback.holdStartupWatch;
      }
    } catch (e, s) {
      Log.error('Video', 'Failed to load the video engine: $e', s);
      engineError = e.toString();
      return null;
    }
    p.preferredSubtitle = () =>
        AnimePlaybackMemory.readSubtitle(appdata.implicitData, _animeMemoryKey);
    p.onSubtitleSelected = (chosen) {
      AnimePlaybackMemory.rememberSubtitle(
        appdata.implicitData,
        _animeMemoryKey,
        chosen,
      );
      appdata.writeImplicitData();
    };
    subscriptions.addAll([
      // Engine warnings say why a stream failed, e.g. which request.
      p.logs.listen((line) => Log.info('Video', line)),
      p.anime4kGuardEvents.listen((event) {
        if (mounted && identical(active, p)) {
          context.showMessage(
            message:
                (event.preset == Anime4kPreset.off
                        ? (event.thermal
                              ? 'Device is hot; Anime4K temporarily disabled'
                              : 'Playback stutter; Anime4K temporarily disabled')
                        : (event.thermal
                              ? 'Device is hot; Anime4K temporarily reduced to “@preset”'
                              : 'Playback stutter; Anime4K temporarily reduced to “@preset”'))
                    .tlParams({'preset': event.preset.label.tl}),
          );
        }
      }),
      p.anime4kFailures.listen((_) {
        if (mounted && identical(active, p)) {
          setState(() {});
          context.showMessage(
            message: "Anime4K unavailable; turned off for this session".tl,
          );
        }
      }),
    ]);
    if (rate != 1.0) p.setRate(rate);
    return p;
  }

  /// Follows [p] while it is the [active] player.
  void listenTo(PlayerService p) {
    tracks = p.currentTracks;
    _playbackEvents
      ..follow(() => mounted && identical(active, p))
      ..listen(p.tracks, (v) => setState(() => tracks = v))
      ..listen(p.videoSize, (size) => setState(() => videoSize = size))
      ..listen(p.duration, (d) {
        duration = d;
        refreshNowPlaying();
      })
      ..listen(p.playing, (playing) {
        refreshNowPlaying();
        historyTimer?.cancel();
        if (playing) {
          playback.resumeStartupWatch();
          watchProgress.playing();
          historyTimer = Timer.periodic(
            const Duration(seconds: 15),
            (_) => saveHistory(),
          );
        } else {
          saveHistory();
        }
      })
      ..listen(p.rate, (v) {
        setState(() => rate = v);
        refreshNowPlaying();
      })
      ..listen(p.seeked, (position) => refreshNowPlaying(position: position))
      ..listen(p.position, (position) {
        checkSkip(position);
        checkWatched(position);
      });
  }

  void onStarted(PlaybackStarted event) {
    duration = event.duration;
    refreshNowPlaying(position: openedAt);
    if (correspondence.memoryAt(current) case var line?) {
      Log.info('Video', 'Remember line "$line" for $sourceKey');
      LineMemory.remember(appdata.implicitData, sourceKey, details.id, line);
      appdata.writeImplicitData();
    }
    var p = active;
    var elapsed = DateTime.now().difference(event.openTime).inMilliseconds;
    if (p != null) {
      unawaited(
        p.describeOutput().then((output) {
          Log.info('Video', 'Started after $elapsed ms: $output');
        }),
      );
    }
    // The seek to the start position may not be applied yet.
    saveHistory(position: openedAt);
  }

  void playbackChanged() {
    if (!mounted) {
      return;
    }
    if (playback.switching) {
      // The previous episode waits, paused, while another one is found.
      _danmakuOverlayKey.currentState?.discardAirborneFrame();
      setState(_clearAirborneNotice);
      return;
    }
    var p = active;
    if (!identical(listenedPlayer, p)) {
      _clearAirborneNotice();
      _danmakuOverlayKey = GlobalKey<VideoDanmakuOverlayState>();
      listenedPlayer = p;
      videoSize = null;
      watchProgress.playing();
      if (p != null) {
        listenTo(p);
        danmaku.seek(openedAt);
      } else {
        _playbackEvents.clear();
      }
    }
    setState(() {});
    refreshNowPlaying();
  }

  void onEpisodeEvent(EpisodeEvent event) {
    if (!mounted) {
      return;
    }
    switch (event) {
      case EpisodeLoading():
        listenedPlayer = null;
        setState(() {
          videoSize = null;
          currentSkip = null;
          handledSkips.clear();
          watchProgress.begin();
        });
        loadDanmaku();
      case EpisodeMessage(:var message):
        context.showMessage(message: message);
      case EpisodeKept(:var player):
        if (player is PlayerService) {
          listenedPlayer = player;
          listenTo(player);
        }
      case EpisodeSourceNeeded(:var playback, :var position):
        pickBangumiSource(position: position, playback: playback);
      case EpisodeSessionEvent(:var event):
        onSessionEvent(event);
    }
  }

  void onSessionEvent(PlaybackEvent event) {
    switch (event) {
      case PlaybackStarted():
        onStarted(event);
      case PlaybackAdvanced():
        // ReadingActivity records the first confirmed playback progress.
        break;
      case PlaybackSwitched():
        context.showMessage(
          message: "Switched to @s".tlParams({'s': event.name}),
        );
      case PlaybackResumed():
        context.showMessage(message: "Playback resumed".tl);
      case PlaybackInterrupted():
        saveHistory(position: event.position);
      case PlaybackEnded():
        watchProgress.ended(
          duration,
          started: started,
          canSave: active != null,
        );
        if (hasNext) {
          playback.move(1);
        }
      case PlaybackExhausted():
      // Followed by 自动换源, not reported.
    }
  }

  @override
  void dispose() {
    levels.dispose();
    nowPlayingDisposed = true;
    ++nowPlayingToken;
    nowPlayingTimer?.cancel();
    unawaited(nowPlaying.dispose());
    playback.removeListener(playbackChanged);
    backgroundPause.dispose();
    activity.dispose();
    playbackSignals.dispose();
    playback.dispose();
    historyTimer?.cancel();
    _playbackEvents.clear();
    unlockTimer?.cancel();
    _airborneTimer?.cancel();
    if (isFullscreen) applyFullscreen(false);
    for (var s in subscriptions) {
      s.cancel();
    }
    // Saved synchronously, so the details page sees it when it comes back.
    saveHistory(sync: true);
    player?.dispose();
    danmaku.removeListener(updateDanmakuControls);
    danmaku.dispose();
    controls.dispose();
    super.dispose();
  }

  bool _isSameHistoryEpisode() {
    if (bangumi case var b?) {
      return history.id == bangumiHistoryId(b.subject.id) &&
          history.ep == b.number &&
          history.group == null;
    }
    if (linkedVideo?.number(current) case var n?) {
      return history.id == bangumiHistoryId(linkedVideo!.subjectId) &&
          history.ep == n &&
          history.group == null;
    }
    final h = episodes.toHistory(current);
    return history.ep == h.ep && history.group == h.group;
  }

  void saveHistory({Duration? position, bool sync = false, bool? allowZero}) {
    if (_initialEpUnmatched) {
      return;
    }
    if (position == null && !playback.canSaveCurrentPosition) {
      return;
    }
    final explicitPosition =
        position ??
        playback.pendingSeek ??
        (playback.explicitZeroSeek ? Duration.zero : null);
    final zeroAllowed =
        allowZero ??
        (playback.explicitZeroSeek ||
            !_isSameHistoryEpisode() ||
            history.page <= 0);
    watchProgress.save(
      position: explicitPosition,
      currentPosition: active?.currentPosition,
      duration: duration,
      started: started,
      sync: sync,
      allowZero: zeroAllowed,
    );
  }

  void checkWatched(Duration position) {
    watchProgress.update(
      position,
      duration,
      started: started,
      canSave: active != null,
    );
  }

  LocalComic? get localVideo =>
      LocalManager().find(details.id, ComicType.fromKey(sourceKey));

  /// Applies fullscreen to the window or the system UI.
  static Future<void> applyFullscreen(bool value, {Size? videoSize}) async {
    if (App.isDesktop) {
      await windowManager.setFullScreen(value);
      WindowFrame.of(App.rootContext).setWindowFrame(!value);
    } else if (App.isMobile) {
      if (value) {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        var portrait = videoSize != null && videoSize.height > videoSize.width;
        await SystemChrome.setPreferredOrientations(
          portrait
              ? [DeviceOrientation.portraitUp]
              : [
                  DeviceOrientation.landscapeLeft,
                  DeviceOrientation.landscapeRight,
                ],
        );
      } else {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      }
    }
  }

  void setFullscreen(bool value) {
    if (value == isFullscreen) return;
    setState(() {
      isFullscreen = value;
      if (!value) isLocked = false;
    });
    applyFullscreen(value, videoSize: videoSize);
  }

  void lock() {
    _danmakuOverlayKey.currentState?.discardAirborneFrame();
    setState(() {
      _clearAirborneNotice();
      isLocked = true;
    });
    flashUnlockButton();
  }

  void flashUnlockButton() {
    unlockTimer?.cancel();
    setState(() => showUnlock = true);
    unlockTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => showUnlock = false);
    });
  }

  void checkSkip(Duration position) {
    var info = playInfo;
    if (info == null || !started) return;
    VideoSkip? inRange;
    for (int i = 0; i < info.skips.length; i++) {
      var skip = info.skips[i];
      if (!skip.contains(position) || handledSkips.contains(i)) continue;
      if (appdata.settings['videoAutoSkip'] == true) {
        handledSkips.add(i);
        danmaku.seek(skip.end);
        playback.notifySeek(skip.end);
        active?.seek(skip.end);
        context.showMessage(message: skipLabel(skip, done: true));
        return;
      }
      inRange = skip;
      break;
    }
    if (inRange != currentSkip) setState(() => currentSkip = inRange);
  }

  void skipCurrent() {
    var skip = currentSkip;
    if (skip == null) return;
    handledSkips.add(playInfo!.skips.indexOf(skip));
    setState(() => currentSkip = null);
    danmaku.seek(skip.end);
    playback.notifySeek(skip.end);
    active?.seek(skip.end);
  }

  String skipLabel(VideoSkip skip, {bool done = false}) {
    return switch (skip.type) {
      VideoSkipType.intro => done ? "Skipped the intro" : "Skip intro",
      VideoSkipType.outro => done ? "Skipped the outro" : "Skip outro",
      VideoSkipType.other => done ? "Skipped" : "Skip",
    }.tl;
  }

  void setFit(BoxFit value) {
    setState(() => fit = value);
    appdata.settings['videoFit'] = switch (value) {
      BoxFit.cover => 'cover',
      BoxFit.fill => 'fill',
      _ => 'contain',
    };
    appdata.saveData();
  }

  void setRate(double value) {
    player?.setRate(value);
    AnimePlaybackMemory.rememberRate(
      appdata.implicitData,
      _animeMemoryKey,
      value,
    );
    appdata.writeImplicitData();
  }

  Future<void> showPlayerSettings(BuildContext context) {
    // Same side panel and card sections as the danmaku settings.
    return showSidePanel<void>(
      context,
      title: "Player Settings".tl,
      heightFactor: 0.8,
      showCloseButton: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => ListView(
          padding: const EdgeInsets.symmetric(vertical: 16),
          children: [
            if (App.isLinux)
              FutureBuilder<String?>(
                future: SystemSubtitleFonts.linuxFamily,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done ||
                      snapshot.data != null) {
                    return const SizedBox.shrink();
                  }
                  return AppCard(
                    child: ListTile(
                      leading: const Icon(PhosphorIconsRegular.info),
                      title: Text(
                        'No Chinese font detected. Chinese text in ASS '
                                'subtitles may appear as boxes. Install Noto Sans CJK '
                                '(e.g. fonts-noto-cjk).'
                            .tl,
                      ),
                    ),
                  );
                },
              ),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final option in [
                    (
                      'videoSeekSeconds',
                      'Double-tap and J/L seek step',
                      PlaybackPreferences.seekOptions,
                      PlaybackPreferences.seekSeconds,
                    ),
                    (
                      'videoHideSeconds',
                      'Hide controls after',
                      PlaybackPreferences.hideOptions,
                      PlaybackPreferences.hideSeconds,
                    ),
                  ])
                    InlineSelectTile<int>(
                      title: Text(option.$2.tl),
                      options: {
                        for (final n in option.$3)
                          n: '@n seconds'.tlParams({'n': n}),
                      },
                      selected: option.$4,
                      onChanged: (v) {
                        appdata.settings[option.$1] = v;
                        appdata.saveData();
                        setDialogState(() {});
                      },
                    ),
                  InlineSelectTile<double>(
                    title: Text('Long press speed'.tl),
                    options: {
                      for (final speed in PlaybackPreferences.speedOptions)
                        speed: '${speed}x',
                    },
                    selected: PlaybackPreferences.holdSpeed,
                    onChanged: (v) {
                      appdata.settings['videoHoldSpeed'] = v;
                      appdata.saveData();
                      setDialogState(() {});
                    },
                  ),
                  Text(
                    "Video fit".tl,
                    style: ts.s14,
                  ).paddingHorizontal(16).paddingTop(16),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var (value, label) in const [
                        (BoxFit.contain, "Fit"),
                        (BoxFit.cover, "Crop"),
                        (BoxFit.fill, "Stretch"),
                      ])
                        ChoiceChip(
                          shape: const StadiumBorder(),
                          showCheckmark: false,
                          selectedColor: context.colorScheme.secondaryContainer,
                          label: Text(label.tl),
                          selected: fit == value,
                          onSelected: (_) {
                            setFit(value);
                            setDialogState(() {});
                          },
                        ),
                    ],
                  ).paddingHorizontal(16),
                  const SizedBox(height: 16),
                ],
              ),
            ),
            if (active != null)
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ValueListenableBuilder<Anime4kStatus>(
                      valueListenable: active!.anime4kStatus,
                      builder: (context, status, _) => ListTile(
                        title: Text("Default Anime4K preset".tl),
                        subtitle: Text(
                          Anime4kPreset.fromSetting(
                            appdata.settings['videoAnime4k'],
                          ).label.tl,
                        ),
                        trailing: const Icon(PhosphorIconsBold.caretRight),
                        onTap: () async {
                          await pickAnime4k(
                            context,
                            useDefault: true,
                            onChanged: () {
                              if (context.mounted) {
                                setDialogState(() {});
                              }
                            },
                          );
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Anime4kStatusView(player: active!),
                    ),
                    if (App.isAndroid)
                      AppSwitchTile(
                        title: Text(
                          "Half precision acceleration (faster, almost identical quality)"
                              .tl,
                        ),
                        value:
                            appdata.settings['videoAnime4kHalfPrecision'] !=
                            false,
                        onChanged: (value) async {
                          appdata.settings['videoAnime4kHalfPrecision'] = value;
                          appdata.saveData();
                          setDialogState(() {});
                          await active!.refreshAnime4kPrecision();
                        },
                      ),
                    Text(
                      "Phones should start with Fast; higher presets need "
                              "a stronger GPU and more battery"
                          .tl,
                      style: ts.s12.copyWith(
                        color: context.colorScheme.onSurfaceVariant,
                      ),
                    ).paddingHorizontal(16),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            AppCard(
              child: Column(
                children: [
                  AppSwitchTile(
                    title: Text("Auto switch source on failure".tl),
                    value: autoSwitch,
                    onChanged: (v) {
                      appdata.settings['videoAutoSwitch'] = v;
                      appdata.saveData();
                      if (!v) {
                        playback.cancelStartupWatch();
                      }
                      setDialogState(() {});
                    },
                  ),
                  InlineSelectTile<int>(
                    title: Text("Playback start timeout".tl),
                    options: {
                      for (var seconds in const [10, 20, 30, 60])
                        seconds: "@n seconds".tlParams({'n': seconds}),
                    },
                    selected:
                        appdata.settings['videoAutoSwitchTimeout'] as int? ??
                        20,
                    onChanged: (v) {
                      appdata.settings['videoAutoSwitchTimeout'] = v;
                      appdata.saveData();
                      setDialogState(() {});
                    },
                  ),
                  AppSwitchTile(
                    title: Text("Skip intro and outro automatically".tl),
                    subtitle: Text("Only when the video source marks them".tl),
                    value: appdata.settings['videoAutoSkip'] == true,
                    onChanged: (v) {
                      appdata.settings['videoAutoSkip'] = v;
                      appdata.saveData();
                      setDialogState(() {});
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<T?> pick<T>(
    BuildContext context,
    String title,
    Map<T, String> options,
    T? selected,
  ) {
    return showSidePicker<T>(
      context,
      title: title,
      options: options,
      selected: selected,
    );
  }

  Future<void> pickAnime4k(
    BuildContext context, {
    bool useDefault = false,
    VoidCallback? onChanged,
  }) async {
    var p = active;
    if (p == null) {
      return;
    }
    var selected = useDefault
        ? Anime4kPreset.fromSetting(appdata.settings['videoAnime4k'])
        : p.anime4kPreset;
    await showSidePicker<Anime4kPreset>(
      context,
      title: "Anime4K".tl,
      options: const {},
      content: Anime4kPicker(
        player: p,
        selected: selected,
        onSelected: (preset) async {
          if (!mounted || !identical(active, p)) {
            return;
          }
          appdata.settings['videoAnime4k'] = preset.name;
          appdata.saveData();
          onChanged?.call();
          await p.setAnime4k(preset);
          if (mounted) {
            setState(() {});
          }
        },
      ),
    );
  }

  String episodeLabel(VideoEpisode e) {
    return e.group == null ? e.title : '${e.group} · ${e.title}';
  }

  String? get resolutionLabel => active != null
      ? videoResolutionLabel(videoSize?.width, videoSize?.height)
      : null;

  String get playingSource =>
      playingDownload != null ? 'Local cache'.tl : source?.name ?? sourceKey;

  String _resolvePageTitle({String? historyTitle}) {
    final binding = BangumiManager().bindingOf(sourceKey, details.id);
    final subjectId = bangumi?.subject.id ?? binding?.subjectId;
    final cachedName = subjectId == null
        ? null
        : BangumiManager().metaCache.peekSubject(subjectId)?.value.displayName;
    return resolveDisplayTitle(
      candidates: [
        bangumi?.subject.displayName,
        widget.displayTitle,
        cachedName,
        binding?.displayName,
        historyTitle,
        details.title,
      ],
      ids: [
        details.id,
        if (subjectId != null) '$subjectId',
      ],
    );
  }

  /// The app bar's title: some sources' details have only an id as title.
  String get pageTitle => _resolvePageTitle(historyTitle: history.title);

  String get playerTitle => bangumi != null
      ? '$pageTitle \u00b7 $bangumiEpisodeTitle \u00b7 $playingSource'
      : episode.id == null
      ? pageTitle
      : '$pageTitle · ${episode.title}';

  String get bangumiEpisodeTitle {
    var e = bangumiEpisode;
    var name = e == null
        ? ''
        : e.nameCn.isNotEmpty
        ? e.nameCn
        : e.name;
    var label = 'Episode @n'.tlParams({'n': bangumi!.number});
    return name.isEmpty ? label : '$label · $name';
  }

  /// Whether the video is linked to Bangumi though opened without its
  /// context, as a downloaded video is: its sources can be switched too.
  bool get linkedToBangumi =>
      bangumi == null &&
      BangumiManager().bindingOf(sourceKey, details.id)?.isBook == false;

  /// Switches the source of a video opened without its Bangumi context,
  /// which is loaded first. With no other source matched yet, the subject
  /// page is opened to find them.
  Future<void> pickLinkedSource({bool forComments = false}) async {
    if (forComments && !linkedToBangumi) {
      await showSubPage(
        context,
        BangumiPanel(
          sourceKey: sourceKey,
          id: details.id,
          title: pageTitle,
          isVideo: true,
          history: history,
        ),
      );
      if (!mounted || !linkedToBangumi) {
        return;
      }
    }
    var linkingSource = sourceKey;
    var linkingId = details.id;
    var linkingEpisode = current;
    var linkingToken = this.playback.loads;
    var position = this.playback.currentValidPosition;
    var dialog = showLoadingDialog(App.rootContext, allowCancel: false);
    BangumiPlaybackContext? playback;
    try {
      playback = await linkedBangumiContext(
        sourceKey,
        details.id,
        pageTitle,
        BangumiEpisodeNumber.of(
              episode.id == null ? '' : episode.title,
              episodes.toHistory(current).ep,
            ) ??
            episodes.toHistory(current).ep,
      );
    } catch (e) {
      if (mounted) context.showMessage(message: '$e');
      return;
    } finally {
      dialog.close();
    }
    if (!mounted || playback == null) return;
    if (forComments) {
      if (sourceKey != linkingSource ||
          details.id != linkingId ||
          current != linkingEpisode ||
          this.playback.loads != linkingToken) {
        return;
      }
      this.playback.attach(playback);
      loadDanmaku();
      return;
    }
    if (playback.candidates.length < 2) {
      App.rootContext.to(
        () => BangumiSubjectPage(subjectId: playback!.subject.id),
      );
      return;
    }
    await pickBangumiSource(position: position, playback: playback);
  }

  Future<void> pickBangumiSource({
    Duration? position,
    BangumiPlaybackContext? playback,
  }) async {
    var b = playback ?? bangumi;
    if (b == null) return;
    var savedPosition = position ?? this.playback.currentValidPosition;
    Comic? candidate;
    var useDownload = false;
    var download = this.playback.downloadOf(b);
    var local = playingDownload != null;
    await showSubPage(
      App.rootContext,
      SubPage(
        title: 'Switch source'.tl,
        body: Builder(
          builder: (sheetContext) => ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              if (download != null)
                AppCard(
                  highlighted: local,
                  onTap: () {
                    useDownload = !local;
                    Navigator.pop(sheetContext);
                  },
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      const AppIconBox(PhosphorIconsBold.checkCircle, size: 36),
                      const SizedBox(width: 12),
                      Expanded(child: Text('Local cache'.tl, style: ts.s14)),
                      if (local)
                        Text(
                          'Playing'.tl,
                          style: ts.s12.copyWith(
                            color: sheetContext.colorScheme.primary,
                          ),
                        ),
                    ],
                  ),
                ),
              for (var unavailable in appSubjectVideoSources().where(
                (s) =>
                    !s.isPlaybackSupported &&
                    !b.candidates.any((c) => c.sourceKey == s.key),
              ))
                AppCard(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  child: ListTile(
                    enabled: false,
                    leading: const Icon(PhosphorIconsRegular.televisionSimple),
                    title: Text(unavailable.name),
                    subtitle: Text(
                      'Web page sniffing is not supported on Linux; this source is unavailable'
                          .tl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              for (var c in b.candidates.where(
                (c) => ComicSource.find(c.sourceKey)?.isEnabled == true,
              ))
                BangumiCandidateCard(
                  candidate: c,
                  playing:
                      !local && c.sourceKey == sourceKey && c.id == details.id,
                  onTap: () {
                    if (local ||
                        c.sourceKey != sourceKey ||
                        c.id != details.id) {
                      candidate = c;
                    }
                    Navigator.pop(sheetContext);
                  },
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) {
      return;
    }
    if (useDownload) {
      await this.playback.playDownload(b, position: savedPosition);
      return;
    }
    if (candidate == null) {
      return;
    }
    await this.playback.changeBangumi(
      b,
      candidate: candidate,
      position: savedPosition,
    );
  }

  PlayerControls buildControls() {
    var p = player;
    var info = playInfo;
    return PlayerControls(
      title: playerTitle,
      onBack: isFullscreen
          ? () => setFullscreen(false)
          : (showPlayerBack ? () => context.pop() : null),
      onToggleFullscreen: () => setFullscreen(!isFullscreen),
      isFullscreen: isFullscreen,
      danmakuEnabled: danmaku.enabled,
      onSeek: (target) {
        danmaku.seek(target);
        playback.notifySeek(target);
      },
      onSeekFailed: playback.cancelPendingSeek,
      onToggleDanmaku: (context) async {
        await danmaku.toggle();
      },
      // Always shown, so the buttons keep their place around play/pause.
      onPrevious: () {
        hasPrevious
            ? playback.move(-1)
            : context.showMessage(message: "Already the first episode".tl);
      },
      onNext: () {
        hasNext
            ? playback.move(1)
            : context.showMessage(message: "Already the last episode".tl);
      },
      actions: [
        PlayerControlAction.custom(
          (size) => DanmakuIcon(settings: true, size: size),
          'Danmaku settings'.tl,
          (context) => showDanmakuSheet(
            context,
            danmaku,
            videoDuration: () => _canUseAirborne
                ? active?.currentDuration ?? Duration.zero
                : Duration.zero,
            onAirborne: _startAirborneSeek,
          ),
        ),
        if (bangumi != null)
          PlayerControlAction(
            PhosphorIconsBold.arrowsLeftRight,
            'Switch source'.tl,
            (_) => pickBangumiSource(),
          )
        else if (linkedToBangumi)
          PlayerControlAction(
            PhosphorIconsBold.arrowsLeftRight,
            'Switch source'.tl,
            (_) => pickLinkedSource(),
          ),
        if (bangumi == null && episodes.length > 1)
          PlayerControlAction(PhosphorIconsBold.listNumbers, "Episodes".tl, (
            context,
          ) async {
            var i = await pick(context, "Episodes".tl, {
              for (int i = 0; i < episodes.length; i++)
                i: episodeLabel(episodes[i]),
            }, current);
            if (i != null && i != current) {
              playback.loadEpisode(i);
            }
          }),
        if (info != null && info.sources.length > 1)
          PlayerControlAction(PhosphorIconsBold.highDefinition, "Source".tl, (
            context,
          ) async {
            var i = await pick(context, "Source".tl, {
              for (int i = 0; i < info.sources.length; i++)
                i: info.sources[i].name,
            }, sourceIndex);
            if (i != null) playback.pickStream(i);
          }),
        PlayerControlAction(PhosphorIconsBold.gauge, "Speed".tl, (
          context,
        ) async {
          var r = await pick(context, "Speed".tl, {
            for (var r in const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0])
              r: '${r}x',
          }, rate);
          if (r != null) setRate(r);
        }),
        if (active != null)
          PlayerControlAction(
            PhosphorIconsBold.sparkle,
            "Anime4K".tl,
            pickAnime4k,
          ),
        if (p != null && tracks.audio.length > 3)
          PlayerControlAction(PhosphorIconsBold.musicNote, "Audio Track".tl, (
            context,
          ) async {
            var id = await pick(context, "Audio Track".tl, {
              for (var t in tracks.audio) t.id: t.label,
            }, p.currentAudioTrack);
            if (id != null) p.selectAudioTrack(id);
          }),
        if (p != null && tracks.subtitle.length > 2)
          PlayerControlAction(
            PhosphorIconsBold.closedCaptioning,
            "Subtitle".tl,
            (context) async {
              var id = await pick(context, "Subtitle".tl, {
                for (var t in tracks.subtitle) t.id: t.label,
              }, p.currentSubtitleTrack);
              if (id != null) p.selectSubtitleTrack(id);
            },
          ),
        PlayerControlAction(
          PhosphorIconsBold.slidersHorizontal,
          "Player Settings".tl,
          showPlayerSettings,
        ),
        if (App.isMobile)
          PlayerControlAction(PhosphorIconsBold.lock, "Lock".tl, (_) => lock()),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (engineError != null) {
      return Scaffold(
        appBar: Appbar(title: Text(pageTitle)),
        body: Center(
          child: Text(
            "${"Failed to load the video engine".tl}\n\n$engineError",
            textAlign: TextAlign.center,
          ).paddingAll(16),
        ),
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      controls.value = buildControls();
    });
    return PopScope(
      // Back leaves fullscreen first.
      canPop: !isFullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setFullscreen(false);
      },
      child: isFullscreen
          ? Scaffold(backgroundColor: Colors.black, body: buildPlayer())
          : buildLayout(),
    );
  }

  Widget buildLayout() {
    return LayoutBuilder(
      builder: (context, constraints) {
        var isWide = constraints.maxWidth >= 900;
        showPlayerBack = !isWide && isEdgeToEdge;
        if (isWide) {
          return Scaffold(
            appBar: Appbar(title: Text(pageTitle)),
            body: Row(
              children: [
                Expanded(child: buildPlayer()),
                SizedBox(width: 340, child: buildContentTabs()),
              ],
            ),
          );
        }
        final typingComment =
            contentTab == 1 && MediaQuery.viewInsetsOf(context).bottom > 0;
        Widget stackedPlayer() {
          final player = AspectRatio(
            aspectRatio: 16 / 9,
            child: buildTopPlayer(),
          );
          final top = isEdgeToEdge
              ? ColoredBox(
                  color: Colors.black,
                  child: SafeArea(bottom: false, child: player),
                )
              : player;
          return typingComment ? Flexible(child: top) : top;
        }

        if (!isEdgeToEdge) {
          // The desktop window frame draws its title bar over the page, so
          // keep the app bar instead of a black area up to the top.
          return Scaffold(
            appBar: Appbar(title: Text(pageTitle)),
            body: Column(
              children: [
                stackedPlayer(),
                Expanded(
                  flex: typingComment ? 3 : 1,
                  child: AppContentWidth(child: buildContentTabs()),
                ),
              ],
            ),
          );
        }
        return Scaffold(
          backgroundColor: context.colorScheme.surface,
          body: Column(
            children: [
              stackedPlayer(),
              Expanded(
                flex: typingComment ? 3 : 1,
                child: AppContentWidth(child: buildContentTabs()),
              ),
            ],
          ),
        );
      },
    );
  }

  (String, String)? _sourceCommentsFor;
  CommentTarget? _sourceComments;

  /// The comments of the source itself, for a video that has them and is
  /// not on Bangumi: neither played from a subject nor linked to one. Such
  /// a source (not an anime site, say) is not asked to be linked.
  CommentTarget? get sourceComments {
    var s = source;
    if (bangumi != null || linkedToBangumi || s?.commentsLoader == null) {
      return null;
    }
    var key = (sourceKey, details.id);
    if (_sourceCommentsFor != key) {
      _sourceCommentsFor = key;
      _sourceComments = CommentTarget.comic(
        source: s!,
        comicId: details.id,
        subId: details.subId,
        title: pageTitle,
      );
    }
    return _sourceComments;
  }

  Widget buildContentTabs() {
    var b = bangumi;
    final sourceTarget = sourceComments;
    int? episodeId;
    if (b != null) {
      episodeId = b.episodes.where((e) => e.number == b.number).firstOrNull?.id;
    }
    return DefaultTabController(
      length: 2,
      initialIndex: contentTab,
      child: Column(
        children: [
          TabBar(
            onTap: (index) {
              if (index != contentTab) {
                FocusManager.instance.primaryFocus?.unfocus();
                setState(() {
                  contentTab = index;
                  if (index == 1) _visitedComments = true;
                });
              }
            },
            tabs: [
              Tab(text: 'Details'.tl),
              Tab(
                text:
                    (sourceTarget == null ? 'Episode comments' : 'Comments').tl,
              ),
            ],
          ),
          Expanded(
            child: IndexedStack(
              index: contentTab,
              children: [
                ListView(
                  padding: EdgeInsets.only(
                    bottom: context.padding.bottom + 16,
                    right: context.padding.right,
                  ),
                  children: buildInfo(),
                ),
                if (!_visitedComments)
                  const SizedBox.shrink()
                else if (sourceTarget case var target?)
                  CommentsView(
                    key: ValueKey((sourceKey, details.id)),
                    target: target,
                  )
                else
                  Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.sm,
                        ),
                        child: SegmentedButton<bool>(
                          segments: [
                            const ButtonSegment(
                              value: false,
                              label: Text('Bangumi'),
                            ),
                            ButtonSegment(
                              value: true,
                              label: Text('Bilibili'.tl),
                            ),
                          ],
                          selected: {_showBilibiliComments},
                          onSelectionChanged: (value) {
                            FocusManager.instance.primaryFocus?.unfocus();
                            setState(() {
                              _showBilibiliComments = value.single;
                            });
                          },
                        ),
                      ),
                      Expanded(
                        child: IndexedStack(
                          index: _showBilibiliComments ? 1 : 0,
                          children: [
                            EpisodeComments(
                              episodeId: episodeId,
                              active: contentTab == 1 && !_showBilibiliComments,
                              binding: b == null
                                  ? null
                                  : BangumiBinding.fromSubject(b.subject),
                              onLink: () => pickLinkedSource(forComments: true),
                            ),
                            BilibiliEpisodeComments(
                              lookup: _bilibiliEpisodes,
                              target: danmaku.target,
                              active: contentTab == 1 && _showBilibiliComments,
                              matchedAid: danmaku.episode?.bilibiliAid,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The player above the page content, under the app bar or the status bar
  /// and away from the bottom edge: its controls should not leave room for
  /// the status bar or the home indicator.
  Widget buildTopPlayer() {
    return MediaQuery.removePadding(
      context: context,
      removeTop: true,
      removeBottom: true,
      child: buildPlayer(),
    );
  }

  // The player has horizontal drags of its own (seek bar, swipe to seek):
  // on iOS only the screen edge swipes back.
  Widget buildPlayer() => NoBackSwipe(child: buildPlayerContent());

  Widget buildPlayerContent() {
    var p = active;
    var peerHint = playback.peerHint;
    final airborneUndo = _airborneUndo;
    final airborneGeneration = _airborneGeneration;
    final airbornePill =
        currentSkip == null && _canUseAirborne && airborneUndo != null
        ? MediaPill(
            key: ValueKey(airborneUndo),
            onTap: () {
              if (airborneGeneration == _airborneGeneration) {
                _startAirborneSeek(airborneUndo, undo: true);
              }
            },
            icon: PhosphorIconsBold.arrowUUpLeft,
            label: 'Return to previous position'.tl,
          )
        : null;
    Widget view;
    if (p != null) {
      view = LayoutBuilder(
        builder: (context, constraints) {
          p.updateVideoArea(
            constraints.biggest,
            MediaQuery.devicePixelRatioOf(context),
            fit,
          );
          return p.buildView(controls: false, fit: fit);
        },
      );
    } else {
      player?.updateVideoArea(null, 1, fit);
      view = const SizedBox();
    }
    if (p != null) {
      view = Stack(
        fit: StackFit.expand,
        children: [
          view,
          VideoDanmakuOverlay(
            key: _danmakuOverlayKey,
            session: danmaku,
            player: p,
            onAirborne: _startAirborneSeek,
          ),
        ],
      );
      view = VideoControls(
        key: ObjectKey(p),
        levels: levels,
        player: p,
        controls: controls,
        danmakuTapAt: (point) => _canUseAirborne
            ? _danmakuOverlayKey.currentState?.airborneTapAt(point)
            : null,
        loadingOverlay: peerHint != PeerHint.none && error == null
            ? buildPeerHint(peerHint)
            : null,
        child: view,
      );
    }
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          view,
          MediaLoadingTransition(
            child: error != null
                ? null
                : p == null && peerHint != PeerHint.none
                ? buildPeerHint(peerHint)
                : peerHint == PeerHint.none &&
                      (isLoading || lease?.isOpening == true)
                ? const MediaLoadingView()
                : null,
          ),
          if (p == null && lease?.isTorrent == true && error == null)
            buildOpeningControls(),
          if (lease?.status != null &&
              error == null &&
              peerHint == PeerHint.none)
            buildTorrentStatus(),
          if (playback.recovering && error == null && peerHint == PeerHint.none)
            buildReconnecting(),
          if (currentSkip != null && !isLocked)
            Positioned(
              right: 16,
              bottom: 64,
              child: MediaPill(
                onTap: skipCurrent,
                icon: PhosphorIconsFill.skipForward,
                label: skipLabel(currentSkip!),
              ),
            ),
          if (currentSkip == null && !isLocked)
            Positioned(
              right: 16,
              bottom: 64,
              child: AppAnimatedSwitcher(
                alignment: Alignment.bottomRight,
                child: airbornePill,
              ),
            ),
          if (isLocked) buildLockOverlay(),
          if (error != null) buildError(),
        ],
      ),
    );
  }

  Widget buildPeerHint(PeerHint hint) {
    final searching = hint == PeerHint.searching;
    return MediaLoadingView(
      key: ValueKey(hint),
      label: (searching ? 'Searching for peers' : 'Switching resources').tl,
      onSearch: playback.retryPeersAction,
      onNext: searching ? playback.nextStreamAction : null,
    );
  }

  /// Metadata discovery has no player yet. Keep navigation available here too.
  Widget buildOpeningControls() {
    var c = buildControls();
    return Align(
      alignment: Alignment.topCenter,
      child: SafeArea(
        bottom: false,
        child: Row(
          children: [
            if (c.onBack != null)
              MediaRoundButton(
                icon: PhosphorIconsBold.arrowLeft,
                onPressed: c.onBack,
                tooltip: 'Back'.tl,
                size: 40,
              ),
            MediaRoundButton(
              icon: PhosphorIconsFill.skipBack,
              onPressed: c.onPrevious,
              tooltip: 'Previous chapter'.tl,
              size: 40,
            ),
            MediaRoundButton(
              icon: PhosphorIconsFill.skipForward,
              onPressed: c.onNext,
              tooltip: 'Next chapter'.tl,
              size: 40,
            ),
            const Spacer(),
            PopupMenuButton<PlayerControlAction>(
              icon: const Icon(
                PhosphorIconsBold.dotsThreeVertical,
                color: MediaOverlayColors.content,
              ),
              itemBuilder: (_) => [
                for (var action in c.actions)
                  PopupMenuItem(value: action, child: Text(action.label)),
              ],
              onSelected: (action) => action.onPressed(context),
            ),
          ],
        ),
      ),
    );
  }

  /// Takes all touches while locked; a tap shows the unlock button.
  Widget buildLockOverlay() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: flashUnlockButton,
      child: Align(
        alignment: Alignment.centerLeft,
        child: AppAnimatedVisibility(
          visible: showUnlock,
          child: MediaPill(
            tooltip: 'Unlock'.tl,
            icon: PhosphorIconsBold.lockOpen,
            onTap: () => setState(() => isLocked = false),
            // Clear of a landscape iPhone's Dynamic Island or notch.
          ).paddingLeft(24 + MediaQuery.paddingOf(context).left),
        ),
      ),
    );
  }

  /// Says why the player waits while the stream that broke off is opened
  /// again, under the loading indicator of the controls.
  Widget buildReconnecting() {
    return IgnorePointer(
      child: Align(
        alignment: const Alignment(0, 0.45),
        child: MediaPill(label: "Playback interrupted, reconnecting...".tl),
      ),
    );
  }

  Widget buildTorrentStatus() {
    var status = lease!.status!;
    return ValueListenableBuilder<TorrentStatus>(
      valueListenable: status,
      builder: (context, value, _) {
        if (!lease!.isOpening && started && active?.isBuffering != true) {
          return const SizedBox.shrink();
        }
        var speed = (value.bytesPerSecond / 1024 / 1024).toStringAsFixed(1);
        var text = value.metadata
            ? 'BT · metadata @progress% · @peers peers'.tlParams({
                'progress': value.progress.toStringAsFixed(0),
                'peers': value.peers,
              })
            : 'BT · @peers peers · @speed MB/s · buffer @buffer%'.tlParams({
                'peers': value.peers,
                'speed': speed,
                'buffer': value.buffered.clamp(0, 100).toStringAsFixed(0),
              });
        return IgnorePointer(
          child: Align(
            alignment: const Alignment(0, 0.65),
            child: MediaPill(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ts.s12.copyWith(color: MediaOverlayColors.content),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget buildError() {
    return MediaErrorView(
      message: error!,
      title:
          (playback.exhausted
                  ? 'All sources failed'
                  : playback.hasRecovery
                  ? 'Playback interrupted'
                  : 'Playback failed')
              .tl,
      retry: playback.retry,
      secondaryLabel: 'Next source'.tl,
      onSecondary: playback.nextStreamAction,
      onBack: showPlayerBack || isFullscreen
          ? () => isFullscreen ? setFullscreen(false) : context.pop()
          : null,
      backTooltip: isFullscreen ? 'Exit full screen'.tl : 'Back'.tl,
    );
  }

  List<Widget> buildInfo() {
    var info = playInfo;
    var local = localVideo;
    var groups = <String?>[];
    for (var e in episodes) {
      if (!groups.contains(e.group)) {
        groups.add(e.group);
      }
    }
    return [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // With a subject, its names: sources often title their pages
            // with ids or site names.
            Text(
              pageTitle,
              style: ts.s18.copyWith(fontWeight: FontWeight.w600),
            ),
            if (bangumi != null || episode.id != null)
              Text(
                bangumi != null ? bangumiEpisodeTitle : episodeLabel(episode),
                style: ts.s14.copyWith(
                  color: context.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
      if (info != null && info.sources.length > 1)
        SectionCard(
          icon: PhosphorIconsRegular.highDefinition,
          title: "Source".tl,
          body: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (int i = 0; i < info.sources.length; i++)
                ChoiceChip(
                  shape: const StadiumBorder(),
                  showCheckmark: false,
                  selectedColor: context.colorScheme.secondaryContainer,
                  label: Text(info.sources[i].name),
                  selected: sourceIndex == i,
                  onSelected: (_) => playback.pickStream(i),
                ),
            ],
          ),
        ),
      if (bangumi == null && linkedToBangumi)
        AppCard(
          onTap: pickLinkedSource,
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const AppIconBox(PhosphorIconsRegular.televisionSimple, size: 36),
              const SizedBox(width: 12),
              Expanded(child: Text(playingSource, style: ts.s14)),
              Text(
                'Switch source'.tl,
                style: ts.s12.copyWith(
                  color: context.colorScheme.onSurfaceVariant,
                ),
              ),
              Icon(
                PhosphorIconsBold.caretRight,
                color: context.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      if (bangumi != null) ...[
        AppCard(
          onTap: pickBangumiSource,
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const AppIconBox(PhosphorIconsRegular.televisionSimple, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(playingSource, style: ts.s14),
                    if (resolutionLabel != null)
                      Text(
                        resolutionLabel!,
                        style: ts.s12.copyWith(
                          color: context.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              Icon(
                PhosphorIconsBold.caretRight,
                color: context.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
        if (btReleases case var releases?)
          buildEpisodesCard(
            releases.episodes.length,
            BtEpisodeList(
              releases: releases,
              currentNumber: bangumi!.number,
              playingChapterId: episode.id,
              isDownloaded: (match) => DownloadedPlayInfo.isDownloaded(
                localVideo,
                AnimekoSource.playbackChapterId(match),
              ),
              episodeDownloaded: (e) =>
                  SubjectDownloads.find(bangumi!.subject.id, e.id) != null,
              onPlay: (target, line) => playback.changeBangumi(
                bangumi!.at(target.number),
                releaseLine: line,
                position: target.number == bangumi!.number
                    ? playback.currentValidPosition
                    : null,
              ),
            ),
          )
        else if (bangumi!.episodes.isNotEmpty)
          buildEpisodesCard(
            bangumi!.episodes.length,
            EpisodeGrid(
              items: [
                for (var e in bangumi!.episodes)
                  EpisodeGridItem(
                    label: '${e.number}',
                    selected: e.number == bangumi!.number,
                    watched: watchProgress.isWatched('${e.number}'),
                    downloaded:
                        SubjectDownloads.find(bangumi!.subject.id, e.id) !=
                        null,
                    onTap: e.number == bangumi!.number
                        ? null
                        : () => playback.changeBangumi(bangumi!.at(e.number)),
                  ),
              ],
            ),
          ),
      ],
      if ((bangumi == null || (btReleases == null && bangumi!.episodes.isEmpty)) &&
          episodes.length > 1)
        buildEpisodesCard(
          episodes.length,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (source?.isPlaybackSupported == false &&
                  playingDownload == null)
                Text(
                  'Web page sniffing is not supported on Linux; this source is unavailable'
                      .tl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ts.s12.copyWith(
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                ),
              for (var group in groups) ...[
                if (group != null)
                  Text(
                    group,
                    style: ts.s12.copyWith(
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                  ).paddingBottom(8).paddingTop(group == groups.first ? 0 : 8),
                EpisodeGrid(
                  items: [
                    for (int i = 0; i < episodes.length; i++)
                      if (episodes[i].group == group)
                        EpisodeGridItem(
                          label: episodes[i].title,
                          selected: current == i,
                          watched: watchProgress.isWatchedAt(i),
                          downloaded: DownloadedPlayInfo.isDownloaded(
                            local,
                            episodes[i].id,
                          ),
                          onTap:
                              current == i ||
                                  (source?.isPlaybackSupported == false &&
                                      !DownloadedPlayInfo.isDownloaded(
                                        local,
                                        episodes[i].id,
                                      ))
                              ? null
                              : () => playback.loadEpisode(i),
                        ),
                  ],
                ),
              ],
            ],
          ),
        ),
    ];
  }

  Widget buildEpisodesCard(int count, Widget body) {
    return SectionCard(
      icon: PhosphorIconsBold.playlist,
      title: "Episodes".tl,
      leadingActions: [
        Text(
          "@n episodes".tlParams({'n': count}),
          style: ts.s14.copyWith(color: context.colorScheme.onSurfaceVariant),
        ).paddingLeft(8),
      ],
      collapseKey: 'player_episodes',
      body: body,
    );
  }
}

class _PlaybackEngines implements PlaybackEngines {
  _PlaybackEngines(this.page);
  final _VideoPlayerPageState page;

  @override
  String? get error => page.engineError;

  @override
  Future<VideoPlayback?> pick(
    VideoPlaySource source,
    VideoStreamRequest request,
  ) async {
    return page.ensureMediaKit();
  }
}
