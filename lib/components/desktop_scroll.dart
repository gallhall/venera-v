part of 'components.dart';

class DesktopScrollBehavior extends MaterialScrollBehavior {
  const DesktopScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    ...super.dragDevices,
    PointerDeviceKind.mouse,
  };

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    final content = super.buildOverscrollIndicator(context, child, details);
    if (axisDirectionToAxis(details.direction) != Axis.vertical ||
        details.controller is PageController) {
      return content;
    }
    return Listener(
      onPointerDown: (event) {
        if (event.kind != PointerDeviceKind.mouse ||
            event.buttons != kMiddleMouseButton) {
          return;
        }
        if (context is! StatefulElement) return;
        final state = context.state;
        if (state is! ScrollableState) return;
        final position = state.position;
        if (!position.hasContentDimensions ||
            !position.physics.shouldAcceptUserOffset(position) ||
            position.maxScrollExtent <= position.minScrollExtent) {
          return;
        }
        context.findAncestorStateOfType<_DesktopAutoScrollState>()?.start(
          event,
          state,
        );
      },
      child: content,
    );
  }
}

/// The first scrollable on the hit path owns the middle-button gesture.
class DesktopAutoScroll extends StatefulWidget {
  const DesktopAutoScroll({super.key, required this.child});
  final Widget child;

  @override
  State<DesktopAutoScroll> createState() => _DesktopAutoScrollState();
}

