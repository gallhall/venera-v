import 'dart:async';
import 'package:venera/utils/translations.dart';

import 'package:flutter/foundation.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/network/network_error.dart';

typedef SourceSpeedSample = ({int elapsedMs, bool ok, int checkedAtMs});

extension SourceSpeedLabel on SourceSpeedSample {
  String label({bool compact = false}) =>
      ok ? "$elapsedMs${compact ? '' : ' '}ms" : 'Failed'.tl;
}

/// Tracks measured search/browse latencies per source and orders search sources
/// by responsiveness when smart sorting is enabled.
class SourceSpeedRegistry extends ChangeNotifier {
  SourceSpeedRegistry._();

  static final instance = SourceSpeedRegistry._();

  factory SourceSpeedRegistry() => instance;

  static const _storageKey = 'searchSourceSpeeds';

  final _samples = <String, SourceSpeedSample>{};
  bool _loaded = false;

  void _ensureLoaded() {
    if (_loaded) return;
    _loaded = true;
    final raw = appdata.implicitData[_storageKey];
    if (raw is! Map) return;
    for (final entry in raw.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key is! String || value is! Map) continue;
      final ms = value['ms'];
      final ok = value['ok'];
      final at = value['at'];
      if (ms is int && ok is bool) {
        _samples[key] = (
          elapsedMs: ms,
          ok: ok,
          checkedAtMs: at is int ? at : 0,
        );
      }
    }
  }

  SourceSpeedSample? operator [](String key) {
    _ensureLoaded();
    return _samples[key];
  }

  Map<String, SourceSpeedSample> get all {
    _ensureLoaded();
    return Map.unmodifiable(_samples);
  }

  void record(String key, {required int elapsedMs, required bool ok}) {
    _ensureLoaded();
    final now = DateTime.now().millisecondsSinceEpoch;
    _samples[key] = (elapsedMs: elapsedMs, ok: ok, checkedAtMs: now);
    final raw = <String, dynamic>{
      for (final entry in _samples.entries)
        entry.key: {
          'ms': entry.value.elapsedMs,
          'ok': entry.value.ok,
          'at': entry.value.checkedAtMs,
        },
    };
    appdata.implicitData[_storageKey] = raw;
    try {
      appdata.writeImplicitData();
    } catch (_) {
      // Tests without App.dataPath still exercise in-memory state.
    }
    notifyListeners();
  }

  @visibleForTesting
  void clear() {
    _samples.clear();
    _loaded = true;
    appdata.implicitData.remove(_storageKey);
    notifyListeners();
  }

  /// Sorts items: succeeded (fastest first) -> untested -> failed (fastest first).
  /// Relative order is preserved on ties.
  List<T> sortBySpeed<T>(Iterable<T> items, String Function(T) keyOf) {
    _ensureLoaded();
    final indexed = items.indexed.toList();
    indexed.sort((a, b) {
      final sa = _samples[keyOf(a.$2)];
      final sb = _samples[keyOf(b.$2)];
      int tier(SourceSpeedSample? s) => s == null ? 1 : (s.ok ? 0 : 2);
      final byTier = tier(sa).compareTo(tier(sb));
      if (byTier != 0) return byTier;
      if (sa != null && sb != null) {
        final bySpeed = sa.elapsedMs.compareTo(sb.elapsedMs);
        if (bySpeed != 0) return bySpeed;
      }
      return a.$1.compareTo(b.$1);
    });
    return [for (final entry in indexed) entry.$2];
  }
}

typedef SourceCheck = ({int? count, String? error, int elapsed});

Future<SourceCheck> checkSourceSearch(
  SearchPageData data,
  String query, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final watch = Stopwatch()..start();
  try {
    final options = [
      for (final option in data.searchOptions ?? <SearchOptions>[])
        option.defaultValue,
    ];
    final response =
        await (data.loadPage?.call(query, 1, options) ??
                data.loadNext!(query, null, options))
            .timeout(timeout);
    if (response.error) {
      return (
        count: null,
        error: friendlyError(
          response.errorMessage ?? '',
          cause: response.errorCause,
        ).summary,
        elapsed: watch.elapsedMilliseconds,
      );
    }
    return (
      count: response.data.length,
      error: null,
      elapsed: watch.elapsedMilliseconds,
    );
  } catch (e) {
    return (
      count: null,
      error: friendlyError(e.toString(), cause: e).summary,
      elapsed: watch.elapsedMilliseconds,
    );
  }
}

