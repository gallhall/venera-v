import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';

import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/history.dart';

import 'bangumi_api.dart';
import 'bangumi_meta_cache.dart';
import 'bangumi_models.dart';
import 'bangumi_playback.dart';
import 'bangumi_preferences.dart';
import 'effective_progress.dart';
import 'package:venera/foundation/video/video_episode.dart';

export 'bangumi_api.dart';
export 'bangumi_meta_cache.dart';
export 'bangumi_models.dart';
export 'bangumi_playback.dart';
export 'bangumi_preferences.dart';
export 'effective_progress.dart';

sealed class BangumiSyncResult {
  const BangumiSyncResult();
}

class BangumiSyncMarked extends BangumiSyncResult {
  const BangumiSyncMarked(this.number, this.isBook);

  final int number;
  final bool isBook;
}

class BangumiSyncSkipped extends BangumiSyncResult {
  const BangumiSyncSkipped();
}

class BangumiSyncFailed extends BangumiSyncResult {
  const BangumiSyncFailed(this.error);

  final Object error;
}

/// Marks episodes and chapters as watched or read in the Bangumi
/// collection of a user.
class BangumiProgress {
  BangumiProgress(this.api, this.username);

  final BangumiApi api;

  final String username;

  final _episodes = <int, List<BangumiEpisode>>{};

  /// The main episodes of a subject, loaded once.
  Future<List<BangumiEpisode>> episodes(
    int subjectId, {
    bool refresh = false,
  }) async {
    var episodes = _episodes[subjectId];
    if (episodes == null || refresh) {
      episodes = _episodes[subjectId] = await api.episodes(subjectId);
    }
    return episodes;
  }

  /// Records that episode or chapter [number] on Bangumi of the subject of
  /// [binding] was watched/read. Returns the number of the episode
  /// or chapter marked on Bangumi, null if there is none to mark.
  ///
  /// A subject not yet watched becomes one that is; once every episode of
  /// an anime is watched, it becomes watched.
  Future<int?> markFinished(BangumiBinding binding, int number) async {
    if (number < 1) return null;
    var subjectId = binding.subjectId;
    if (binding.isBook) {
      var collection = await api.collection(username, subjectId);
      var read = collection?.epStatus ?? 0;
      var start = _shouldStart(collection);
      if (number <= read && !start) return null;
      await api.updateCollection(
        subjectId,
        type: start ? BangumiCollectionType.doing : null,
        epStatus: math.max(number, read),
      );
      return number;
    }
    var all = await episodes(subjectId);
    var episode = BangumiEpisodeNumber.match(all, number);
    if (episode == null) return null;
    var collection = await api.collection(username, subjectId);
    if (_shouldStart(collection)) {
      await api.updateCollection(subjectId, type: BangumiCollectionType.doing);
    }
    await api.markEpisodes(subjectId, [
      episode.id,
    ], BangumiEpisodeStatus.watched);
    var main = all.where((e) => e.type == 0).toList();
    var isLast = main.every((e) => e.sort <= episode.sort);
    if (isLast && collection?.type != BangumiCollectionType.done) {
      var statuses = await api.episodeStatuses(subjectId);
      if (main.every((e) => statuses[e.id] == BangumiEpisodeStatus.watched)) {
        await api.updateCollection(subjectId, type: BangumiCollectionType.done);
      }
    }
    return episode.number;
  }

