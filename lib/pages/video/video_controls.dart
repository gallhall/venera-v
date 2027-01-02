import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/pages/settings/settings_page.dart'
    show UpdateReadyAction, updateTask;
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/platform/platform_capabilities.dart';
import 'package:venera/foundation/video/player_service.dart';
import 'package:venera/pages/video/danmaku_icon.dart';
import 'package:venera/pages/video/playback_levels.dart';
import 'package:venera/utils/translations.dart';
import 'package:volume_controller/volume_controller.dart';

/// Controls for the video player, laid out like the players of video
/// apps such as Kazumi and PiliPlus. All gestures go through a single
/// detector, so none of them waits on another. On phones:
///
/// - tap: show or hide the controls, at once
/// - double tap: play or pause in the middle, seek back or forward on the
///   left or right third; further taps on that side keep seeking
/// - long press: play faster until released
/// - horizontal swipe: seek, applied on release
/// - vertical swipe: brightness on the left half, system volume on the right
///   half. The brightness only applies to the app and is reset when the
///   playback page is disposed.
///
/// On desktop: a click plays or pauses, a double click toggles fullscreen,
/// the wheel sets the player volume, the controls show while the mouse
/// moves, and the keyboard shortcuts of media_kit's desktop controls work.
class VideoControls extends StatefulWidget {
  const VideoControls({
    super.key,
    required this.player,
    required this.levels,
    required this.controls,
    required this.child,
    this.loadingOverlay,
    this.danmakuTapAt,
  });

  /// Playback state and controls from media_kit.
  final VideoPlayback player;
  final PlaybackLevels levels;

  final ValueListenable<PlayerControls> controls;

  /// The video view, drawn under the controls.
  final Widget child;

  /// Drawn below the navigation bars so loading never blocks their actions.
  final Widget? loadingOverlay;

  /// Captures a moving danmaku at tap-down. The action runs only if the
  /// surface's tap recognizer wins against a swipe or long press.
  final bool Function()? Function(Offset)? danmakuTapAt;
  @override
  State<VideoControls> createState() => _VideoControlsState();
}

enum _Level { brightness, volume }

class _VideoControlsState extends State<VideoControls> {
  Duration get _hideDelay => Duration(seconds: PlaybackPreferences.hideSeconds);

  static const _doubleTapTimeout = Duration(milliseconds: 300);

  Duration get _seekStep => Duration(seconds: PlaybackPreferences.seekSeconds);

  /// Swiping over the whole width seeks this far, at most the duration.
  static const _swipeSeekSpan = Duration(seconds: 90);

  double get _speedUpFactor => PlaybackPreferences.holdSpeed;

  VideoPlayback get player => widget.player;

  /// The player volume, only set on desktop where media_kit always plays.
  PlayerService? get mediaKit {
    var p = player;
    return p is PlayerService ? p : null;
  }

  /// Mouse and keyboard rather than touch.
  final desktop = App.isDesktop;

  /// Whether the volume keys show the controls' own indicator. Not on iOS:
  /// the plugin sets the app's audio session to mix with others while it
  /// listens and deactivates it when it stops, which interrupts playback.
  /// The volume is read when a swipe starts instead.
  final listensVolumeKeys =
      PlatformCapabilities.instance.volumeKeys.isSupported;

  final focusNode = FocusNode();

  final subscriptions = <StreamSubscription>[];

  late bool playing = player.isPlaying;

  late bool buffering = player.isBuffering;

  late Duration duration = player.currentDuration;

  bool visible = true;

  Timer? hideTimer;

  /// Whether the mouse is over a bar, which keeps the controls shown.
  bool hoveringBar = false;

  // Taps

  DateTime? lastTapTime;

  Offset lastTapPosition = Offset.zero;
  bool Function()? pendingDanmakuTap;

  /// Visibility before the last tap, restored if it becomes a double tap.
  bool visibleBeforeTap = true;

  /// -1 or 1 while taps on the left or right third keep seeking, else 0.
  int seekSide = 0;

  Duration seekAmount = Duration.zero;

  Duration seekBase = Duration.zero;

  Timer? seekSideTimer;

  // Long press

  bool speedingUp = false;

  double rateBeforeSpeedUp = 1.0;

  // Seeking with a swipe or the seek bar

  Duration swipeSeekFrom = Duration.zero;

  double swipeDx = 0;