/// Probes [sources]' search endpoints concurrently and records their latency.
Future<Map<String, SourceSpeedSample>> measureSearchSources(
  Iterable<ComicSource> sources, {
  String query = 'a',
  Duration timeout = const Duration(seconds: 10),
  int concurrency = 3,
  bool Function()? cancelled,
  void Function(String key, SourceSpeedSample sample)? onResult,
}) async {
  final targets = sources
      .where(
        (s) =>
            s.isEnabled &&
            (s.searchPageData?.loadPage != null ||
                s.searchPageData?.loadNext != null),
      )
      .toList();
  final results = <String, SourceSpeedSample>{};
  final iterator = targets.iterator;

  Future<void> worker() async {
    while (cancelled?.call() != true && iterator.moveNext()) {
      final source = iterator.current;
      final data = source.searchPageData!;
      final check = await checkSourceSearch(data, query, timeout: timeout);
      if (cancelled?.call() == true) return;
      SourceSpeedRegistry().record(
        source.key,
        elapsedMs: check.elapsed,
        ok: check.error == null,
      );
      final sample = SourceSpeedRegistry()[source.key]!;
      results[source.key] = sample;
      onResult?.call(source.key, sample);
    }
  }

  final workerCount = targets.isEmpty
      ? 0
      : concurrency.clamp(1, targets.length);
  await Future.wait(List.generate(workerCount, (_) => worker()));
  return results;
}

/// Probes an explore page when a source does not expose general search.
Future<({int? count, String? error, int elapsed})> checkExploreFallback(
  ExplorePageData page, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  final watch = Stopwatch()..start();
  try {
    if (page.loadPage != null) {
      final res = await page.loadPage!(1).timeout(timeout);
      if (res.error) {
        return (
          count: null,
          error: friendlyError(
            res.errorMessage ?? '',
            cause: res.errorCause,
          ).summary,
          elapsed: watch.elapsedMilliseconds,
        );
      }
      return (
        count: res.data.length,
        error: null,
        elapsed: watch.elapsedMilliseconds,
      );
    }
    if (page.loadNext != null) {
      final res = await page.loadNext!(null).timeout(timeout);
      if (res.error) {
        return (
          count: null,
          error: friendlyError(
            res.errorMessage ?? '',
            cause: res.errorCause,
          ).summary,
          elapsed: watch.elapsedMilliseconds,
        );
      }
      return (
        count: res.data.length,
        error: null,
        elapsed: watch.elapsedMilliseconds,
      );
    }
    if (page.loadMultiPart != null) {
      final res = await page.loadMultiPart!().timeout(timeout);
      if (res.error) {
        return (
          count: null,
          error: friendlyError(
            res.errorMessage ?? '',
            cause: res.errorCause,
          ).summary,
          elapsed: watch.elapsedMilliseconds,
        );
      }
      return (
        count: res.data.length,
        error: null,
        elapsed: watch.elapsedMilliseconds,
      );
    }
    if (page.loadMixed != null) {
      final res = await page.loadMixed!(1).timeout(timeout);
      if (res.error) {
        return (
          count: null,
          error: friendlyError(
            res.errorMessage ?? '',
            cause: res.errorCause,
          ).summary,
          elapsed: watch.elapsedMilliseconds,
        );
      }
      return (
        count: res.data.length,
        error: null,
        elapsed: watch.elapsedMilliseconds,
      );
    }
    return (
      count: null,
      error: 'Unsupported',
      elapsed: watch.elapsedMilliseconds,
    );
  } catch (e) {
    return (
      count: null,
      error: friendlyError(e.toString(), cause: e).summary,
      elapsed: watch.elapsedMilliseconds,
    );
  }
}