  /// Sets how far the subject of [binding] is watched or read: the
  /// episodes up to [number] (as numbered on Bangumi) are watched and those
  /// after it not, or [number] chapters of a book are read.
  Future<void> setProgress(BangumiBinding binding, int number) async {
    var subjectId = binding.subjectId;
    var collection = await api.collection(username, subjectId);
    var start = number > 0 && _shouldStart(collection);
    if (collection == null && number == 0) return;
    if (binding.isBook) {
      await api.updateCollection(
        subjectId,
        type: start ? BangumiCollectionType.doing : null,
        epStatus: number,
      );
      return;
    }
    if (start) {
      await api.updateCollection(subjectId, type: BangumiCollectionType.doing);
    }
    var main = (await episodes(subjectId)).where((e) => e.type == 0);
    var statuses = await api.episodeStatuses(subjectId);
    bool watched(BangumiEpisode e) =>
        statuses[e.id] == BangumiEpisodeStatus.watched;
    var mark = [
      for (var e in main)
        if (e.number <= number && !watched(e)) e.id,
    ];
    var clear = [
      for (var e in main)
        if (e.number > number && watched(e)) e.id,
    ];
    if (mark.isNotEmpty) {
      await api.markEpisodes(subjectId, mark, BangumiEpisodeStatus.watched);
    }
    if (clear.isNotEmpty) {
      await api.markEpisodes(subjectId, clear, BangumiEpisodeStatus.none);
    }
  }

  /// Whether the subject becomes one being watched once its progress is
  /// marked: if it is not in the collection, only wished for or on hold.
  static bool _shouldStart(BangumiCollection? collection) {
    return collection == null ||
        collection.type == BangumiCollectionType.wish ||
        collection.type == BangumiCollectionType.onHold;
  }
}

/// Links comics and videos of sources to Bangumi subjects and keeps the
/// progress on Bangumi, with the user's access token.
///
/// The token, its user and the links are settings, so that backups and
/// data sync include them. Links are keyed `<id>@<source key>` like
/// comic specific reader settings.
class BangumiManager with ChangeNotifier {
  factory BangumiManager() => instance;

  BangumiManager._()
      : preferences = _defaultPreferences(),
        metaCache = BangumiMetaCache(),
        outageCooldown = BangumiOutageCooldown();

  @visibleForTesting
  BangumiManager.forTesting({
    BangumiPreferences? preferences,
    BangumiMetaCache? metaCache,
    BangumiOutageCooldown? outageCooldown,
  }) : preferences = preferences ?? _defaultPreferences(),
       metaCache = metaCache ?? BangumiMetaCache(),
       outageCooldown = outageCooldown ?? BangumiOutageCooldown();

  final BangumiPreferences preferences;
  final BangumiMetaCache metaCache;
  final BangumiOutageCooldown outageCooldown;

  static BangumiPreferences _defaultPreferences() =>
      BangumiPreferences.withAccessors(
        (key) => appdata.settings[key],
        (key, value) { appdata.settings[key] = value; },
        save: appdata.saveData,
      );

  static final instance = BangumiManager._();

  String? get token {
    var token = appdata.settings['bangumiToken'];
    return token is String && token.isNotEmpty ? token : null;
  }

  BangumiUser? get user =>
      BangumiUser.fromJson(appdata.settings['bangumiUser']);

  bool get isLoggedIn => token != null && user != null;

  /// Whether finished episodes and chapters are marked on Bangumi.
  bool get autoSync => appdata.settings['bangumiAutoSync'] != false;

  set autoSync(bool value) {
    appdata.settings['bangumiAutoSync'] = value;
    appdata.saveData();
    notifyListeners();
  }

  void resetApi() {
    _api = null;
    _progress = null;
    _calendar = null;
    _calendarFlight = null;
    _watchingGeneration++;
    _watching = null;
    _watchingFlight = null;
    outageCooldown.clear();
    notifyListeners();
  }

  /// Fetches subject metadata, persisting valid responses to [metaCache] and
  /// respecting [outageCooldown] unless [forceRefresh] is true (manual retry).
  Future<BangumiSubject> fetchSubject(
    int subjectId, {
    CancelToken? cancelToken,
    Duration? totalTimeout,
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final remaining = outageCooldown.remaining(
        BangumiOutageCooldown.scopeSubject,
      );
      if (remaining != null) {
        throw BangumiException(
          null,
          'Bangumi temporarily unavailable (${remaining.inSeconds}s)',
          code: 'cooldown',
        );
      }
    }
    try {
      final value = await api.subject(
        subjectId,
        cancelToken: cancelToken,
        totalTimeout: totalTimeout,
      );
      outageCooldown.recordSuccess(BangumiOutageCooldown.scopeSubject);
      await metaCache.writeSubject(subjectId, value);
      return value;
    } catch (e) {
      outageCooldown.recordFailure(BangumiOutageCooldown.scopeSubject, e);
      rethrow;
    }
  }

