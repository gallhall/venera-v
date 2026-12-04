import 'danmaku_models.dart';

/// Indexes the hints once per loaded set of comments. Targets are checked
/// against the current video duration after applying the danmaku offset.
class DanmakuAirborne {
  DanmakuAirborne(Iterable<DanmakuComment> comments) {
    for (var comment in comments) {
      final target = comment.airborneTarget ??
          _parseCue(comment.motion?.text ?? comment.text);
      if (target != null) _targets[comment] = target;
    }
  }

  final _targets = <DanmakuComment, Duration>{};
  late final _ordered = _targets.values.toSet().toList()..sort();

  Duration? targetFor(
    DanmakuComment comment,
    Duration duration,
    Duration offset,
  ) {
    final raw = _targets[comment];
    if (raw == null) return null;
    return _inVideo(raw + offset, duration);
  }

  List<Duration> points(Duration duration, Duration offset) => [
    for (var raw in _ordered)
      if (_inVideo(raw + offset, duration) case final target?) target,
  ];

  static Duration? _inVideo(Duration target, Duration duration) =>
      target >= Duration.zero && target < duration ? target : null;
}

final _cue = RegExp(r'空降|跳伞|跳傘|跳到|跳转|跳轉|快进到|快進到|指路|正片');
final _rejectedCue = RegExp(
  r'(?:不要|别|別|不能|禁止)\s*(?:空降|跳伞|跳傘|跳到|跳转|跳轉|快进|快進)'
  r'|空降(?:成功|失败|失敗)|正片结束|正片結束',
);
const _chineseDigits = '零一二三四五六七八九';
final _timestamp = RegExp(
  r'(?<![\d:])(\d{1,2}):(\d{2})(?::(\d{2}))?(?![\d:])'
  r'|([0-9零〇一二两兩三四五六七八九十]{1,3})\s*分(?:钟|鐘)?\s*'
  r'([0-9零〇一二两兩三四五六七八九十]{1,3})\s*秒',
);

Duration? _parseCue(String text) {
  if (text.length > 160 ||
      !_cue.hasMatch(text) ||
      _rejectedCue.hasMatch(text)) {
    return null;
  }
  final normalized = String.fromCharCodes(
    text.codeUnits.map(
      (unit) => unit >= 0xff10 && unit <= 0xff1a ? unit - 0xfee0 : unit,
    ),
  );
  final matches = _timestamp.allMatches(normalized).iterator;
  if (!matches.moveNext()) return null;
  final match = matches.current;
  if (matches.moveNext()) return null;

  if (match[4] case final minutes?) {
    return _asDuration(0, _readNumber(minutes), _readNumber(match[5]!));
  }
  final first = int.parse(match[1]!);
  final second = int.parse(match[2]!);
  final last = match[3];
  if (last == null) return _asDuration(0, first, second);
  if (second >= 60) return null;
  return _asDuration(first, second, int.parse(last));
}

int? _readNumber(String text) {
  final normalized = text.replaceAll('〇', '零').replaceAll(RegExp('[两兩]'), '二');
  final decimal = int.tryParse(normalized);
  if (decimal != null) return decimal;
  if (normalized.length == 1 && normalized != '十') {
    return _chineseDigits.indexOf(normalized);
  }
  final parts = normalized.split('十');
  if (parts.length != 2 || parts.any((part) => part.length > 1)) return null;
  final tens = parts.first.isEmpty ? 1 : _chineseDigits.indexOf(parts.first);
  final units = parts.last.isEmpty ? 0 : _chineseDigits.indexOf(parts.last);
  return tens >= 0 && units >= 0 ? tens * 10 + units : null;
}

Duration? _asDuration(int hours, int? minutes, int? seconds) {
  if (minutes == null ||
      minutes < 0 ||
      seconds == null ||
      seconds < 0 ||
      seconds >= 60) {
    return null;
  }
  return Duration(hours: hours, minutes: minutes, seconds: seconds);
}

String airborneTimeLabel(Duration position) {
  final minutes = position.inMinutes;
  final seconds = (position.inSeconds % 60).toString().padLeft(2, '0');
  if (minutes < 60) return '${minutes.toString().padLeft(2, '0')}:$seconds';
  final minuteWithinHour = (minutes % 60).toString().padLeft(2, '0');
  return '${position.inHours}:$minuteWithinHour:$seconds';
}
