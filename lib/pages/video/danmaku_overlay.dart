import 'dart:async';
import 'dart:math' as math;

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/danmaku/danmaku_models.dart';
import 'package:venera/foundation/danmaku/danmaku_motion.dart';
import 'package:venera/foundation/danmaku/danmaku_session.dart';
import 'package:venera/foundation/video/player_service.dart';

class VideoDanmakuOverlay extends StatefulWidget {
  const VideoDanmakuOverlay({
    super.key,
    required this.session,
    required this.player,
    required this.onAirborne,
  });

  final DanmakuSession session;
  final VideoPlayback player;
  final bool Function(Duration) onAirborne;

  @override
  State<VideoDanmakuOverlay> createState() => VideoDanmakuOverlayState();
}

class VideoDanmakuOverlayState extends State<VideoDanmakuOverlay>
    with SingleTickerProviderStateMixin {
  var _layer = _DanmakuLayer();
  _DanmakuLayer? _retainedLayer;
  DanmakuController<Duration>? get controller => _layer.controller;
  late DanmakuWindow window;
  Timer? timer;
  final subscriptions = <StreamSubscription>[];
  int revision = -1;
  int seekRevision = -1;
  double rate = 1;
  bool playing = false;
  bool buffering = false;
  DateTime lastTick = DateTime.now();
  DateTime? seekingSince;
  Size viewport = Size.zero;
  List<double> get reverseLanes => _layer.reverseLanes;
  List<double> get motionEnds => _layer.motionEnds;
  List<DanmakuItem<Duration>> get _linkedItems => _layer.linkedItems;
  final _marksRepaint = ValueNotifier(0);
  late final Ticker _marksTicker = createTicker((_) {
    _linkedItems.removeWhere((item) => item.expired || item.image == null);
    _marksRepaint.value++;
    if (_linkedItems.isEmpty) _marksTicker.stop();
  });

  DanmakuSession get session => widget.session;
  double get position => widget.player.currentPosition.inMilliseconds / 1000;
  double get offset => session.number('danmakuOffset', 0, -120, 120);

  DanmakuWindow windowAtCurrentPosition() {
    final start = position - offset;
    // The window excludes its lower endpoint, so leave 00:00 pending on
    // initial playback. Explicit seeks keep their normal exclusive endpoint.
    return DanmakuWindow(
      session.comments,
      position: position == 0 && start == 0 ? -0.001 : start,
    );
  }

  @override
  void initState() {
    super.initState();
    window = windowAtCurrentPosition();
    seekRevision = session.seekRevision;
    rate = widget.player.currentRate;
    playing = widget.player.isPlaying;
    buffering = widget.player.isBuffering;
    subscriptions.addAll([
      widget.player.playing.listen((v) {
        playing = v;
        syncPlaying();
      }),
      widget.player.buffering.listen((v) {
        buffering = v;
        syncPlaying();
      }),
      widget.player.rate.listen((v) {
        rate = v;
        controller?.updateOption(option);
      }),
    ]);
    session.addListener(changed);
    timer = Timer.periodic(const Duration(milliseconds: 150), (_) => tick());
  }

  DanmakuOption get option {
    var speed = rate > 0 ? rate : 1.0;
    return DanmakuOption(
      opacity: session.number('danmakuOpacity', 0.8, 0.1, 1),
      fontSize: session.number('danmakuFontSize', 24, 12, 40),
      area: session.number('danmakuArea', 0.5, 0.25, 1),
      duration: session.number('danmakuDuration', 8, 3, 15) / speed,
      staticDuration: 4 / speed,
      hideScroll: sessionValue('danmakuHideScroll'),
      hideTop: sessionValue('danmakuHideTop'),
      hideBottom: sessionValue('danmakuHideBottom'),
    );
  }

  bool sessionValue(String key) => appdata.settings[key] == true;

  void changed() {
    if (session.loading || !session.enabled) discardAirborneFrame();
    if (revision != session.revision) {
      revision = session.revision;
      discardAirborneFrame();
      lastTick = DateTime.now();
      window = windowAtCurrentPosition();
      clear();
      controller?.updateOption(option);
    }
    if (seekRevision != session.seekRevision) {
      seekRevision = session.seekRevision;
      seekingSince = session.seekTarget == null ? null : DateTime.now();
      window.seek(
        (session.seekTarget?.inMilliseconds ??
                    widget.player.currentPosition.inMilliseconds) /
                1000 -
            offset,
      );
      switch (session.seekStyle) {
        case DanmakuSeekStyle.airborne:
          _retainAirborneFrame();
        case DanmakuSeekStyle.undoAirborne:
          // Keep the landing frame until the player reaches the original point.
          break;
        case DanmakuSeekStyle.normal:
          discardAirborneFrame();
          clear();
      }
    }
    syncPlaying();
  }

  void syncPlaying() {
    if (playing && !buffering && session.enabled) {
      controller?.resume();
    } else {
      controller?.pause();
    }
    _syncMarksTicker();
  }

  void _syncMarksTicker() {
    final moving =
        playing && !buffering && session.enabled && _linkedItems.isNotEmpty;
    if (moving && !_marksTicker.isActive) _marksTicker.start();
    if (!moving && _marksTicker.isActive) _marksTicker.stop();
  }

  void _retainAirborneFrame() {
    // Keep the renderer, with its original tracks and animation clock paused.
    // The other renderer can play comments at the destination independently.
    controller?.pause();
    setState(() {
      _retainedLayer = _layer;
      _layer = _DanmakuLayer();
    });
    _syncMarksTicker();
    _marksRepaint.value++;
  }

  void cancelAirborneSeek(Duration previous) {
    if (seekingSince == null) {
      discardAirborneFrame();
      return;
    }
    final stillNearPrevious =
        (widget.player.currentPosition - previous).abs() <
        const Duration(milliseconds: 500);
    if (session.seekStyle == DanmakuSeekStyle.airborne && stillNearPrevious) {
      _restoreAirborneFrame();
    } else {
      discardAirborneFrame();
      if (!stillNearPrevious) clear();
    }
    _finishSeek(DateTime.now(), position - offset);
  }

  void _finishSeek(DateTime now, double pos) {
    seekingSince = null;
    window.seek(pos);
    lastTick = now;
  }

  void discardAirborneFrame() {
    if (_retainedLayer == null || !mounted) return;
    setState(() => _retainedLayer = null);
  }

  void _restoreAirborneFrame() {
    final frame = _retainedLayer;
    if (frame == null) return;
    setState(() {
      _layer = frame;
      _retainedLayer = null;
    });
    syncPlaying();
    _marksRepaint.value++;
  }

  void clear() {
    controller?.clear();
    reverseLanes.clear();
    motionEnds.clear();
    _linkedItems.clear();
    _syncMarksTicker();
    _marksRepaint.value++;
  }

  bool Function()? airborneTapAt(Offset point) {
    if (!session.enabled ||
        !session.airborneTaps ||
        session.loading ||
        seekingSince != null ||
        buffering) {
      return null;
    }
    // The renderer paints special danmaku over fixed danmaku over scrolling.
    for (final layer in const [2, 1, 0]) {
      for (final item in _linkedItems.reversed) {
        if (_markLayer(item) != layer ||
            !(_markBounds(item)?.contains(point) ?? false)) {
          continue;
        }
        final target = item.content.extra!;
        final drawnAt = session.seekRevision;
        final loadedAt = session.revision;
        return () =>
            mounted &&
            !item.expired &&
            item.image != null &&
            session.enabled &&
            session.airborneTaps &&
            !session.loading &&
            session.revision == loadedAt &&
            session.seekRevision == drawnAt &&
            widget.onAirborne(target);
      }
    }
    return null;
  }

  int _markLayer(DanmakuItem<Duration> item) => switch (item.content.type) {
    DanmakuItemType.special => 2,
    DanmakuItemType.top || DanmakuItemType.bottom => 1,
    DanmakuItemType.scroll => 0,
  };

  Rect? _markBounds(DanmakuItem<Duration> item) {
    if (item.expired || item.image == null || item.drawTick == null) {
      return null;
    }
    final content = item.content;
    if (content is SpecialDanmakuContentItem<Duration>) {
      final x = content.translateXTween as _TrackedTween;
      final y = content.translateYTween as _TrackedTween;
      final alpha = content.alphaTween as _TrackedTween?;
      if ((alpha?.current ?? 1) <= 0.03) return null;
      return content.rect.shift(
        Offset(x.current * viewport.width, y.current * viewport.height),
      );
    }
    final top = content.type == DanmakuItemType.bottom
        ? viewport.height - item.yPosition - item.height
        : item.yPosition;
    return Rect.fromLTWH(item.xPosition, top, item.width, item.height);
  }

  DanmakuContentItem<Duration>? displayItem(
    DanmakuComment comment,
    double pos, {
    double age = 0,
  }) {
    final color = Color(0xff000000 | comment.color);
    final link = session.airborneTaps && !session.loading
        ? session.airborne.targetFor(
            comment,
            widget.player.currentDuration,
            session.airborneOffset,
          )
        : null;
    // Reserve room in the original track for the hit marker.
    String withMark(String text) => link == null ? text : '\u2003$text';
    if (comment.motion case final motion?) {
      motionEnds.removeWhere((end) => end <= pos);
      if (motionEnds.length >= 16) return null;
      motionEnds.add(pos + motion.lifetimeMs / 1000 - age);
      return _motionItem(
        motion,
        withMark(motion.text),
        color,
        comment.fontSize,
        link,
        elapsedMs: (age * 1000).round(),
      );
    }
    if (comment.mode == 6) {
      return _reverseItem(withMark(comment.text), color, pos, link, age: age);
    }
    return DanmakuContentItem<Duration>(
      withMark(comment.text),
      color: color,
      isColorful: comment.gradient,
      extra: link,
      type: switch (comment.mode) {
        4 => DanmakuItemType.bottom,
        5 => DanmakuItemType.top,
        _ => DanmakuItemType.scroll,
      },
    );
  }

  int wallTime(int videoMs) => (videoMs / (rate > 0 ? rate : 1)).round();

  SpecialDanmakuContentItem<Duration> _motionItem(
    DanmakuMotion motion,
    String text,
    Color color,
    int? originalSize,
    Duration? link, {
    required int elapsedMs,
  }) {
    final points = motion.points;
    final weights = [
      for (var i = 1; i < points.length; i++)
        (Offset(
          points[i].x - points[i - 1].x,
          points[i].y - points[i - 1].y,
        )).distance,
    ];
    final sizeScale = originalSize == null
        ? 1.0
        : originalSize.clamp(12, 64) / 25;
    final z = motion.rotateZ * math.pi / 180;
    final y = motion.rotateY * math.pi / 180;
    final motionElapsed = math.max(0, elapsedMs - motion.waitMs);
    final motionProgress = (motionElapsed / math.max(1, motion.moveMs)).clamp(
      0.0,
      1.0,
    );
    final opacityProgress = (elapsedMs / motion.lifetimeMs).clamp(0.0, 1.0);
    return SpecialDanmakuContentItem<Duration>(
      text,
      extra: link,
      color: color,
      fontSize: option.fontSize * sizeScale,
      hasStroke: motion.stroke,
      duration: math.max(1, wallTime(motion.lifetimeMs - elapsedMs)),
      translationDuration: math.max(1, wallTime(motion.moveMs - motionElapsed)),
      translationStartDelay: wallTime(math.max(0, motion.waitMs - elapsedMs)),
      alphaTween: _track(
        Tween(
          begin:
              motion.startOpacity +
              (motion.endOpacity - motion.startOpacity) * opacityProgress,
          end: motion.endOpacity,
        ),
        link,
      ),
      translateXTween: _track(
        _MotionAxis([for (final p in points) p.x], weights, motionProgress),
        link,
      ),
      translateYTween: _track(
        _MotionAxis([for (final p in points) p.y], weights, motionProgress),
        link,
      ),
      rotateZ: y == 0 ? z : 0,
      matrix: y == 0
          ? null
          : (Matrix4.identity()
              ..rotateZ(z)
              ..rotateY(y)),
    );
  }

  SpecialDanmakuContentItem<Duration>? _reverseItem(
    String text,
    Color color,
    double pos,
    Duration? link, {
    required double age,
  }) {
    if (viewport.isEmpty || text.length > 200) return null;
    final settings = option;
    final lineHeight = settings.fontSize * 1.3;
    final laneCount = (viewport.height * settings.area / lineHeight).floor();
    while (reverseLanes.length < laneCount) {
      reverseLanes.add(double.negativeInfinity);
    }
    final lane = reverseLanes.indexWhere((end) => end <= pos);
    if (lane < 0 || lane >= laneCount) return null;
    final videoSeconds = _scrollSeconds;
    reverseLanes[lane] = pos + videoSeconds - age;
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontSize: settings.fontSize),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = painter.width;
    painter.dispose();
    final start = -(width + 4) / viewport.width;
    return SpecialDanmakuContentItem<Duration>(
      text,
      extra: link,
      duration: math.max(1, wallTime(((videoSeconds - age) * 1000).round())),
      color: color,
      fontSize: settings.fontSize,
      hasStroke: true,
      translateXTween: _track(
        Tween(begin: start + (1 - start) * age / videoSeconds, end: 1),
        link,
      ),
      translateYTween: _track(
        ConstantTween((lane * lineHeight) / viewport.height),
        link,
      ),
    );
  }

  double get _scrollSeconds => session.number('danmakuDuration', 8, 3, 15);

  double _lifetime(DanmakuComment comment) => switch (comment.mode) {
    4 || 5 => 4,
    7 => (comment.motion?.lifetimeMs ?? 0) / 1000,
    _ => _scrollSeconds,
  };

  bool _hidden(DanmakuComment comment) => switch (comment.mode) {
    4 => sessionValue('danmakuHideBottom'),
    5 => sessionValue('danmakuHideTop'),
    7 => false,
    _ => sessionValue('danmakuHideScroll'),
  };

  void _draw(
    DanmakuController<Duration> render,
    DanmakuComment comment,
    double pos, {
    double age = 0,
  }) {
    if (_hidden(comment)) return;
    final item = displayItem(comment, pos, age: age);
    if (item == null) return;
    render.addDanmaku(item);
    final drawn = switch (item.type) {
      DanmakuItemType.scroll => render.scrollDanmaku.lastOrNull,
      DanmakuItemType.special => render.specialDanmaku.lastOrNull,
      _ => render.staticDanmaku.lastOrNull,
    };
    if (drawn == null || !identical(drawn.content, item)) return;
    if (age > 0) {
      switch (item.type) {
        case DanmakuItemType.scroll:
          drawn.xPosition =
              viewport.width -
              (viewport.width + drawn.width) * age / _scrollSeconds;
        case DanmakuItemType.top || DanmakuItemType.bottom:
          // The painter sets the start tick on its first frame. Backdate it
          // then so this comment keeps only its remaining time on screen.
          final elapsed = wallTime((age * 1000).round());
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final tick = drawn.drawTick;
            if (drawn.image != null && tick != null) {
              drawn.drawTick = tick - elapsed;
            }
          });
        case DanmakuItemType.special:
          break;
      }
    }
    if (item.extra != null) {
      _linkedItems.add(drawn);
      _syncMarksTicker();
    }
  }

  void _drawLanding(DanmakuController<Duration> render, double pos) {
    if (!session.enabled || session.loading) return;
    // Mode 7 has the longest supported lifetime, capped at 30 seconds.
    // Keep the newest live comments when the landing point contains a burst.
    final active = window
        .newestBetween(pos - 30, pos)
        .where(
          (comment) =>
              pos - comment.time < _lifetime(comment) && !_hidden(comment),
        )
        .take(120)
        .toList();
    if (active.isEmpty) return;
    if (!render.running) {
      render.resume();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(controller, render)) syncPlaying();
      });
    }
    for (final comment in active.reversed) {
      _draw(render, comment, pos, age: pos - comment.time);
    }
  }

  void tick() {
    var now = DateTime.now();
    var elapsed = now.difference(lastTick).inMilliseconds / 1000;
    var pos = position - offset;
    var since = seekingSince;
    if (since != null) {
      var target = session.seekTarget!.inMilliseconds / 1000 - offset;
      final returning =
          session.seekStyle == DanmakuSeekStyle.undoAirborne &&
          _retainedLayer != null;
      final landing = session.seekStyle == DanmakuSeekStyle.airborne;
      if (returning || landing) {
        final render = controller;
        // A BT seek can still be buffering after the seek command completes.
        if (render != null && !buffering && (pos - target).abs() <= 0.6) {
          if (returning) {
            _restoreAirborneFrame();
          } else {
            _drawLanding(render, pos);
          }
        } else if (now.difference(since) < const Duration(seconds: 10)) {
          return;
        } else {
          discardAirborneFrame();
        }
      } else if ((pos - target).abs() > 0.75 &&
          now.difference(since) < const Duration(seconds: 2)) {
        return;
      }
      _finishSeek(now, pos);
      return;
    }
    if (!session.enabled || !playing || buffering || controller == null) {
      if (position != 0 || pos != 0 || window.position >= 0) {
        window.seek(pos);
      }
      lastTick = now;
      return;
    }
    if (pos == window.position) {
      return;
    }
    // Also catch seeks performed by stream recovery.
    if (pos < window.position ||
        pos - window.position > elapsed.clamp(0.0, 1.0) * rate + 0.75) {
      clear();
      window.seek(pos);
      lastTick = now;
      return;
    }
    final render = controller!;
    for (var comment in window.advance(pos)) {
      _draw(render, comment, pos);
    }
    lastTick = now;
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ClipRect(
        child: LayoutBuilder(
          builder: (context, constraints) {
            viewport = constraints.biggest;
            return CustomPaint(
              foregroundPainter: _AirborneMarks(
                _linkedItems,
                _markBounds,
                option.opacity,
                _marksRepaint,
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_retainedLayer case final saved?) _buildLayer(saved),
                  _buildLayer(_layer),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildLayer(_DanmakuLayer layer) {
    return Offstage(
      key: ObjectKey(layer),
      offstage: !identical(layer, _layer),
      child: DanmakuScreen<Duration>(
        option: option,
        createdController: (value) {
          layer.controller = value;
          if (identical(layer, _layer)) changed();
        },
      ),
    );
  }

  @override
  void dispose() {
    timer?.cancel();
    _marksTicker.dispose();
    _marksRepaint.dispose();
    session.removeListener(changed);
    for (var subscription in subscriptions) {
      subscription.cancel();
    }
    super.dispose();
  }
}

class _DanmakuLayer {
  DanmakuController<Duration>? controller;
  final reverseLanes = <double>[];
  final motionEnds = <double>[];
  final linkedItems = <DanmakuItem<Duration>>[];
}

Tween<double> _track(Tween<double> tween, Duration? link) =>
    link == null ? tween : _TrackedTween(tween);

/// The special renderer evaluates these tweens when it draws the comment.
/// Keep its actual painted coordinates rather than advancing a second clock.
class _TrackedTween extends Tween<double> {
  _TrackedTween(this.tween)
    : current = tween.begin!,
      super(begin: tween.begin, end: tween.end);

  final Tween<double> tween;
  double current;

  @override
  double transform(double t) => current = tween.transform(t);
}

class _AirborneMarks extends CustomPainter {
  _AirborneMarks(this.items, this.bounds, this.opacity, Listenable repaint)
    : super(repaint: repaint);

  final List<DanmakuItem<Duration>> items;
  final Rect? Function(DanmakuItem<Duration>) bounds;
  final double opacity;
  static final _rocket = Path()
    ..moveTo(7, 16)
    ..cubicTo(7, 10, 13, 4, 21, 3)
    ..cubicTo(20, 11, 14, 17, 8, 17)
    ..close()
    ..moveTo(8, 10)
    ..lineTo(4, 11)
    ..lineTo(2, 15)
    ..lineTo(7, 15)
    ..moveTo(14, 16)
    ..lineTo(13, 20)
    ..lineTo(9, 22)
    ..lineTo(9, 17)
    ..moveTo(5, 18)
    ..lineTo(2, 22)
    ..addOval(const Rect.fromLTWH(13, 8, 4, 4));

  @override
  void paint(Canvas canvas, Size size) {
    final viewport = Offset.zero & size;
    for (final item in items) {
      final rect = bounds(item);
      if (rect == null || !rect.overlaps(viewport)) continue;
      final alpha = item.content is SpecialDanmakuContentItem<Duration>
          ? ((item.content as SpecialDanmakuContentItem<Duration>).alphaTween
                        as _TrackedTween?)
                    ?.current ??
                1.0
          : 1.0;
      final foreground = Paint()
        ..color = Colors.white.withValues(alpha: opacity * alpha)
        ..strokeWidth = 1.2;
      final shadow = Paint()
        ..color = Colors.black.withValues(alpha: opacity * alpha)
        ..strokeWidth = 2.5;
      final left = Offset(rect.left + 2, rect.bottom - 1.5);
      final right = Offset(rect.right - 2, left.dy);
      canvas.drawLine(left, right, shadow);
      canvas.drawLine(left, right, foreground);
      final iconSize = (rect.height * 0.68).clamp(10.0, 26.0).toDouble();
      canvas.save();
      canvas.translate(rect.left + 1, rect.center.dy - iconSize / 2);
      canvas.scale(iconSize / 24);
      canvas.drawPath(_rocket, shadow..style = PaintingStyle.stroke);
      canvas.drawPath(_rocket, foreground..style = PaintingStyle.stroke);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_AirborneMarks oldDelegate) =>
      opacity != oldDelegate.opacity;
}

class _MotionAxis extends Tween<double> {
  factory _MotionAxis(
    List<double> points,
    List<double> weights,
    double startProgress,
  ) {
    final length = weights.fold<double>(0, (sum, weight) => sum + weight);
    return _MotionAxis._(points, weights, startProgress, length);
  }

  _MotionAxis._(this.points, this.weights, this.startProgress, this.length)
    : super(
        begin: _positionAt(points, weights, length * startProgress),
        end: points.last,
      );

  final List<double> points;
  final List<double> weights;
  final double startProgress;
  final double length;

  @override
  double lerp(double t) => _positionAt(
    points,
    weights,
    (startProgress + (1 - startProgress) * t) * length,
  );

  static double _positionAt(
    List<double> points,
    List<double> weights,
    double remaining,
  ) {
    for (var i = 0; i < weights.length; i++) {
      final segment = weights[i];
      if (segment > 0 && remaining <= segment) {
        return points[i] + (points[i + 1] - points[i]) * remaining / segment;
      }
      remaining -= segment;
    }
    return points.last;
  }
}
