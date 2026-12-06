import 'package:venera/foundation/appdata.dart';

import 'danmaku_motion.dart';

enum DanmakuSource {
  bilibili('Bilibili'),
  dandanplay('DanDanPlay');

  const DanmakuSource(this.label);

  final String label;

  /// The preferred source first; the other one is the fallback.
  static List<DanmakuSource> get order => [
    preferred,
    for (var s in values) if (s != preferred) s,
  ];

  static DanmakuSource get preferred =>
      appdata.settings['danmakuSource'] == 'dandanplay'
          ? dandanplay : bilibili;

  static DanmakuSource? parse(Object? name) {
    for (var s in values) {
      if (s.name == name) {
        return s;
      }
    }
    return null;
  }
}

class DanmakuEpisode {
  final int id;
  final String title;
  final String number;

  /// Bilibili only: the length, which gives the number of comment segments.
  final Duration? duration;

  /// Bilibili's video ID for discussion, distinct from the danmaku CID.
  final int? bilibiliAid;

  /// Position in the season before trailers have been removed.
  final int? bilibiliIndex;

  const DanmakuEpisode(this.id, this.title, this.number, {
    this.duration,
    this.bilibiliAid,
    this.bilibiliIndex,
  });

  factory DanmakuEpisode.fromJson(Map json) => DanmakuEpisode(
    (json['episodeId'] as num).toInt(),
    json['episodeTitle'] as String? ?? '',
    '${json['episodeNumber'] ?? ''}',
  );
}

class DanmakuAnime {
  final int id;
  final String title;
  final List<DanmakuEpisode> episodes;
  final String? type;
  final DateTime? startDate;
  final int? episodeCount;
  final DanmakuSource source;

  /// Other names that count for matching, such as Bilibili's original title.
  final List<String> altTitles;

  const DanmakuAnime(this.id, this.title, this.episodes, {
    this.type,
    this.startDate,
    this.episodeCount,
    this.source = DanmakuSource.dandanplay,
    this.altTitles = const [],
  });

  factory DanmakuAnime.fromJson(Map json) {
    var episodes = json['episodes'] as List?;
    var startDate = DateTime.tryParse(json['startDate'] as String? ?? '');
    if (json['startDate'] == null) {
      for (var e in episodes ?? const []) {
        var date = DateTime.tryParse(e['airDate'] as String? ?? '');
        if (date != null && (startDate == null || date.isBefore(startDate))) {
          startDate = date;
        }
      }
    }
    return DanmakuAnime(
      (json['animeId'] as num).toInt(),
      json['animeTitle'] as String? ?? '',
      [
        for (var e in episodes ?? const [])
          DanmakuEpisode.fromJson(e as Map),
      ],
      type: json['type'] as String?,
      startDate: startDate,
      episodeCount: (json['episodeCount'] as num?)?.toInt() ?? episodes?.length,
    );
  }
}

class DanmakuComment {
  final double time;
  final int mode;
  final int color;
  final String text;
  final Duration? airborneTarget;
  final bool gradient;
  final int? fontSize;
  final DanmakuMotion? motion;

  const DanmakuComment(this.time, this.mode, this.color, this.text, {
    this.airborneTarget,
    this.gradient = false,
    this.fontSize,
    this.motion,
  });

  static DanmakuComment? fromFields(
    double time,
    int mode,
    int color,
    String text, {
    Duration? airborneTarget,
    bool gradient = false,
    int? fontSize,
  }) {
    if (!time.isFinite || time < 0 || mode < 1 || mode > 7 ||
        color < 0 || color > 0xffffff || text.isEmpty) {
      return null;
    }
    final motion = mode == 7 ? DanmakuMotion.parse(text) : null;
    if (mode == 7 && motion == null) return null;
    return DanmakuComment(time, mode <= 3 ? 1 : mode, color, text,
      airborneTarget: airborneTarget, gradient: gradient,
      fontSize: fontSize, motion: motion);
  }

