import 'dart:math' as math;

import 'package:venera/foundation/bangumi/bangumi_models.dart';
import 'package:venera/foundation/bangumi/bangumi_playback.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/video/video_episode.dart';

enum EffectiveProgressOrigin { none, bangumi, sourceMapped, sourceOnly }

/// Source history candidate bound to a Bangumi subject.
class BoundSourceHistory {
  const BoundSourceHistory({
    required this.sourceKey,
    required this.sourceId,
    required this.binding,
    required this.history,
    this.chapters,
  });

  final String sourceKey;
  final String sourceId;
  final BangumiBinding binding;
  final History history;

  /// Loaded chapters for [sourceId]. When null, mapping falls back carefully
  /// to `history.ep + binding.offsetFor(subjectId)` only if there is no group
  /// ambiguity.
  final List<VideoEpisode>? chapters;
}

/// Unified view of the most recent valid watch progress across the independent
/// Bangumi history (`bangumi:$subjectId`) and any reliably bound playback
/// source histories (`(sourceKey, sourceId)`). Database records stay separate.
class EffectiveWatchProgress {
  const EffectiveWatchProgress({
    required this.origin,
    required this.bangumiNumber,
    required this.position,
    required this.duration,
    required this.time,
    required this.watched,
    this.sourceKey,
    this.sourceId,
    this.sourceEp,
    this.sourceGroup,
    this.sourceLabel,
    this.history,
  });

  static const empty = EffectiveWatchProgress(
    origin: EffectiveProgressOrigin.none,
    bangumiNumber: 0,
    position: 0,
    duration: 0,
    time: 0,
    watched: {},
  );

  final EffectiveProgressOrigin origin;

  /// Mapped Bangumi main episode number (> 0), or 0 when [isSourceOnly]/empty.
  final int bangumiNumber;
  final int position;
  final int duration;

  /// Milliseconds since epoch of the winning history record.
  final int time;

  /// Union of reliably mapped watched main episode numbers.
  final Set<int> watched;

  final String? sourceKey;
  final String? sourceId;
  final int? sourceEp;
  final int? sourceGroup;
  final String? sourceLabel;
  final History? history;

  bool get hasProgress => origin != EffectiveProgressOrigin.none;
  bool get isSourceOnly => origin == EffectiveProgressOrigin.sourceOnly;
  bool get finished => duration > 0 && position >= duration;

  /// Valid positive resume position, or `null` when at 0:00 or already finished.
  Duration? get resumePosition {
    if (position <= 0 || finished) return null;
    return Duration(seconds: position);
  }
}

/// Resolves the most recent valid watch record between [bangumiHistory] (or
/// [legacyProgress]) and bound [sourceHistories].
///
/// Rules:
/// - Always picks the **most recent** valid record by timestamp (`time`), never
///   max episode number or max position.
/// - Only maps a source record to a Bangumi main episode when the binding,
///   episode number, and offset are reliable (never maps SP/OVA/PV/OP/ED or
///   unnumbered chapters).
/// - When a newer source record cannot be reliably mapped, returns
///   [EffectiveProgressOrigin.sourceOnly] instead of silently falling back to
///   an older Bangumi record.
EffectiveWatchProgress resolveEffectiveWatchProgress({
  required int subjectId,
  History? bangumiHistory,
  BangumiLocalProgress? legacyProgress,
  List<BangumiEpisode> bangumiEpisodes = const [],
  Iterable<BoundSourceHistory> sourceHistories = const [],
}) {
  final watched = <int>{};
  EffectiveWatchProgress? best;

  void consider(EffectiveWatchProgress candidate) {
    if (best == null) {
      best = candidate;
      return;
    }
    if (candidate.time > best!.time) {
      best = candidate;
    } else if (candidate.time == best!.time &&
        candidate.origin == EffectiveProgressOrigin.bangumi &&
        best!.origin != EffectiveProgressOrigin.bangumi) {
      // Deterministic tie-breaker when timestamps match exactly.
      best = candidate;
    }
  }

  // 1. Bangumi history (or legacy preference progress before history exists).
  if (bangumiHistory != null && bangumiHistory.ep > 0) {
    final bp = bangumiHistoryProgress(bangumiHistory);
    watched.addAll(bp.watched);
    consider(EffectiveWatchProgress(
      origin: EffectiveProgressOrigin.bangumi,
      bangumiNumber: bp.episode,
      position: bp.position,
      duration: bp.duration,
      time: bangumiHistory.time.millisecondsSinceEpoch,
      watched: watched,
      history: bangumiHistory,
    ));
  } else if (legacyProgress != null && legacyProgress.episode > 0) {
    watched.addAll(legacyProgress.watched);
    consider(EffectiveWatchProgress(
      origin: EffectiveProgressOrigin.bangumi,
      bangumiNumber: legacyProgress.episode,
      position: legacyProgress.position,
      duration: legacyProgress.duration,
      time: 0,
      watched: watched,
    ));
  } else if (bangumiHistory != null) {
    watched.addAll(bangumiHistoryProgress(bangumiHistory).watched);
  }

  // 2. Independently stored playback source histories bound to [subjectId].
  for (final src in sourceHistories) {
    if (src.binding.subjectId != subjectId || src.binding.isBook) continue;
    final h = src.history;
    final time = h.time.millisecondsSinceEpoch;
    if (h.ep < 1 || time <= 0) continue;

    final offset = src.binding.offsetFor(subjectId);
    final chapters = src.chapters;

    // Collect reliably mapped watched episode numbers into the union.
    if (chapters != null && chapters.isNotEmpty) {
      for (final key in h.readEpisode) {
        final mapped = _mapReadKey(key, chapters, offset, bangumiEpisodes);
        if (mapped != null && mapped > 0) watched.add(mapped);
      }
    }

    final mapping = _mapSourceEpisode(
      h.ep,
      h.group,
      chapters: chapters,
      offset: offset,
      bangumiEpisodes: bangumiEpisodes,
    );

    if (mapping.mappedNumber != null) {
      consider(EffectiveWatchProgress(
        origin: EffectiveProgressOrigin.sourceMapped,
        bangumiNumber: mapping.mappedNumber!,
        position: math.max(0, h.page),
        duration: math.max(0, h.maxPage ?? 0),
        time: time,
        watched: watched,
        sourceKey: src.sourceKey,
        sourceId: src.sourceId,
        sourceEp: h.ep,
        sourceGroup: h.group,
        sourceLabel: mapping.label,
        history: h,
      ));
    } else {
      // Unmappable (SP/OVA/OP/ED/unnumbered/unknown offset): expose raw source
      // progress instead of silently falling back to an older Bangumi record.
      consider(EffectiveWatchProgress(
        origin: EffectiveProgressOrigin.sourceOnly,
        bangumiNumber: 0,
        position: math.max(0, h.page),
        duration: math.max(0, h.maxPage ?? 0),
        time: time,
        watched: watched,
        sourceKey: src.sourceKey,
        sourceId: src.sourceId,
        sourceEp: h.ep,
        sourceGroup: h.group,
        sourceLabel: mapping.label,
        history: h,
      ));
    }
  }

  final winner = best;
  if (winner == null) {
    return watched.isEmpty
        ? EffectiveWatchProgress.empty
        : EffectiveWatchProgress(
            origin: EffectiveProgressOrigin.none,
            bangumiNumber: 0,
            position: 0,
            duration: 0,
            time: 0,
            watched: Set.unmodifiable(watched),
          );
  }
  return EffectiveWatchProgress(
    origin: winner.origin,
    bangumiNumber: winner.bangumiNumber,
    position: winner.position,
    duration: winner.duration,
    time: winner.time,
    watched: Set.unmodifiable(watched),
    sourceKey: winner.sourceKey,
    sourceId: winner.sourceId,
    sourceEp: winner.sourceEp,
    sourceGroup: winner.sourceGroup,
    sourceLabel: winner.sourceLabel,
    history: winner.history,
  );
}