  /// Fetches main episodes, persisting valid non-empty responses to [metaCache]
  /// and respecting [outageCooldown] unless [forceRefresh] is true.
  Future<List<BangumiEpisode>> fetchEpisodes(
    int subjectId, {
    CancelToken? cancelToken,
    Duration? totalTimeout,
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final remaining = outageCooldown.remaining(
        BangumiOutageCooldown.scopeEpisodes,
      );
      if (remaining != null) {
        throw BangumiException(
          null,
          'Bangumi temporarily unavailable (${remaining.inSeconds}s)',
          code: 'cooldown',
        );
      }
    }
    try {
      final value = await api.episodes(
        subjectId,
        cancelToken: cancelToken,
        totalTimeout: totalTimeout,
      );
      outageCooldown.recordSuccess(BangumiOutageCooldown.scopeEpisodes);
      await metaCache.writeEpisodes(subjectId, value);
      return value;
    } catch (e) {
      outageCooldown.recordFailure(BangumiOutageCooldown.scopeEpisodes, e);
      rethrow;
    }
  }

  Future<BangumiCacheEntry<BangumiSubject>?> cachedSubject(int subjectId) =>
      metaCache.readSubject(subjectId);

  Future<BangumiCacheEntry<List<BangumiEpisode>>?> cachedEpisodes(
    int subjectId,
  ) => metaCache.readEpisodes(subjectId);

  BangumiLocalProgress localProgress(int subjectId) {
    var history = HistoryManager().find(
      bangumiHistoryId(subjectId),
      ComicType.bangumi,
    );
    if (history != null) return bangumiHistoryProgress(history);
    // Read the previous version's progress until playback creates history.
    return preferences.localProgress(subjectId);
  }

  /// Resolves the most recent valid watch progress across `bangumi:$subjectId`
  /// and all independently stored source histories bound to [subjectId].
  EffectiveWatchProgress effectiveProgress(
    int subjectId, {
    List<BangumiEpisode> bangumiEpisodes = const [],
    Map<(String, String), List<VideoEpisode>> chaptersBySource = const {},
  }) {
    final bangumiHistory = HistoryManager().find(
      bangumiHistoryId(subjectId),
      ComicType.bangumi,
    );
    final legacy = bangumiHistory == null
        ? preferences.localProgress(subjectId)
        : null;
    final sources = <BoundSourceHistory>[];
    for (final entry in preferences.bindingsForSubject(subjectId).entries) {
      final h = HistoryManager().find(
        entry.key.id,
        ComicType.fromKey(entry.key.sourceKey),
      );
      if (h == null) continue;
      sources.add(BoundSourceHistory(
        sourceKey: entry.key.sourceKey,
        sourceId: entry.key.id,
        binding: entry.value,
        history: h,
        chapters: chaptersBySource[(entry.key.sourceKey, entry.key.id)],
      ));
    }
    return resolveEffectiveWatchProgress(
      subjectId: subjectId,
      bangumiHistory: bangumiHistory,
      legacyProgress: legacy,
      bangumiEpisodes: bangumiEpisodes,
      sourceHistories: sources,
    );
  }

  Map<({String sourceKey, String id}), BangumiBinding> bindingsForSubject(
    int subjectId,
  ) => preferences.bindingsForSubject(subjectId);

  void clearLegacyProgress(int subjectId) =>
      preferences.clearLegacyProgress(subjectId);

  BangumiSourceChoice? sourceChoice(int subjectId) =>
      preferences.sourceChoice(subjectId);

  void chooseSource(int subjectId, String sourceKey, String id) =>
      preferences.chooseSource(subjectId, sourceKey, id);