  /// Where a horizontal swipe would seek to.
  Duration? swipeSeekTarget;

  /// Seek bar value while it is dragged.
  Duration? sliderPosition;

  /// Shown as the position until the player reports it, so the seek bar
  /// does not jump back after a seek.
  Duration? seekingTo;

  Timer? seekingToTimer;

  int _seekGeneration = 0;

  bool _seekInFlight = false;

  // Brightness and volume

  _Level? swipeLevel;

  _Level shownLevel = _Level.volume;

  /// The system volume on phones, the player volume on desktop.
  double volume = 0.5;

  /// Whether [volume] was read, so the first reading shows nothing.
  bool volumeKnown = false;

  /// Restored when unmuting.
  double volumeBeforeMute = 1.0;

  bool showLevel = false;

  Timer? levelTimer;

  @override
  void initState() {
    super.initState();
    subscriptions.addAll([
      player.playing.listen((v) {
        setState(() => playing = v);
        if (v && visible) scheduleHide();
      }),
      player.buffering.listen((v) => setState(() => buffering = v)),
      player.duration.listen((v) => setState(() => duration = v)),
      player.position.listen((p) {
        var target = seekingTo;
        if (target != null &&
            !_seekInFlight &&
            (p - target).abs() < const Duration(seconds: 1)) {
          seekingToTimer?.cancel();
          seekingToTimer = null;
          seekingTo = null;
        }
      }),
    ]);
    scheduleHide();
    if (desktop) {
      volume = ((mediaKit?.currentVolume ?? 100) / 100).clamp(0.0, 1.0);
      return;
    }
    if (listensVolumeKeys) {
      startVolumeListener();
    }
    unawaited(widget.levels.refreshBrightness());
  }

  @override
  void dispose() {
    for (var s in subscriptions) {
      s.cancel();
    }
    hideTimer?.cancel();
    seekSideTimer?.cancel();
    seekingToTimer?.cancel();
    levelTimer?.cancel();
    focusNode.dispose();
    if (listensVolumeKeys) stopVolumeListener();
    super.dispose();
  }

  /// The controls show their own indicator, also for the volume keys.
  void startVolumeListener() {
    // The first reading is the current volume, not a change to show.
    volumeKnown = false;
    VolumeController.instance.showSystemUI = false;
    VolumeController.instance.addListener((v) {
      if (!mounted) return;
      var changed = volumeKnown && (v - volume).abs() > 0.001;
      volumeKnown = true;
      volume = v;
      if (changed && swipeLevel == null) flashLevel(_Level.volume);
    }, fetchInitialVolume: true);
  }

  void stopVolumeListener() {
    VolumeController.instance.removeListener();
    VolumeController.instance.showSystemUI = true;
  }

  void setVisible(bool value) {
    if (value) {
      scheduleHide();
    } else {
      hideTimer?.cancel();
    }
    if (value != visible) setState(() => visible = value);
  }

  /// Hides the controls after a while, unless the seek bar is dragged.
  void scheduleHide() {
    hideTimer?.cancel();
    hideTimer = Timer(_hideDelay, () {
      if (!mounted || sliderPosition != null || !playing || hoveringBar) {
        return;
      }
      setState(() => visible = false);
    });
  }

  void setVolume(double value) {
    value = value.clamp(0.0, 1.0);
    setState(() => volume = value);
    if (desktop) {
      mediaKit?.setVolume(value * 100);
    } else {
      widget.levels.setVolume(value);
    }
  }

  void toggleMute() {
    if (volume > 0) {
      volumeBeforeMute = volume;
      setVolume(0);
    } else {
      setVolume(volumeBeforeMute > 0 ? volumeBeforeMute : 1);
    }
  }

  // Mouse and keyboard

  void onClick() {
    focusNode.requestFocus();
    var now = DateTime.now();
    var last = lastTapTime;
    // Played or paused at once; a double click plays or pauses again, so it
    // only toggles fullscreen.
    player.playOrPause();
    if (last != null && now.difference(last) < _doubleTapTimeout) {
      lastTapTime = null;
      widget.controls.value.onToggleFullscreen?.call();
      return;
    }
    lastTapTime = now;
  }

  void onHover() {
    if (visible) {
      scheduleHide();
    } else {
      setVisible(true);
    }
  }