class _DesktopAutoScrollState extends State<DesktopAutoScroll>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  late final AppLifecycleListener _lifecycle;
  ScrollableState? _target;
  ModalRoute<dynamic>? _route;
  late Offset _origin;
  double _distance = 0;
  bool _moved = false;
  Duration _last = Duration.zero;
  int? _pointer;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    _lifecycle = AppLifecycleListener(onInactive: _stop, onHide: _stop);
  }

  void start(PointerDownEvent event, ScrollableState target) {
    if (_target != null) return;
    _origin = event.position;
    _distance = 0;
    _moved = false;
    _pointer = event.pointer;
    _attachRoute(target);
    setState(() => _target = target);
  }

  void _attachRoute(ScrollableState target) {
    _detachRoute();
    final route = ModalRoute.of(target.context);
    if (route == null) return;
    _route = route;
    route.animation?.addStatusListener(_checkRoute);
    route.secondaryAnimation?.addStatusListener(_checkRoute);
  }

  void _detachRoute() {
    final route = _route;
    if (route == null) return;
    route.animation?.removeStatusListener(_checkRoute);
    route.secondaryAnimation?.removeStatusListener(_checkRoute);
    _route = null;
  }

  void _checkRoute(AnimationStatus _) {
    final target = _target;
    if (target == null) return;
    if (target.mounted && _route?.isCurrent != false) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) _stop();
      });
    } else {
      _stop();
    }
  }

  void _move(PointerEvent event) {
    if (_target == null || event.kind != PointerDeviceKind.mouse) return;
    _distance = event.position.dy - _origin.dy;
    if (_distance.abs() <= 8) {
      _ticker.stop();
      return;
    }
    _moved = true;
    _resume();
  }

  void _resume() {
    final target = _target;
    if (target == null) return;
    if (!target.mounted || _route?.isCurrent == false) {
      _stop();
      return;
    }
    if (_ticker.isActive || _distance.abs() <= 8) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    final target = _target;
    if (target == null ||
        !target.mounted ||
        ModalRoute.of(target.context)?.isCurrent == false) {
      _stop();
      return;
    }
    final seconds = (elapsed - _last).inMicroseconds.clamp(0, 50000) / 1e6;
    _last = elapsed;
    final position = target.position;
    if (!position.hasContentDimensions) return;
    final speed = ((_distance.abs() - 8) * 6).clamp(0, 2400);
    final sign = axisDirectionIsReversed(position.axisDirection) ? -1 : 1;
    final velocity = sign * _distance.sign * speed;
    final next = (position.pixels + velocity * seconds)
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    if (next != position.pixels) position.jumpTo(next);
    if ((velocity > 0 && next >= position.maxScrollExtent) ||
        (velocity < 0 && next <= position.minScrollExtent)) {
      _ticker.stop();
    }
  }

  void _stop() {
    if (_target == null) return;
    _detachRoute();
    _ticker.stop();
    setState(() => _target = null);
  }

  @override
  void dispose() {
    _detachRoute();
    _lifecycle.dispose();
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerMove: _move,
      onPointerHover: _move,
      onPointerCancel: (_) => _stop(),
      onPointerSignal: (_) => _stop(),
      onPointerUp: (event) {
        if (event.pointer != _pointer) return;
        _pointer = null;
        if (_moved) _stop();
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          NotificationListener<ScrollMetricsNotification>(
            onNotification: (notification) {
              final target = _target;
              if (target != null &&
                  identical(notification.context, target.notificationContext)) {
                _resume();
              }
              return false;
            },
            child: widget.child,
          ),
          if (_target != null) ...[
            Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (_) => _stop(),
            ),
            Positioned(
              left: _origin.dx - 17,
              top: _origin.dy - 17,
              child: const IgnorePointer(
                child: CircleAvatar(
                  radius: 17,
                  child: Icon(PhosphorIconsRegular.caretUpDown, size: 24),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Register before Scrollable can also apply the same wheel delta. A
/// translucent sibling leaves drag, tap, zoom and trackpad gestures intact.
class DesktopWheelListener extends StatelessWidget {
  const DesktopWheelListener({
    super.key,
    required this.child,
    required this.onSignal,
    this.onDown,
  });
  final Widget child;
  final PointerSignalEventListener onSignal;
  final PointerDownEventListener? onDown;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      child,
      Positioned.fill(
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerSignal: onSignal,
          onPointerDown: onDown,
        ),
      ),
    ],
  );
}

/// Keep the native PageView from partially scrolling underneath a page turn.
class DesktopGalleryInput extends StatefulWidget {
  const DesktopGalleryInput({
    super.key,
    required this.reverse,
    required this.controller,
    required this.canDrag,
    required this.onTurn,
    required this.allowVerticalScroll,
    required this.child,
  });

  final bool reverse;
  final PageController controller;
  final bool Function() canDrag;
  final ValueChanged<bool> onTurn;
  final bool Function() allowVerticalScroll;
  final Widget child;

  @override
  State<DesktopGalleryInput> createState() => _DesktopGalleryInputState();
}

class _DesktopGalleryInputState extends State<DesktopGalleryInput> {
  final _switcher = HorizontalWheelTabSwitcher();

  Drag? _drag;
  DragGestureRecognizer? _recognizer;

  // PhotoView's scale recognizer can win on the very first mouse move.
  // Enter the arena first only for unzoomed image pages.
  void _down(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.mouse ||
        event.buttons != kPrimaryMouseButton ||
        !widget.controller.hasClients ||
        !widget.canDrag()) {
      return;
    }
    final position = widget.controller.position;
    _recognizer?.dispose();
    final DragGestureRecognizer recognizer = position.axis == Axis.vertical
        ? VerticalDragGestureRecognizer()
        : HorizontalDragGestureRecognizer();
    _recognizer = recognizer
      ..dragStartBehavior = DragStartBehavior.down
      ..onStart = (details) {
        if (widget.canDrag() && widget.controller.hasClients) {
          _drag = widget.controller.position.drag(details, () => _drag = null);
        }
      }
      ..onUpdate = (details) {
        _drag?.update(details);
      }
      ..onCancel = () {
        _drag?.cancel();
      }
      ..onEnd = (details) {
        _drag?.end(details);
      }
      ..addPointer(event);
  }

  @override
  void dispose() {
    _recognizer?.dispose();
    super.dispose();
  }

  void _signal(PointerSignalEvent event) {
    if (event is PointerScrollInertiaCancelEvent) _switcher.reset();
    if (event is! PointerScrollEvent) return;
    final delta = event.scrollDelta;
    final keyboard = HardwareKeyboard.instance;
    final useX = HorizontalWheelTabSwitcher.isHorizontalScroll(delta);
    final horizontal = useX || keyboard.isShiftPressed;
    if (!horizontal && widget.allowVerticalScroll()) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (!mounted || keyboard.isControlPressed) return;
      if (!horizontal) {
        if (delta.dy != 0) widget.onTurn(delta.dy > 0);
        return;
      }
      final step = _switcher.handleScroll(
        dx: useX ? delta.dx : delta.dy,
        textDirection: widget.reverse ? TextDirection.rtl : TextDirection.ltr,
        timestamp: event.timeStamp,
      );
      if (step != 0) widget.onTurn(step > 0);
    });
  }

  @override
  Widget build(BuildContext context) => DesktopWheelListener(
    onSignal: _signal,
    onDown: _down,
    child: widget.child,
  );
}
