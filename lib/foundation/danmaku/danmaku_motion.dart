import 'dart:convert';

typedef DanmakuPoint = ({double x, double y});

/// The drawable, data-only part of a Bilibili mode 7 comment.
class DanmakuMotion {
  const DanmakuMotion._({
    required this.text,
    required this.points,
    required this.startOpacity,
    required this.endOpacity,
    required this.lifetimeMs,
    required this.moveMs,
    required this.waitMs,
    required this.rotateZ,
    required this.rotateY,
    required this.stroke,
  });

  final String text;
  final List<DanmakuPoint> points;
  final double startOpacity;
  final double endOpacity;
  final int lifetimeMs;
  final int moveMs;
  final int waitMs;
  final double rotateZ;
  final double rotateY;
  final bool stroke;

  static DanmakuMotion? parse(String payload) {
    if (payload.length > 4096 || !payload.startsWith('[')) return null;
    final Object? value;
    try {
      value = jsonDecode(payload);
    } on FormatException {
      return null;
    }
    if (value is! List || value.length < 5) return null;
    final fields = value;
    Object? at(int index) => index < fields.length ? fields[index] : null;

    final start = _point(at(0), at(1));
    final lifetime = _number(at(3));
    final text = at(4);
    if (start == null ||
        lifetime == null ||
        lifetime <= 0 ||
        lifetime > 30 ||
        text is! String ||
        text.trim().isEmpty ||
        text.length > 200) {
      return null;
    }

    final opacity = at(2).toString().split('-');
    final startOpacity = (_number(opacity.first) ?? 1).clamp(0.0, 1.0);
    final endOpacity = (_number(opacity.last) ?? startOpacity).clamp(0.0, 1.0);
    final lifetimeMs = (lifetime * 1000).round().clamp(1, 30000);
    final end = _point(at(7), at(8)) ?? start;
    final waitMs = (_number(at(10)) ?? 0)
        .clamp(0.0, lifetimeMs.toDouble())
        .round();
    final moveMs = (_number(at(9)) ?? lifetimeMs.toDouble())
        .clamp(0.0, lifetimeMs.toDouble())
        .round();

    return DanmakuMotion._(
      text: text.trim().replaceAll('/n', '\n'),
      points: moveMs == 0 ? [start, start] : _route(at(14)) ?? [start, end],
      startOpacity: startOpacity,
      endOpacity: endOpacity,
      lifetimeMs: lifetimeMs,
      moveMs: moveMs,
      waitMs: waitMs,
      rotateZ: (_number(at(5)) ?? 0).remainder(360),
      rotateY: (_number(at(6)) ?? 0).remainder(360),
      stroke: ![false, 0, '0', 'false'].contains(at(11)),
    );
  }

  static double? _number(Object? value) {
    final parsed = switch (value) {
      num n => n.toDouble(),
      String s => double.tryParse(s),
      _ => null,
    };
    return parsed != null && parsed.isFinite ? parsed : null;
  }

  static DanmakuPoint? _point(Object? rawX, Object? rawY) {
    final x = _number(rawX);
    final y = _number(rawY);
    if (x == null || y == null) return null;

    // Legacy coordinates are pixels on the original 672×438 stage.
    double normalize(Object? raw, double position, double extent) =>
        (position.abs() > 1 || raw is String && !raw.contains('.')
                ? position / extent
                : position)
            .clamp(-2.0, 3.0);
    return (x: normalize(rawX, x, 672), y: normalize(rawY, y, 438));
  }

  static final _pathCommand = RegExp(
    r'([ML])(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)',
  );

  static List<DanmakuPoint>? _route(Object? source) {
    if (source is! String || source.length > 1024) return null;
    final path = source.replaceAll(RegExp(r'\s+'), '');
    var cursor = 0;
    final points = <DanmakuPoint>[];
    for (final command in _pathCommand.allMatches(path)) {
      if (command.start != cursor ||
          points.length >= 48 ||
          command[1] != (points.isEmpty ? 'M' : 'L')) {
        return null;
      }
      final point = _point(command[2], command[3]);
      if (point == null) return null;
      points.add(point);
      cursor = command.end;
    }
    return cursor == path.length && points.length >= 2
        ? List.unmodifiable(points)
        : null;
  }
}