  void onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (e) {
      var dy = (e as PointerScrollEvent).scrollDelta.dy;
      if (dy == 0) return;
      setVolume(volume + (dy < 0 ? 0.05 : -0.05));
      flashLevel(_Level.volume);
    });
  }

  Map<ShortcutActivator, VoidCallback> get shortcuts {
    PlayerControls c() => widget.controls.value;
    void seekBy(Duration d) {
      seekTo((seekingTo ?? player.currentPosition) + d);
      setVisible(true);
    }

    void volumeBy(double d) {
      setVolume(volume + d);
      flashLevel(_Level.volume);
    }

    return {
      const SingleActivator(LogicalKeyboardKey.mediaPlay): player.play,
      const SingleActivator(LogicalKeyboardKey.mediaPause): player.pause,
      const SingleActivator(LogicalKeyboardKey.mediaPlayPause):
          player.playOrPause,
      const SingleActivator(LogicalKeyboardKey.mediaTrackNext): () =>
          c().onNext?.call(),
      const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious): () =>
          c().onPrevious?.call(),
      const SingleActivator(LogicalKeyboardKey.space): player.playOrPause,
      const SingleActivator(LogicalKeyboardKey.keyJ): () => seekBy(-_seekStep),
      const SingleActivator(LogicalKeyboardKey.keyL): () => seekBy(_seekStep),
      const SingleActivator(LogicalKeyboardKey.keyK): player.playOrPause,
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
          seekBy(const Duration(seconds: -5)),
      const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
          seekBy(const Duration(seconds: 5)),
      const SingleActivator(LogicalKeyboardKey.arrowUp): () => volumeBy(0.05),
      const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
          volumeBy(-0.05),
      const SingleActivator(LogicalKeyboardKey.keyM): toggleMute,
      const SingleActivator(LogicalKeyboardKey.keyF): () =>
          c().onToggleFullscreen?.call(),
      const SingleActivator(LogicalKeyboardKey.escape): () {
        if (c().isFullscreen) c().onToggleFullscreen?.call();
      },
    };
  }

  void seekTo(Duration target) {
    if (target < Duration.zero) target = Duration.zero;
    if (duration > Duration.zero && target > duration) target = duration;
    final generation = ++_seekGeneration;
    _seekInFlight = true;
    seekingTo = target;
    seekingToTimer?.cancel();
    seekingToTimer = null;
    widget.controls.value.onSeek?.call(target);
    unawaited(_performSeek(generation, target));
  }

  Future<void> _performSeek(int generation, Duration target) async {
    try {
      await player.seek(target);
      if (!mounted || generation != _seekGeneration) return;
      _seekInFlight = false;
      if ((player.currentPosition - target).abs() <
          const Duration(seconds: 1)) {
        seekingToTimer?.cancel();
        seekingToTimer = null;
        setState(() => seekingTo = null);
        return;
      }
      // The engine accepted the seek; wait briefly for its position stream
      // to catch up (e.g. keyframe snapping or paused streams).
      seekingToTimer?.cancel();
      seekingToTimer = Timer(const Duration(seconds: 2), () {
        if (!mounted || generation != _seekGeneration || _seekInFlight) return;
        setState(() => seekingTo = null);
      });
    } catch (_) {
      if (!mounted || generation != _seekGeneration) return;
      _seekInFlight = false;
      seekingToTimer?.cancel();
      seekingToTimer = null;
      widget.controls.value.onSeekFailed?.call(target);
      setState(() => seekingTo = null);
    }
  }

  // Taps

  void onTapUp(TapUpDetails details, double width) {
    var now = DateTime.now();
    var x = details.localPosition.dx;
    var side = x < width / 3 ? -1 : (x > width * 2 / 3 ? 1 : 0);
    if (seekSide != 0 && side == seekSide) {
      seekBySide(side);
      return;
    }
    var last = lastTapTime;
    if (last != null &&
        now.difference(last) < _doubleTapTimeout &&
        (details.localPosition - lastTapPosition).distance < kDoubleTapSlop) {
      lastTapTime = null;
      setVisible(visibleBeforeTap);
      if (side == 0) {
        player.playOrPause();
      } else {
        seekBySide(side);
      }
      return;
    }
    lastTapTime = now;
    lastTapPosition = details.localPosition;
    visibleBeforeTap = visible;
    setVisible(!visible);
  }

  void seekBySide(int side) {
    if (seekSide != side) {
      seekAmount = Duration.zero;
      seekBase = seekingTo ?? player.currentPosition;
    }
    seekSide = side;
    seekAmount += _seekStep;
    seekTo(seekBase + seekAmount * side);
    seekSideTimer?.cancel();
    seekSideTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => seekSide = 0);
    });
    setState(() {});
  }

  // Long press

  void onLongPressStart() {
    rateBeforeSpeedUp = player.currentRate;
    if (rateBeforeSpeedUp >= _speedUpFactor) return;
    player.setRate(_speedUpFactor);
    AppHaptics.drop();
    setVisible(false);
    setState(() => speedingUp = true);
  }

  void onLongPressEnd() {
    if (!speedingUp) return;
    player.setRate(rateBeforeSpeedUp);
    setState(() => speedingUp = false);
  }

  // Horizontal swipes

  void onHorizontalStart() {
    if (duration <= Duration.zero) return;
    swipeSeekFrom = seekingTo ?? player.currentPosition;
    swipeDx = 0;
    setState(() => swipeSeekTarget = swipeSeekFrom);
  }

  void onHorizontalUpdate(DragUpdateDetails details, double width) {
    if (swipeSeekTarget == null) return;
    swipeDx += details.primaryDelta ?? 0;
    var span = duration < _swipeSeekSpan ? duration : _swipeSeekSpan;
    var target = swipeSeekFrom + span * (swipeDx / width);
    if (target < Duration.zero) target = Duration.zero;
    if (target > duration) target = duration;
    setState(() => swipeSeekTarget = target);
  }

  void onHorizontalEnd({bool apply = true}) {
    var target = swipeSeekTarget;
    if (target == null) return;
    if (apply) seekTo(target);
    setState(() => swipeSeekTarget = null);
  }

  // Vertical swipes

  void onVerticalStart(DragStartDetails details, double width) {
    var level = details.localPosition.dx < width / 2
        ? _Level.brightness
        : _Level.volume;
    levelTimer?.cancel();
    swipeMoved = false;
    setState(() {
      swipeLevel = shownLevel = level;
      showLevel = true;
    });
    if (level == _Level.brightness) {
      widget.levels.refreshBrightness().then((_) {
        if (mounted && shownLevel == _Level.brightness) setState(() {});
      });
    } else if (!listensVolumeKeys) {
      widget.levels.prepareVolume();
      // The volume keys may have changed it since.
      VolumeController.instance
          .getVolume()
          .then((v) {
            if (mounted && !swipeMoved) setState(() => volume = v);
          })
          .catchError((Object e) {});
    }
  }

  /// Whether the current vertical swipe changed a value yet.
  bool swipeMoved = false;

  void onVerticalUpdate(DragUpdateDetails details, double height) {
    var level = swipeLevel;
    if (level == null) return;
    swipeMoved = true;
    // Swiping over the whole height changes the value by 1.
    var delta = -(details.primaryDelta ?? 0) / height;
    if (level == _Level.volume) {
      setVolume(volume + delta);
      return;
    }
    setState(() => widget.levels.adjustBrightness(delta));
  }

  void onVerticalEnd() {
    if (swipeLevel == null) return;
    swipeLevel = null;
    flashLevel(shownLevel);
  }

  /// Shows the [level] indicator for a moment.
  void flashLevel(_Level level) {
    levelTimer?.cancel();
    setState(() {
      shownLevel = level;
      showLevel = true;
    });
    levelTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted && swipeLevel == null) setState(() => showLevel = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        var size = constraints.biggest;
        var gestures = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) =>
              pendingDanmakuTap = widget.danmakuTapAt?.call(d.localPosition),
          onTapCancel: () => pendingDanmakuTap = null,
          onTapUp: (d) {
            final jump = pendingDanmakuTap;
            pendingDanmakuTap = null;
            if (jump?.call() == true) {
              lastTapTime = null;
              seekSideTimer?.cancel();
              if (seekSide != 0) setState(() => seekSide = 0);
            } else if (desktop) {
              onClick();
            } else {
              onTapUp(d, size.width);
            }
          },
          onLongPressStart: (_) => onLongPressStart(),
          onLongPressEnd: (_) => onLongPressEnd(),
          onLongPressCancel: onLongPressEnd,
          onHorizontalDragStart: desktop ? null : (_) => onHorizontalStart(),
          onHorizontalDragUpdate: desktop
              ? null
              : (d) => onHorizontalUpdate(d, size.width),
          onHorizontalDragEnd: desktop ? null : (_) => onHorizontalEnd(),
          onHorizontalDragCancel: desktop
              ? null
              : () => onHorizontalEnd(apply: false),
          onVerticalDragStart: desktop
              ? null
              : (d) => onVerticalStart(d, size.width),
          onVerticalDragUpdate: desktop
              ? null
              : (d) => onVerticalUpdate(d, size.height),
          onVerticalDragEnd: desktop ? null : (_) => onVerticalEnd(),
          onVerticalDragCancel: desktop ? null : onVerticalEnd,
        );
        Widget view = Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            gestures,
            MediaLoadingTransition(
              child:
                  widget.loadingOverlay ??
                  (buffering && swipeSeekTarget == null
                      ? const MediaLoadingView()
                      : null),
            ),
            AppAnimatedVisibility(
              visible: visible,
              duration: AppDuration.fast,
              child: Listener(
                // Any touch on the controls keeps them shown.
                onPointerDown: (_) => scheduleHide(),
                behavior: HitTestBehavior.translucent,
                child: ValueListenableBuilder(
                  valueListenable: widget.controls,
                  builder: (context, c, _) => buildControls(context, c),
                ),
              ),
            ),
            IgnorePointer(child: buildFeedback()),
          ],
        );
        if (!desktop) {
          return view;
        }
        return CallbackShortcuts(
          bindings: shortcuts,
          child: Focus(
            focusNode: focusNode,
            autofocus: true,
            child: MouseRegion(
              cursor: visible || !playing
                  ? MouseCursor.defer
                  : SystemMouseCursors.none,
              onHover: (_) => onHover(),
              onExit: (_) {
                if (playing) setVisible(false);
              },
              child: Listener(onPointerSignal: onPointerSignal, child: view),
            ),
          ),
        );
      },
    );
  }

  Widget buildControls(BuildContext context, PlayerControls c) {
    if (desktop) {
      return Stack(
        fit: StackFit.expand,
        children: [
          // The page has an app bar outside fullscreen.
          if (c.isFullscreen)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: hoverBar(buildTopBar(context, c, actions: const [])),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: hoverBar(buildDesktopBottomBar(context, c)),
          ),
        ],
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: buildTopBar(context, c, actions: c.actions),
        ),
        if (widget.loadingOverlay == null) Center(child: buildCenter(c)),
        Positioned(left: 0, right: 0, bottom: 0, child: buildBottomBar(c)),
      ],
    );
  }

  Widget hoverBar(Widget child) {
    return MouseRegion(
      onEnter: (_) => hoveringBar = true,
      onExit: (_) {
        hoveringBar = false;
        scheduleHide();
      },
      child: child,
    );
  }

  /// [actions] as buttons, with those that do not fit in [room] in a menu.
  List<Widget> buildActions(
    BuildContext context,
    List<PlayerControlAction> actions,
    double room, {
    double iconSize = 22,
  }) {
    const buttonWidth = 40.0;
    var fit = math.max(0, (room / buttonWidth).floor());
    var shown = actions.length <= fit
        ? actions
        : actions.take(math.max(0, fit - 1)).toList();
    var more = actions.skip(shown.length).toList();
    return [
      for (var a in shown)
        Builder(
          builder: (context) => widgetButton(
            a.buildIcon(iconSize),
            () => a.onPressed(context),
            tooltip: a.label,
          ),
        ),
      if (more.isNotEmpty)
        widgetButton(
          Icon(PhosphorIconsBold.dotsThree, size: iconSize),
          () async {
            final choice = await showSidePicker<int>(
              context,
              title: "More".tl,
              options: {for (int i = 0; i < more.length; i++) i: more[i].label},
              icons: {
                for (int i = 0; i < more.length; i++) i: more[i].buildIcon(20),
              },
            );
            if (choice != null && context.mounted) {
              more[choice].onPressed(context);
            }
          },
          tooltip: "More".tl,
        ),
    ];
  }

  Widget button(
    IconData icon,
    VoidCallback onPressed, {
    String? tooltip,
    double size = 24,
  }) {
    return widgetButton(Icon(icon, size: size), onPressed, tooltip: tooltip);
  }

  Widget widgetButton(Widget icon, VoidCallback onPressed, {String? tooltip}) {
    return IconButton(
      icon: icon,
      color: MediaOverlayColors.content,
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
    );
  }

  Widget buildTopBar(
    BuildContext context,
    PlayerControls c, {
    required List<PlayerControlAction> actions,
  }) {
    return _Shade(
      fromTop: true,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 16),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Room next to the back button and the title.
              var room =
                  constraints.maxWidth - 96 - (c.onBack != null ? 40 : 0);
              return Row(
                children: [
                  if (c.onBack != null)
                    button(PhosphorIconsBold.arrowLeft, c.onBack!, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: IgnorePointer(
                      child: Text(
                        c.title ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ts.s16.copyWith(
                          color: MediaOverlayColors.content,
                        ),
                      ),
                    ),
                  ),
                  const UpdateReadyAction(color: MediaOverlayColors.content),
                  ListenableBuilder(
                    listenable: updateTask,
                    builder: (_, _) => Row(
                      mainAxisSize: MainAxisSize.min,
                      children: buildActions(
                        context,
                        actions,
                        room - (updateTask.ready ? 48 : 0),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget buildCenter(PlayerControls c) {
    return PlaybackButtons(
      playing: playing,
      onToggle: player.playOrPause,
      onPrevious: c.onPrevious,
      onNext: c.onNext,
    );
  }

  TextStyle get _timeStyle => ts.s12.copyWith(
    color: MediaOverlayColors.content,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  Widget buildBottomBar(PlayerControls c) {
    return _Shade(
      fromTop: false,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 16, 4, 0),
          child: StreamBuilder(
            stream: player.position,
            builder: (context, _) {
              var position = shownPosition;
              return Row(
                children: [
                  Text(
                    History.formatSeconds(position.inSeconds),
                    style: _timeStyle,
                  ),
                  Expanded(child: buildSeekBar(position)),
                  Text(
                    History.formatSeconds(duration.inSeconds),
                    style: _timeStyle,
                  ),
                  if (c.onToggleDanmaku != null)
                    widgetButton(
                      DanmakuIcon(enabled: c.danmakuEnabled),
                      () => c.onToggleDanmaku!(context),
                      tooltip: 'Danmaku'.tl,
                    ),
                  if (c.onToggleFullscreen != null)
                    button(
                      c.isFullscreen
                          ? PhosphorIconsBold.cornersIn
                          : PhosphorIconsBold.cornersOut,
                      c.onToggleFullscreen!,
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// Seek bar on its own row, then playback, volume, time and the actions.
  Widget buildDesktopBottomBar(BuildContext context, PlayerControls c) {
    return _Shade(
      fromTop: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 24, 8, 4),
        child: StreamBuilder(
          stream: player.position,
          builder: (context, _) {
            final position = shownPosition;
            final time = IgnorePointer(
              child: Text(
                '${History.formatSeconds(position.inSeconds)} / '
                '${History.formatSeconds(duration.inSeconds)}',
                style: _timeStyle,
              ),
            );
            final sound = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                button(volumeIcon, toggleMute),
                SizedBox(width: 88, child: buildVolumeSlider()),
              ],
            );
            return LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                // Put time and volume above transport in narrow desktop windows.
                final compact =
                    width <
                    440 + MediaQuery.textScalerOf(context).scale(12) * 10;
                final transport = [
                  if (c.onPrevious != null)
                    button(
                      PhosphorIconsFill.skipBack,
                      c.onPrevious!,
                      tooltip: 'Previous chapter'.tl,
                    ),
                  button(
                    playing ? PhosphorIconsFill.pause : PhosphorIconsFill.play,
                    player.playOrPause,
                    tooltip: playing ? 'Pause'.tl : 'Play'.tl,
                    size: 28,
                  ),
                  if (c.onNext != null)
                    button(
                      PhosphorIconsFill.skipForward,
                      c.onNext!,
                      tooltip: 'Next chapter'.tl,
                    ),
                ];
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(height: 28, child: buildSeekBar(position)),
                    if (compact)
                      Row(
                        children: [
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: FittedBox(
                              alignment: AlignmentDirectional.centerStart,
                              fit: BoxFit.scaleDown,
                              child: time,
                            ),
                          ),
                          sound,
                        ],
                      ),
                    Row(
                      children: [
                        ...transport,
                        if (!compact) ...[
                          sound,
                          const SizedBox(width: AppSpacing.md),
                          time,
                        ],
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, available) {
                              final danmaku = c.onToggleDanmaku;
                              return Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  if (danmaku != null)
                                    widgetButton(
                                      DanmakuIcon(enabled: c.danmakuEnabled),
                                      () => danmaku(context),
                                      tooltip: 'Danmaku'.tl,
                                    ),
                                  ...buildActions(
                                    context,
                                    c.actions,
                                    available.maxWidth -
                                        (danmaku == null ? 0 : 40),
                                    iconSize: 24,
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                        if (c.onToggleFullscreen != null)
                          button(
                            c.isFullscreen
                                ? PhosphorIconsBold.cornersIn
                                : PhosphorIconsBold.cornersOut,
                            c.onToggleFullscreen!,
                            tooltip: c.isFullscreen
                                ? 'Exit full screen'.tl
                                : 'Fullscreen'.tl,
                          ),
                      ],
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  Duration get shownPosition =>
      sliderPosition ?? swipeSeekTarget ?? seekingTo ?? player.currentPosition;

  IconData get volumeIcon {
    if (volume == 0) {
      return PhosphorIconsBold.speakerSlash;
    }
    return volume < 0.5
        ? PhosphorIconsBold.speakerLow
        : PhosphorIconsBold.speakerHigh;
  }

  Widget buildVolumeSlider() {
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 2,
        activeTrackColor: MediaOverlayColors.content,
        inactiveTrackColor: MediaOverlayColors.content.withValues(alpha: 0.3),
        thumbColor: MediaOverlayColors.content,
        overlayColor: MediaOverlayColors.track,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
      ),
      child: Slider(value: volume, onChanged: setVolume),
    );
  }

  Widget buildSeekBar(Duration position) {
    var max = math.max(duration.inMilliseconds, 1).toDouble();
    double clamp(Duration d) => d.inMilliseconds.toDouble().clamp(0.0, max);
    var color = Theme.of(context).colorScheme.primary;
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 4,
        trackShape: const _PlayerSeekTrackShape(),
        activeTrackColor: color,
        inactiveTrackColor: MediaOverlayColors.content.withValues(alpha: 0.3),
        secondaryActiveTrackColor: MediaOverlayColors.content.withValues(
          alpha: 0.5,
        ),
        thumbColor: color,
        overlayColor: color.withAlpha(60),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
      ),
      child: Slider(
        max: max,
        value: clamp(position),
        secondaryTrackValue: clamp(player.currentBuffer),
        onChangeStart: duration <= Duration.zero
            ? null
            : (v) {
                hideTimer?.cancel();
                setState(() => sliderPosition = _ms(v));
              },
        onChanged: duration <= Duration.zero
            ? null
            : (v) => setState(() => sliderPosition = _ms(v)),
        onChangeEnd: duration <= Duration.zero
            ? null
            : (v) {
                seekTo(_ms(v));
                setState(() => sliderPosition = null);
                scheduleHide();
              },
      ),
    );
  }

  static Duration _ms(double v) => Duration(milliseconds: v.round());

  Widget buildFeedback() {
    Widget? top;
    if (speedingUp) {
      top = MediaPill(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${_speedUpFactor.toStringAsFixed(1)}x', style: _bubbleText),
            const SizedBox(width: 4),
            const Icon(
              PhosphorIconsFill.fastForward,
              color: MediaOverlayColors.content,
              size: 20,
            ),
          ],
        ),
      );
    } else if (showLevel) {
      top = buildLevel();
    }
    Widget? center;
    var target = swipeSeekTarget;
    if (target != null) {
      var diff = (target - swipeSeekFrom).inSeconds;
      center = MediaPill(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${History.formatSeconds(target.inSeconds)} / '
              '${History.formatSeconds(duration.inSeconds)}',
              style: _bubbleText,
            ),
            Text('${diff >= 0 ? '+' : '-'}${diff.abs()}s', style: _bubbleText),
          ],
        ),
      );
    }
    Widget? side;
    if (seekSide != 0) {
      side = Align(
        alignment: Alignment(seekSide * 0.7, 0),
        child: MediaPill(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                seekSide < 0
                    ? PhosphorIconsFill.rewind
                    : PhosphorIconsFill.fastForward,
                color: MediaOverlayColors.content,
                size: 20,
              ),
              const SizedBox(width: 4),
              Text(
                '${seekSide < 0 ? '-' : '+'}${seekAmount.inSeconds}s',
                style: _bubbleText,
              ),
            ],
          ),
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        if (top != null)
          Align(
            alignment: Alignment.topCenter,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(top: 24),
                child: top,
              ),
            ),
          ),
        if (center != null) Center(child: center),
        ?side,
      ],
    );
  }

  Widget buildLevel() {
    var isBrightness = shownLevel == _Level.brightness;
    var value = isBrightness ? widget.levels.brightness : volume;
    IconData icon;
    if (isBrightness) {
      icon = PhosphorIconsBold.sunDim;
    } else if (value == 0) {
      icon = PhosphorIconsBold.speakerSlash;
    } else {
      icon = value < 0.5
          ? PhosphorIconsBold.speakerLow
          : PhosphorIconsBold.speakerHigh;
    }
    return MediaPill(
      child: SizedBox(
        width: 156,
        child: Row(
          children: [
            Icon(icon, color: MediaOverlayColors.content, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: LinearProgressIndicator(
                value: value,
                color: MediaOverlayColors.content,
                backgroundColor: MediaOverlayColors.track,
              ),
            ),
          ],
        ),
      ),
    );
  }

  TextStyle get _bubbleText =>
      ts.s14.copyWith(color: MediaOverlayColors.content);
}

/// Equal side slots keep play centred even on the first or last episode.
class PlaybackButtons extends StatelessWidget {
  const PlaybackButtons({
    super.key,
    required this.playing,
    required this.onToggle,
    this.onPrevious,
    this.onNext,
  });

  final bool playing;
  final VoidCallback onToggle;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    Widget skip(IconData icon, String tooltip, VoidCallback? action) {
      if (action == null) return const SizedBox.square(dimension: 48);
      return MediaRoundButton(
        size: 48,
        iconSize: 28,
        light: true,
        icon: icon,
        tooltip: tooltip,
        onPressed: action,
      );
    }

    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          skip(PhosphorIconsFill.skipBack, 'Previous chapter'.tl, onPrevious),
          const SizedBox(width: AppSpacing.xl),
          MediaRoundButton(
            tooltip: playing ? 'Pause'.tl : 'Play'.tl,
            size: 64,
            iconSize: 40,
            icon: playing ? PhosphorIconsFill.pause : PhosphorIconsFill.play,
            onPressed: onToggle,
          ),
          const SizedBox(width: AppSpacing.xl),
          skip(PhosphorIconsFill.skipForward, 'Next chapter'.tl, onNext),
        ],
      ),
    );
  }
}