  static DanmakuComment? parse(Object? json) {
    if (json is! Map || json['p'] is! String || json['m'] is! String) {
      return null;
    }
    var parts = (json['p'] as String).split(',');
    if (parts.length < 4) {
      return null;
    }
    var time = double.tryParse(parts[0]);
    var mode = int.tryParse(parts[1]);
    var color = int.tryParse(parts[2]);
    var text = (json['m'] as String).trim();
    if (time == null || mode == null || color == null) return null;
    var airborneMs = json['airborneMs'];
    var fontSize = json['fontSize'];
    return fromFields(time, mode, color, text,
      airborneTarget: airborneMs is int && airborneMs >= 0 &&
          airborneMs <= 999999999
          ? Duration(milliseconds: airborneMs) : null,
      gradient: json['gradient'] == true,
      fontSize: fontSize is int ? fontSize : null);
  }
}

DanmakuEpisode? matchDanmakuEpisode(
  List<DanmakuEpisode> episodes, {
  num? ep,
  num? sort,
  required int index,
  bool preferSort = false,
}) {
  for (var target in preferSort ? [sort, ep] : [ep, sort]) {
    if (target == null) {
      continue;
    }
    for (var episode in episodes) {
      if (num.tryParse(episode.number) == target) {
        return episode;
      }
    }
  }
  if (episodes.any((episode) => episode.bilibiliIndex != null)) {
    return episodes.where((episode) => episode.bilibiliIndex == index).firstOrNull;
  }
  return index >= 0 && index < episodes.length ? episodes[index] : null;
}

String _halfWidthDanmakuTitle(String title) => String.fromCharCodes(
  title.runes.map((c) => c == 0x3000 ? 32
      : c >= 0xff01 && c <= 0xff5e ? c - 0xfee0 : c),
);

String cleanDanmakuTitle(String title) {
  return _halfWidthDanmakuTitle(title)
      .replaceAll(RegExp(
          r'第\s*[零〇一二两兩三四五六七八九十百千\d]+\s*(?:部分|クール|季|期|部|篇)'), ' ')
      .replaceAll(RegExp(
          r'\b(?:season|part|cour)\s*\d+\b|\b\d+(?:st|nd|rd|th)\s+season\b|\bs\d+\b',
          caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\(\s*\d{4}\s*\)\s*$'), ' ')
      .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

List<String> danmakuTitleVariants(Iterable<String> names) {
  var seen = <String>{}, result = <String>[];
  for (var name in names) {
    for (var value in [name.trim(), cleanDanmakuTitle(name)]) {
      if (value.isNotEmpty && seen.add(value.toLowerCase())) {
        result.add(value);
        if (result.length == 6) {
          return result;
        }
      }
    }
  }
  return result;
}

String normalizeDanmakuTitle(String title) => _halfWidthDanmakuTitle(title)
    .toLowerCase()
    .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

/// Sorted comments, with a binary search at each window boundary.
class DanmakuWindow {
  final List<DanmakuComment> comments;
  double position;

  DanmakuWindow(Iterable<DanmakuComment> comments, {this.position = -0.001})
    : comments = List.of(comments)..sort((a, b) => a.time.compareTo(b.time));

  void seek(double target) {
    position = target;
  }

  int _after(double time) {
    var low = 0;
    var high = comments.length;
    while (low < high) {
      var middle = (low + high) ~/ 2;
      if (comments[middle].time <= time) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }

  /// Comments in (from, through], newest first, without moving the cursor.
  Iterable<DanmakuComment> newestBetween(double from, double through) sync* {
    final first = _after(from);
    for (var index = _after(through) - 1; index >= first; index--) {
      yield comments[index];
    }
  }

  List<DanmakuComment> advance(double target) {
    if (target < position) {
      seek(target);
      return [];
    }
    var result = comments.sublist(_after(position), _after(target));
    position = target;
    return result;
  }
}
