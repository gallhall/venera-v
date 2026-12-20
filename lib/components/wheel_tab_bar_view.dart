part of 'components.dart';

/// A tab body with single-step horizontal wheel navigation on desktop.
class WheelTabBarView extends StatefulWidget {
  const WheelTabBarView({
    super.key,
    required this.controller,
    required this.children,
  });

  final TabController controller;
  final List<Widget> children;

  @override
  State<WheelTabBarView> createState() => _WheelTabBarViewState();
}

class _WheelTabBarViewState extends State<WheelTabBarView> {
  TabController get controller => widget.controller;
  final _horizontalSwitcher = HorizontalWheelTabSwitcher();

  @override
  void didUpdateWidget(WheelTabBarView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (controller != oldWidget.controller) {
      _horizontalSwitcher.reset();
    }
  }

  void _handleBodyPointerSignal(
    PointerSignalEvent event,
    TextDirection textDirection,
  ) {
    if (event is PointerScrollInertiaCancelEvent) {
      _horizontalSwitcher.reset();
      return;
    }
    if (event is! PointerScrollEvent || controller.length <= 1) {
      return;
    }
    if (!HorizontalWheelTabSwitcher.isHorizontalScroll(event.scrollDelta)) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (!mounted || controller.length <= 1) {
        return;
      }
      final step = _horizontalSwitcher.handleScroll(
        dx: event.scrollDelta.dx,
        textDirection: textDirection,
        timestamp: event.timeStamp,
      );
      if (step == 0) {
        return;
      }
      final target = (controller.index + step).clamp(0, controller.length - 1);
      if (target != controller.index) {
        controller.animateTo(target);
      }
    });
  }

  // Let vertical lists handle the event first. At a list boundary, consume
  // any residual horizontal delta before it can nudge the PageView.
  void _guardVerticalScroll(PointerSignalEvent event) {
    if (event is PointerScrollEvent &&
        event.scrollDelta.dx != 0 &&
        !HorizontalWheelTabSwitcher.isHorizontalScroll(event.scrollDelta)) {
      GestureBinding.instance.pointerSignalResolver.register(event, (_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!App.isDesktop || controller.length < 2) {
      return TabBarView(controller: controller, children: widget.children);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        TabBarView(
          controller: controller,
          children: [
            for (final child in widget.children)
              Listener(
                key: child.key == null ? null : ValueKey(child.key),
                behavior: HitTestBehavior.opaque,
                onPointerSignal: _guardVerticalScroll,
                child: child,
              ),
          ],
        ),
        // Register horizontal signals before nested vertical scrollables,
        // including during tab animations. Other input passes through.
        Listener(
          behavior: HitTestBehavior.translucent,
          onPointerSignal: (event) =>
              _handleBodyPointerSignal(event, Directionality.of(context)),
        ),
      ],
    );
  }
}

/// Converts horizontal wheel / trackpad scroll deltas into single-step tab
/// switches while suppressing inertia tails and accidental double-switches.
@visibleForTesting
class HorizontalWheelTabSwitcher {
  HorizontalWheelTabSwitcher({Duration Function()? clock})
    : _clock = clock ?? _monotonicNow;

  static const double triggerThreshold = 28.0;
  static const double _discreteImpulseThreshold = 80.0;
  static const Duration gestureGap = Duration(milliseconds: 180);
  static const Duration cooldown = Duration(milliseconds: 350);

  static Duration _monotonicNow() =>
      Duration(microseconds: DateTime.now().microsecondsSinceEpoch);

  final Duration Function() _clock;
  double _accumulatedDx = 0;
  int _lockedDirection = 0;
  double _lastAbsDx = 0;
  Duration? _lastEventAt;
  Duration? _lastSwitchAt;

  static bool isHorizontalScroll(Offset scrollDelta) {
    return scrollDelta.dx != 0 &&
        scrollDelta.dx.abs() > scrollDelta.dy.abs() * 1.2;
  }

  void reset() {
    _accumulatedDx = 0;
    _lockedDirection = 0;
    _lastAbsDx = 0;
    _lastEventAt = null;
  }

  int handleScroll({
    required double dx,
    TextDirection textDirection = TextDirection.ltr,
    Duration? timestamp,
  }) {
    if (dx == 0) {
      return 0;
    }
    final now = timestamp ?? _clock();
    final gap = _lastEventAt == null ? null : now - _lastEventAt!;
    _lastEventAt = now;
    final absDx = dx.abs();
    final direction = dx > 0 ? 1 : -1;

    if (gap == null || gap >= gestureGap) {
      _accumulatedDx = 0;
      _lockedDirection = 0;
      _lastAbsDx = 0;
    }

    if (_lockedDirection == direction) {
      // A reversal must reach the normal trigger threshold to take the lock.
      // Discard partial reversals when the original inertia resumes.
      _accumulatedDx = 0;
      final elapsedSinceSwitch = _lastSwitchAt == null
          ? null
          : now - _lastSwitchAt!;
      final isFreshImpulse =
          elapsedSinceSwitch != null &&
          elapsedSinceSwitch >= cooldown &&
          absDx >= _discreteImpulseThreshold &&
          absDx > _lastAbsDx * 1.5;
      _lastAbsDx = absDx;
      if (!isFreshImpulse) {
        return 0;
      }
    }

    if (_accumulatedDx != 0 && _accumulatedDx.sign != dx.sign) {
      _accumulatedDx = 0;
    }
    _accumulatedDx += dx;
    if (_accumulatedDx.abs() < triggerThreshold) {
      return 0;
    }
    if (_lastSwitchAt != null && now - _lastSwitchAt! < cooldown) {
      return 0;
    }

    _lockedDirection = direction;
    _lastAbsDx = absDx;
    _accumulatedDx = 0;
    _lastSwitchAt = now;
    return textDirection == TextDirection.rtl ? -direction : direction;
  }
}