/// The gradient behind a bar of the controls. Only the buttons take
/// touches, the rest of the bar goes to the gestures on the video.
class _Shade extends StatelessWidget {
  const _Shade({required this.fromTop, required this.child});

  final bool fromTop;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: fromTop ? Alignment.topCenter : Alignment.bottomCenter,
                  end: fromTop ? Alignment.bottomCenter : Alignment.topCenter,
                  colors: MediaQuery.highContrastOf(context)
                      ? const [Colors.black, MediaOverlayColors.scrim]
                      : const [MediaOverlayColors.shade, Colors.transparent],
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// Keep both the active and buffered tracks at the same four-pixel height.
class _PlayerSeekTrackShape extends RoundedRectSliderTrackShape {
  const _PlayerSeekTrackShape();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 0,
  }) {
    super.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      isDiscrete: isDiscrete,
      isEnabled: isEnabled,
      additionalActiveTrackHeight: 0,
    );
  }
}

abstract final class PlaybackPreferences {
  static const seekOptions = [5, 10, 15, 30];
  static const hideOptions = [2, 3, 5, 8];
  static const speedOptions = [1.5, 2.0, 2.5, 3.0];

  static T _read<T extends num>(String key, List<T> choices, T fallback) =>
      choices.where((v) => v == appdata.settings[key]).firstOrNull ?? fallback;

  static int get seekSeconds => _read('videoSeekSeconds', seekOptions, 10);
  static int get hideSeconds => _read('videoHideSeconds', hideOptions, 3);
  static double get holdSpeed => _read('videoHoldSpeed', speedOptions, 2.0);
}
