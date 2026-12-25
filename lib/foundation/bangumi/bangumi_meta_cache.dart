import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/log.dart';

import 'bangumi_api.dart';
import 'bangumi_models.dart';

/// Storage seam for [BangumiMetaCache] so unit tests can use an in-memory map
/// instead of SQLite/disk files.
abstract interface class BangumiMetaStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value, Duration retain);
}

class CacheManagerBangumiMetaStorage implements BangumiMetaStorage {
  const CacheManagerBangumiMetaStorage();

  @override
  Future<String?> read(String key) async {
    try {
      final file = await CacheManager().findCache(
        key,
        retain: BangumiMetaCache.maxRetention,
      );
      if (file == null) return null;
      return await file.readAsString();
    } catch (e) {
      Log.warning('Bangumi', 'Failed to read metadata cache $key: $e');
      return null;
    }
  }

  @override
  Future<void> write(String key, String value, Duration retain) async {
    try {
      await CacheManager().writeCache(
        key,
        utf8.encode(value),
        retain.inMilliseconds,
      );
    } catch (e) {
      Log.warning('Bangumi', 'Failed to write metadata cache $key: $e');
    }
  }
}

class BangumiCacheEntry<T> {
  const BangumiCacheEntry({
    required this.value,
    required this.savedAt,
    required this.stale,
  });

  final T value;
  final DateTime savedAt;
  final bool stale;
}

/// Persistent SWR + stale-if-error cache for Bangumi subject and episode
/// metadata. Stored in [CacheManager] (not `appdata.settings`) so cloud sync
/// and backups are never bloated.
class BangumiMetaCache {
  BangumiMetaCache({
    BangumiMetaStorage? storage,
    DateTime Function()? now,
  }) : _storage = storage ?? const CacheManagerBangumiMetaStorage(),
       _now = now ?? DateTime.now;

  static const Duration subjectFreshTtl = Duration(hours: 24);
  static const Duration episodesFreshTtl = Duration(hours: 6);
  static const Duration maxRetention = Duration(days: 90);
  static const int _maxMemoryEntries = 200;

  final BangumiMetaStorage _storage;
  final DateTime Function() _now;

  final _subjects = <int, ({BangumiSubject value, DateTime savedAt})>{};
  final _episodes = <int, ({List<BangumiEpisode> value, DateTime savedAt})>{};

  static String subjectKey(int subjectId) => 'bangumi_meta:subject:$subjectId';
  static String episodesKey(int subjectId) => 'bangumi_meta:episodes:$subjectId';

  static bool isValidSubject(BangumiSubject? subject, {int? expectedId}) {
    if (subject == null || subject.id < 1) return false;
    if (expectedId != null && subject.id != expectedId) return false;
    return subject.displayName.trim().isNotEmpty;
  }

  static bool isValidEpisodes(List<BangumiEpisode>? episodes) {
    if (episodes == null || episodes.isEmpty) return false;
    return episodes.every((e) => e.id > 0);
  }

  BangumiCacheEntry<BangumiSubject>? peekSubject(int subjectId) {
    final hit = _subjects[subjectId];
    if (hit == null) return null;
    final age = _now().difference(hit.savedAt);
    if (age >= maxRetention) {
      _subjects.remove(subjectId);
      return null;
    }
    return BangumiCacheEntry(
      value: hit.value,
      savedAt: hit.savedAt,
      stale: age.isNegative || age >= subjectFreshTtl,
    );
  }

  BangumiCacheEntry<List<BangumiEpisode>>? peekEpisodes(int subjectId) {
    final hit = _episodes[subjectId];
    if (hit == null) return null;
    final age = _now().difference(hit.savedAt);
    if (age >= maxRetention) {
      _episodes.remove(subjectId);
      return null;
    }
    return BangumiCacheEntry(
      value: List.unmodifiable(hit.value),
      savedAt: hit.savedAt,
      stale: age.isNegative || age >= episodesFreshTtl,
    );
  }