  List<String> customAliases(int subjectId) =>
      preferences.customAliases(subjectId);

  void addCustomAlias(int subjectId, String alias) =>
      preferences.addCustomAlias(subjectId, alias);

  String? sourceKeyword(int subjectId, String sourceKey) =>
      preferences.sourceKeyword(subjectId, sourceKey);

  void rememberKeyword(int subjectId, String sourceKey, String keyword) =>
      preferences.rememberKeyword(subjectId, sourceKey, keyword);

  BangumiManualChoice? manualSourceChoice(int subjectId, String sourceKey) =>
      preferences.manualSourceChoice(subjectId, sourceKey);

  void rememberSourceResult(int subjectId, Comic comic) =>
      preferences.rememberSourceResult(subjectId, comic);

  BangumiApi? _api;

  BangumiProgress? _progress;

  /// The API with the current token.
  BangumiApi get api {
    if (_api == null || _api!.token != token) {
      _api = BangumiApi(token: token);
      _progress = null;
    }
    return _api!;
  }

  /// Progress of the logged in user. Only while logged in.
  BangumiProgress get progress {
    var api = this.api;
    return _progress ??= BangumiProgress(api, user!.username);
  }

  /// Checks [token] and keeps it.
  Future<BangumiUser> login(String token) async {
    var user = await BangumiApi(token: token).me();
    appdata.settings['bangumiToken'] = token;
    appdata.settings['bangumiUser'] = user.toJson();
    await appdata.saveData();
    _marked.clear();
    _watchingGeneration++;
    _watching = null;
    notifyListeners();
    return user;
  }

  void logout() {
    appdata.settings['bangumiToken'] = '';
    appdata.settings['bangumiUser'] = null;
    appdata.saveData();
    reloadSyncedSignIn();
  }

  void reloadSyncedSignIn() {
    _api = null;
    _progress = null;
    _marked.clear();
    _watchingGeneration++;
    _watching = null;
    _watchingFlight = null;
    notifyListeners();
  }

  BangumiBinding? bindingOf(String sourceKey, String id) =>
      preferences.bindingOf(sourceKey, id);

  void bind(String sourceKey, String id, BangumiBinding binding) {
    preferences.bind(sourceKey, id, binding);
    notifyListeners();
  }

  void unbind(String sourceKey, String id) {
    preferences.unbind(sourceKey, id);
    notifyListeners();
  }

  /// Episodes and chapters marked in this run, by subject and number on
  /// Bangumi (`<subject>:<number>`), so that each is marked once.
  final _marked = <String>{};

  /// Marks the episode or chapter titled [title] of a comic or video as
  /// finished on Bangumi if the comic or video is linked to a subject.
  /// [position] is its position in its group, from 1, used if the title
  /// has no number. [subjectNumber], if known (from the 集对应), is used
  /// instead of the title.
  Future<BangumiSyncResult> onFinished({
    required String sourceKey,
    required String id,
    required String title,
    required int position,
    int? subjectNumber,
  }) async {
    if (!autoSync || !isLoggedIn) {
      return const BangumiSyncSkipped();
    }
    var binding = bindingOf(sourceKey, id);
    if (binding == null) return const BangumiSyncSkipped();
    var number = subjectNumber ?? binding.subjectNumberOf(title, position);
    if (number == null) return const BangumiSyncSkipped();
    // The number on Bangumi, as sources linked to a subject may number it
    // differently.
    var key = '${binding.subjectId}:$number';
    if (!_marked.add(key)) return const BangumiSyncSkipped();
    try {
      var marked = await progress.markFinished(binding, number);
      if (marked == null) {
        Log.info('Bangumi', 'Nothing to mark for $title in $key');
        // No such episode: tried again, e.g. once the offset is fixed. A
        // chapter already read stays done.
        if (!binding.isBook) _marked.remove(key);
        return const BangumiSyncSkipped();
      }
      Log.info('Bangumi', 'Marked $marked of ${binding.subjectId}');
      return BangumiSyncMarked(marked, binding.isBook);
    } catch (e, s) {
      // Tried again the next time it is finished.
      _marked.remove(key);
      Log.error('Bangumi', 'Failed to mark $key: $e', s);
      return BangumiSyncFailed(e);
    }
  }