int? _mapReadKey(
  String key,
  List<VideoEpisode> chapters,
  int offset,
  List<BangumiEpisode> bangumiEpisodes,
) {
  final parts = key.split('-').map(int.tryParse).toList();
  final int? ep;
  final int? group;
  if (parts.length == 2 && parts[0] != null && parts[1] != null) {
    group = parts[0];
    ep = parts[1];
  } else if (parts.length == 1 && parts[0] != null) {
    group = null;
    ep = parts[0];
  } else {
    return null;
  }
  return _mapSourceEpisode(
    ep!,
    group,
    chapters: chapters,
    offset: offset,
    bangumiEpisodes: bangumiEpisodes,
  ).mappedNumber;
}

({int? mappedNumber, String? label}) _mapSourceEpisode(
  int ep,
  int? group, {
  required List<VideoEpisode>? chapters,
  required int offset,
  required List<BangumiEpisode> bangumiEpisodes,
}) {
  if (ep < 1) return (mappedNumber: null, label: null);
  if (chapters != null && chapters.isNotEmpty) {
    final index = chapters.fromHistory(ep, group);
    if (index == null || index < 0 || index >= chapters.length) {
      return (mappedNumber: null, label: null);
    }
    final chapter = chapters[index];
    final label = chapter.title.trim().isNotEmpty ? chapter.title.trim() : null;
    if (chapter.id == null) {
      return (mappedNumber: null, label: label);
    }
    final num = BangumiEpisodeNumber.of(chapter.title, ep);
    if (num == null) {
      return (mappedNumber: null, label: label);
    }
    final candidate = num + offset;
    if (candidate < 1) {
      return (mappedNumber: null, label: label);
    }
    if (bangumiEpisodes.isNotEmpty &&
        BangumiEpisodeNumber.match(bangumiEpisodes, candidate) == null) {
      return (mappedNumber: null, label: label);
    }
    return (mappedNumber: candidate, label: label);
  }
  // Grouped history uses an index local to its group. Even a valid
  // Bangumi number cannot prove which group an episode belongs to.
  if (group != null) return (mappedNumber: null, label: null);
  final candidate = ep + offset;
  if (candidate < 1) return (mappedNumber: null, label: null);
  if (bangumiEpisodes.isNotEmpty &&
      BangumiEpisodeNumber.match(bangumiEpisodes, candidate) == null) {
    return (mappedNumber: null, label: null);
  }
  return (mappedNumber: candidate, label: null);
}

/// Whether [title] is blank, matches one of [ids], or is a bare numeric ID.
bool isInvalidWorkTitle(String? title, {Iterable<String?> ids = const []}) {
  if (title == null) return true;
  final trimmed = title.trim();
  if (trimmed.isEmpty) return true;
  for (final id in ids) {
    if (id != null && id.trim().isNotEmpty && trimmed == id.trim()) {
      return true;
    }
  }
  return RegExp(r'^[0-9]+$').hasMatch(trimmed);
}

/// Picks a human-readable title, never returning a bare numeric ID when a
/// better candidate exists.
String resolveDisplayTitle({
  required Iterable<String?> candidates,
  Iterable<String?> ids = const [],
  String fallback = '',
}) {
  String? numericFallback;
  for (final raw in candidates) {
    if (raw == null) continue;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    if (!isInvalidWorkTitle(trimmed, ids: ids)) return trimmed;
    numericFallback ??= trimmed;
  }
  if (fallback.trim().isNotEmpty) return fallback.trim();
  return numericFallback ?? '';
}