  Future<BangumiCacheEntry<BangumiSubject>?> readSubject(int subjectId) async {
    final mem = peekSubject(subjectId);
    if (mem != null) return mem;
    final raw = await _storage.read(subjectKey(subjectId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final savedAtMs = decoded['savedAt'];
      if (savedAtMs is! int) return null;
      final savedAt = DateTime.fromMillisecondsSinceEpoch(savedAtMs);
      final age = _now().difference(savedAt);
      if (age >= maxRetention) return null;
      final subject = BangumiSubject.fromJson(decoded['data']);
      if (!isValidSubject(subject, expectedId: subjectId)) return null;
      _putMemory(_subjects, subjectId, (value: subject!, savedAt: savedAt));
      return BangumiCacheEntry(
        value: subject,
        savedAt: savedAt,
        stale: age.isNegative || age >= subjectFreshTtl,
      );
    } catch (e) {
      Log.warning('Bangumi', 'Ignoring corrupt subject cache $subjectId: $e');
      return null;
    }
  }

  Future<BangumiCacheEntry<List<BangumiEpisode>>?> readEpisodes(
    int subjectId,
  ) async {
    final mem = peekEpisodes(subjectId);
    if (mem != null) return mem;
    final raw = await _storage.read(episodesKey(subjectId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final savedAtMs = decoded['savedAt'];
      final items = decoded['data'];
      if (savedAtMs is! int || items is! List) return null;
      final savedAt = DateTime.fromMillisecondsSinceEpoch(savedAtMs);
      final age = _now().difference(savedAt);
      if (age >= maxRetention) return null;
      final episodes = <BangumiEpisode>[
        for (final item in items) ?BangumiEpisode.fromJson(item),
      ];
      if (!isValidEpisodes(episodes)) return null;
      _putMemory(
        _episodes,
        subjectId,
        (value: List<BangumiEpisode>.unmodifiable(episodes), savedAt: savedAt),
      );
      return BangumiCacheEntry(
        value: List.unmodifiable(episodes),
        savedAt: savedAt,
        stale: age.isNegative || age >= episodesFreshTtl,
      );
    } catch (e) {
      Log.warning('Bangumi', 'Ignoring corrupt episodes cache $subjectId: $e');
      return null;
    }
  }

  /// Stores [subject] only if valid; never overwrites a valid entry with an
  /// empty/invalid subject.
  Future<bool> writeSubject(int subjectId, BangumiSubject subject) async {
    if (!isValidSubject(subject, expectedId: subjectId)) {
      return false;
    }
    final savedAt = _now();
    final encoded = jsonEncode({
      'savedAt': savedAt.millisecondsSinceEpoch,
      'data': subject.toJson(),
    });
    _putMemory(_subjects, subjectId, (value: subject, savedAt: savedAt));
    await _storage.write(subjectKey(subjectId), encoded, maxRetention);
    return true;
  }

  /// Stores [episodes] only if non-empty and valid; abnormal empty lists never
  /// overwrite valid cached episodes.
  Future<bool> writeEpisodes(
    int subjectId,
    List<BangumiEpisode> episodes,
  ) async {
    if (!isValidEpisodes(episodes)) {
      return false;
    }
    final copy = List<BangumiEpisode>.unmodifiable(episodes);
    final savedAt = _now();
    final encoded = jsonEncode({
      'savedAt': savedAt.millisecondsSinceEpoch,
      'data': [for (final e in copy) e.toJson()],
    });
    _putMemory(_episodes, subjectId, (value: copy, savedAt: savedAt));
    await _storage.write(episodesKey(subjectId), encoded, maxRetention);
    return true;
  }

  void clearMemory() {
    _subjects.clear();
    _episodes.clear();
  }

  static void _putMemory<T>(Map<int, T> map, int key, T value) {
    map.remove(key);
    map[key] = value;
    while (map.length > _maxMemoryEntries) {
      map.remove(map.keys.first);
    }
  }
}

/// Lightweight, per-endpoint-scope outage cooldown separate from `EchBackoff`.
/// Prevents hammering an unreachable or timing-out Bangumi endpoint while
/// still allowing manual retries (`forceRefresh: true`) to bypass it.
class BangumiOutageCooldown {
  BangumiOutageCooldown({
    this.threshold = 2,
    this.duration = const Duration(seconds: 45),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const String scopeSubject = 'subject';
  static const String scopeEpisodes = 'episodes';
  static const String scopeCollection = 'collection';

  final int threshold;
  final Duration duration;
  final DateTime Function() _now;

  final _failures = <String, int>{};
  final _until = <String, DateTime>{};

  static bool isCancelled(Object error) =>
      error is DioException && CancelToken.isCancel(error) ||
      error is BangumiException &&
          error.cause is DioException &&
          CancelToken.isCancel(error.cause as DioException);

  /// Only transient transport/timeout/5xx failures trigger outage cooldown.
  /// 4xx responses and user cancellations never trigger it.
  static bool isOutageError(Object error) {
    if (isCancelled(error)) return false;
    if (error is TimeoutException) return true;
    if (error is DioException) {
      final code = error.response?.statusCode;
      if (code != null && code >= 400 && code < 500) return false;
      return switch (error.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.connectionError => true,
        DioExceptionType.badResponse => code != null && code >= 500,
        _ => false,
      };
    }
    if (error is BangumiException) {
      final code = error.statusCode;
      if (code != null && code >= 400 && code < 500) return false;
      if (code != null && code >= 500) return true;
      if (error.cause != null) return isOutageError(error.cause!);
      return false;
    }
    return false;
  }

  Duration? remaining(String scope) {
    final until = _until[scope];
    if (until == null) return null;
    final left = until.difference(_now());
    if (left <= Duration.zero) {
      _until.remove(scope);
      return null;
    }
    return left;
  }

  bool inCooldown(String scope) => remaining(scope) != null;

  void recordSuccess(String scope) {
    _failures.remove(scope);
    _until.remove(scope);
  }

  void recordFailure(String scope, Object error) {
    if (!isOutageError(error)) return;
    final count = (_failures[scope] ?? 0) + 1;
    _failures[scope] = count;
    if (count >= threshold) {
      _until[scope] = _now().add(duration);
      _failures[scope] = 0;
      Log.warning(
        'Bangumi',
        'Outage cooldown active for $scope (${duration.inSeconds}s)',
      );
    }
  }

  void clear([String? scope]) {
    if (scope == null) {
      _failures.clear();
      _until.clear();
    } else {
      _failures.remove(scope);
      _until.remove(scope);
    }
  }
}
