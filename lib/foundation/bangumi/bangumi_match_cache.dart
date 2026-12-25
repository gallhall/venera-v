/// JSON-only match memory, independent of widgets and source implementations.
class BangumiMatchCache {
  BangumiMatchCache(this.data, {DateTime Function()? now})
      : now = now ?? DateTime.now;
  final Map<String, dynamic> data;
  final DateTime Function() now;
  static const storageKey = 'bangumiMatchCache';
  static String key(int subjectId, String sourceKey) => '$subjectId@$sourceKey';

  Map<String, dynamic> _entries() {
    final stored = data[storageKey];
    return {if (stored is Map)
      for (final e in stored.entries)
        if (e.key is String) e.key as String: e.value};
  }

  bool _wellFormed(Object? entry) =>
      entry is Map &&
      entry['time'] is int &&
      entry['candidates'] is List &&
      entry['keyword'] is String &&
      entry['exactIds'] is List &&
      (entry['candidates'] as List).every((c) => c is Map &&
          c['id'] is String && c['title'] is String && c['cover'] is String);

  bool _fresh(Object? entry) {
    if (!_wellFormed(entry)) return false;
    final map = entry as Map;
    final age = now().millisecondsSinceEpoch - (map['time'] as int);
    final ttl = map['matchedId'] is String ? const Duration(days: 7) :
        const Duration(hours: 6);
    return age >= 0 && age < ttl.inMilliseconds;
  }

  /// Whether [entry] is still within its fresh TTL.
  bool isFresh(Object? entry) => _fresh(entry);

  /// [showRaw] is passed for RSS sources: an entry made under the other raw
  /// setting, or before it was recorded, may name an item with no release
  /// left to play (or miss one), so it is searched again.
  ///
  /// When [allowStale] is true, a well-formed entry past its TTL is still
  /// returned for stale-if-error / offline fallback.
  Map? read(int subjectId, String sourceKey, {bool? showRaw,
      bool allowStale = false}) {
    final entry = _entries()[key(subjectId, sourceKey)];
    if (showRaw != null && entry is Map && entry['showRaw'] != showRaw) {
      return null;
    }
    if (_fresh(entry)) return entry as Map;
    if (allowStale && _wellFormed(entry)) return entry as Map;
    return null;
  }

  void remove(int subjectId, String sourceKey) {
    data[storageKey] = _entries()
      ..removeWhere((_, value) => !_fresh(value))
      ..remove(key(subjectId, sourceKey));
  }

  void store(int subjectId, String sourceKey, {
    required List<Map<String, String>> candidates,
    required String? matchedId,
    required List<String> exactIds,
    required String keyword,
    Map<String, String> resultKeywords = const {},
    Object? error,
    bool onlyWithoutChineseSubtitles = false,
    bool? showRaw,
  }) {
    final entries = _entries()..removeWhere((_, value) => !_fresh(value));
    final identity = key(subjectId, sourceKey);
    entries.remove(identity);
    if (error == null) {
      entries[identity] = {'candidates': candidates, 'matchedId': matchedId,
        'exactIds': exactIds, 'keyword': keyword, 'resultKeywords': resultKeywords,
        'time': now().millisecondsSinceEpoch,
        'onlyWithoutChineseSubtitles': onlyWithoutChineseSubtitles,
        'showRaw': showRaw};
    }
    final ordered = entries.entries.toList()..sort((a, b) =>
      (a.value['time'] as int).compareTo(b.value['time'] as int));
    data[storageKey] = Map.fromEntries(ordered.skip(
      (ordered.length - 500).clamp(0, ordered.length)));
  }
}