  List<List<BangumiSubject>>? _calendar;

  DateTime? _calendarTime;

  Future<List<List<BangumiSubject>>>? _calendarFlight;

  /// The anime airing this season by weekday, Monday first. Loaded at most
  /// once an hour, sharing any concurrent in-flight request.
  Future<List<List<BangumiSubject>>> calendar({bool refresh = false}) {
    var time = _calendarTime;
    if (_calendar != null &&
        !refresh &&
        time != null &&
        DateTime.now().difference(time) < const Duration(hours: 1)) {
      return Future.value(_calendar!);
    }
    if (!refresh && _calendarFlight != null) {
      return _calendarFlight!;
    }
    late final Future<List<List<BangumiSubject>>> flight;
    flight = api.calendar().then((value) {
      _calendar = value;
      _calendarTime = DateTime.now();
      return value;
    }).whenComplete(() {
      if (identical(_calendarFlight, flight)) _calendarFlight = null;
    });
    _calendarFlight = flight;
    return flight;
  }

  int _watchingGeneration = 0;
  Set<int>? _watching;
  Future<Set<int>>? _watchingFlight;
  String? _watchingFlightAccount;

  /// Anime being watched by the user, empty if not logged in. Concurrent
  /// calls for the same account share one in-flight request.
  Future<Set<int>> watching({bool refresh = false}) {
    var user = this.user;
    if (!isLoggedIn || user == null) return Future.value({});
    if (_watching != null && !refresh) return Future.value(_watching!);
    final account = token;
    if (!refresh &&
        _watchingFlight != null &&
        _watchingFlightAccount == account) {
      return _watchingFlight!;
    }
    final generation = ++_watchingGeneration;
    late final Future<Set<int>> flight;
    flight = api
        .collectedSubjects(
          user.username,
          subjectType: BangumiSubjectType.anime,
          type: BangumiCollectionType.doing,
        )
        .then((result) {
          if (account != token || this.user?.username != user.username) {
            return <int>{};
          }
          if (generation == _watchingGeneration) _watching = result;
          return result;
        })
        .whenComplete(() {
          if (identical(_watchingFlight, flight)) {
            _watchingFlight = null;
            _watchingFlightAccount = null;
          }
        });
    _watchingFlight = flight;
    _watchingFlightAccount = account;
    return flight;
  }
}

class BangumiPlaybackContext {
  final BangumiSubject subject;
  final List<BangumiEpisode> episodes;
  final List<Comic> candidates;
  final List<Comic> matchedCandidates;
  final int number;

  /// Whether [number] reliably corresponds to a Bangumi main episode (and
  /// binding/offset are trusted). When false, watch progress must be saved only
  /// to the playback source's own history and never synced to Bangumi.
  final bool reliableMapping;

  const BangumiPlaybackContext({
    required this.subject,
    required this.episodes,
    required this.candidates,
    this.matchedCandidates = const [],
    required this.number,
    this.reliableMapping = true,
  });

  BangumiPlaybackContext at(int number, {bool? reliableMapping}) =>
      BangumiPlaybackContext(
        subject: subject,
        episodes: episodes,
        candidates: candidates,
        matchedCandidates: matchedCandidates,
        number: number,
        reliableMapping: reliableMapping ?? this.reliableMapping,
      );

  /// Returns a copy with refreshed Bangumi metadata without touching active
  /// playback identity, episode number, or candidates.
  BangumiPlaybackContext withMetadata({
    BangumiSubject? subject,
    List<BangumiEpisode>? episodes,
  }) => BangumiPlaybackContext(
    subject: subject ?? this.subject,
    episodes: episodes ?? this.episodes,
    candidates: candidates,
    matchedCandidates: matchedCandidates,
    number: number,
    reliableMapping: reliableMapping,
  );
}
