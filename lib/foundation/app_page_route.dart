import 'dart:math';
import 'dart:ui';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/motion.dart';

const double _kBackGestureWidth = 20.0;
const int _kMaxDroppedSwipePageForwardAnimationTime = 800;
const int _kMaxPageBackAnimationTime = 300;
const double _kMinFlingVelocity = 1.0;

class AppPageRoute<T> extends PageRoute<T> with _AppRouteTransitionMixin{
  /// Construct a MaterialPageRoute whose contents are defined by [builder].
  AppPageRoute({
    required this.builder,
    super.settings,
    this.maintainState = true,
    super.fullscreenDialog,
    super.allowSnapshotting = true,
    super.barrierDismissible = false,
    this.enableIOSGesture = true,
    this.preventRebuild = true,
  }) {
    assert(opaque);
  }

  /// Builds the primary contents of the route.
  final WidgetBuilder builder;

  String? label;

  @override
  toString() => "/$label";

  @override
  Widget buildContent(BuildContext context) {
    var widget = builder(context);
    label = widget.runtimeType.toString();
    return widget;
  }

  @override
  final bool maintainState;

  @override
  String get debugLabel => '${super.debugLabel}(${settings.name})';

  @override
  final bool enableIOSGesture;

  @override
  final bool preventRebuild;
}

mixin _AppRouteTransitionMixin<T> on PageRoute<T> {
  /// Builds the primary contents of the route.
  @protected
  Widget buildContent(BuildContext context);

  @override
  Duration get transitionDuration => AppDuration.scaled(AppDuration.page);

  @protected
  bool get usesPredictiveBack => App.isAndroid;

  @override
  bool get popGestureEnabled {
    if (!super.popGestureEnabled) return false;
    if (!usesPredictiveBack) return true;
    // Flutter asks every predictive-back observer. A route can still be
    // current inside a nested Navigator while a root dialog covers it.
    var owner = navigator;
    while (owner != null) {
      final parent = ModalRoute.of(owner.context);
      if (parent == null) break;
      if (!parent.isCurrent) return false;
      owner = parent.navigator;
    }
    return true;
  }

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) {
    // Don't perform outgoing animation if the next route is a fullscreen dialog.
    return nextRoute is PageRoute && !nextRoute.fullscreenDialog;
  }

  bool get enableIOSGesture;

  bool get preventRebuild;

  Widget? _child;

  @override
  Widget buildPage(
      BuildContext context,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
      ) {
    Widget result;

    if(preventRebuild){
      result = _child ?? (_child = buildContent(context));
    } else {
      result = buildContent(context);
    }

    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: HeroMode(
        enabled: !MediaQuery.disableAnimationsOf(context),
        child: result,
      ),
    );
  }

  static bool _isPopGestureEnabled<T>(PageRoute<T> route) {
    if (route.isFirst ||
        route.willHandlePopInternally ||
        route.popDisposition == RoutePopDisposition.doNotPop ||
        route.fullscreenDialog ||
        route.animation!.status != AnimationStatus.completed ||
        route.secondaryAnimation!.status != AnimationStatus.dismissed ||
        !route.popGestureEnabled ||
        route.navigator!.userGestureInProgress) {
      return false;
    }

    return true;
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final page = enableIOSGesture && App.isIOS
        ? IOSBackGestureDetector(
            gestureWidth: _kBackGestureWidth,
            enabledCallback: () => _isPopGestureEnabled<T>(this),
            onStartPopGesture: () => _startPopGesture(this),
            child: child,
          )
        : child;
    final slide = SlidePageTransitionBuilder();
    if (!usesPredictiveBack) {
      return slide.buildTransitions(
        this, context, animation, secondaryAnimation, page,
      );
    }

    // Keep Flutter's predictive-back observer mounted between gestures.
    // Only one transition owns the animation at a time.
    return ValueListenableBuilder<bool>(
      valueListenable: navigator!.userGestureInProgressNotifier,
      child: page,
      builder: (context, dragging, child) {
        final surface = slide.buildTransitions(
          this, context,
          dragging ? kAlwaysCompleteAnimation : animation,
          dragging ? kAlwaysDismissedAnimation : secondaryAnimation,
          child!,
        );
        return const PredictiveBackPageTransitionsBuilder().buildTransitions(
          this, context,
          dragging ? animation : kAlwaysCompleteAnimation,
          dragging ? secondaryAnimation : kAlwaysDismissedAnimation,
          surface,
        );
      },
    );
  }

  IOSBackGestureController _startPopGesture(PageRoute<T> route) {
    return IOSBackGestureController(route.controller!, route.navigator!);
  }
}

class IOSBackGestureController {
  final AnimationController controller;

  final NavigatorState navigator;

  IOSBackGestureController(this.controller, this.navigator) {
    navigator.didStartUserGesture();
  }

  void dragEnd(double velocity) {
    const Curve animationCurve = Curves.fastLinearToSlowEaseIn;
    final bool animateForward;

    if (velocity.abs() >= _kMinFlingVelocity) {
      animateForward = velocity <= 0;
    } else {
      animateForward = controller.value > 0.5;
    }

    if (animateForward) {
      final droppedPageForwardAnimationTime = min(
        lerpDouble(
                _kMaxDroppedSwipePageForwardAnimationTime, 0, controller.value)!
            .floor(),
        _kMaxPageBackAnimationTime,
      );
      controller.animateTo(1.0,
          duration: Duration(milliseconds: droppedPageForwardAnimationTime),
          curve: animationCurve);
    } else {
      navigator.pop();
      if (controller.isAnimating) {
        final droppedPageBackAnimationTime = lerpDouble(
                0, _kMaxDroppedSwipePageForwardAnimationTime, controller.value)!
            .floor();
        controller.animateBack(0.0,
            duration: Duration(milliseconds: droppedPageBackAnimationTime),
            curve: animationCurve);
      } else if (controller.value < 1.0) {
        // The page refused to pop (e.g. a PopScope): bring it back instead
        // of leaving it half swiped away over a dimmed page below.
        controller.animateTo(1.0,
            duration: const Duration(milliseconds: _kMaxPageBackAnimationTime),
            curve: animationCurve);
      }
    }

    if (controller.isAnimating) {
      late AnimationStatusListener animationStatusCallback;
      animationStatusCallback = (status) {
        navigator.didStopUserGesture();
        controller.removeStatusListener(animationStatusCallback);
      };
      controller.addStatusListener(animationStatusCallback);
    } else {
      navigator.didStopUserGesture();
    }
  }

  void dragUpdate(double delta) {
    controller.value -= delta;
  }
}

class IOSBackGestureDetector extends StatefulWidget {
  const IOSBackGestureDetector({
    required this.enabledCallback,
    required this.child,
    required this.gestureWidth,
    required this.onStartPopGesture,
    super.key,
  });

  final double gestureWidth;
  final bool Function() enabledCallback;
  final IOSBackGestureController Function() onStartPopGesture;
  final Widget child;

  @override
  State<IOSBackGestureDetector> createState() => _IOSBackGestureDetectorState();
}

class _IOSBackGestureDetectorState extends State<IOSBackGestureDetector> {
  IOSBackGestureController? _backGestureController;
  late _BackSwipeRecognizer _recognizer;


  @override
  void initState() {
    super.initState();
    _recognizer = _BackSwipeRecognizer(
      debugOwner: this,
      gestureWidth: widget.gestureWidth,
      enabledCallback: widget.enabledCallback,
      isPointerInHorizontal: _isPointerInHorizontalScrollable,
      onStart: _handleDragStart,
      onUpdate: _handleDragUpdate,
      onEnd: _handleDragEnd,
      onCancel: _handleDragCancel,
    );
  }

  @override
  void dispose() {
    _recognizer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        _BackSwipeRecognizer: GestureRecognizerFactoryWithHandlers<_BackSwipeRecognizer>(
          () => _recognizer,
          (instance) {
            instance
              ..gestureWidth = widget.gestureWidth
              ..enabledCallback = widget.enabledCallback;
          },
        ),
      },
      child: widget.child,
    );
  }

  bool _isPointerInHorizontalScrollable(Offset globalPosition) {
    final HitTestResult result = HitTestResult();
    final binding = WidgetsBinding.instance;
    binding.hitTestInView(result, globalPosition, binding.platformDispatcher.implicitView!.viewId);

    for (final entry in result.path) {
      final target = entry.target;
      if (target is RenderMetaData && target.metaData == NoBackSwipe.marker) {
        return true;
      }
      if (target is RenderViewport) {
        if (target.axisDirection == AxisDirection.left || 
            target.axisDirection == AxisDirection.right) {
          return true;
        }
      } 
      else if (target is RenderSliver) {
         if (target.constraints.axisDirection == AxisDirection.left || 
             target.constraints.axisDirection == AxisDirection.right) {
          return true;
        }
      }
      else if (target.runtimeType.toString() == '_RenderSingleChildViewport') {
        try {
          final dynamic renderObject = target;
          if (renderObject.axis == Axis.horizontal) {
            return true;
          }
        } catch (e) {
          // protected
        }
      }
      else if (target is RenderEditable) {
         return true;
      }
    }
    return false;
  }

  void _handleDragStart(DragStartDetails details) {
    if (!widget.enabledCallback()) return;
    if (mounted && _backGestureController == null) {
      _backGestureController = widget.onStartPopGesture();
    }
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (mounted && _backGestureController != null) {
      _backGestureController!.dragUpdate(
          _convertToLogical(details.primaryDelta! / context.size!.width));
    }
  }

  void _handleDragEnd(DragEndDetails details) {
    if (mounted && _backGestureController != null) {
      _backGestureController!.dragEnd(_convertToLogical(
          details.velocity.pixelsPerSecond.dx / context.size!.width));
      _backGestureController = null;
    }
  }

  void _handleDragCancel() {
    if (mounted && _backGestureController != null) {
      _backGestureController?.dragEnd(0.0);
      _backGestureController = null;
    }
  }

  double _convertToLogical(double value) {
    switch (Directionality.of(context)) {
      case TextDirection.rtl: return -value;
      case TextDirection.ltr: return value;
    }
  }
}

class _BackSwipeRecognizer extends OneSequenceGestureRecognizer {
  _BackSwipeRecognizer({
    required this.isPointerInHorizontal,
    required this.gestureWidth,
    required this.enabledCallback,
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
    required this.onCancel,
    super.debugOwner,
  });

  final bool Function(Offset globalPosition) isPointerInHorizontal;
  double gestureWidth;
  bool Function() enabledCallback;
  final ValueSetter<DragStartDetails> onStart;
  final ValueSetter<DragUpdateDetails> onUpdate;
  final ValueSetter<DragEndDetails> onEnd;
  final VoidCallback onCancel;

  int? _activePointer;
  Offset? _startGlobal;
  bool _accepted = false;
  bool _startedInHorizontal = false;
  bool _startedNearLeftEdge = false; 

  VelocityTracker? _velocityTracker;

  static const double _minDistance = 5.0; 

  @override
  void addPointer(PointerDownEvent event) {
    if (!enabledCallback() || _activePointer != null) {
      return;
    }
    _activePointer = event.pointer;
    startTrackingPointer(event.pointer);
    _startGlobal = event.position;
    _accepted = false;
    
    _startedInHorizontal = isPointerInHorizontal(event.position);
    _startedNearLeftEdge = event.position.dx <= gestureWidth;

    _velocityTracker = VelocityTracker.withKind(event.kind);
    _velocityTracker?.addPosition(event.timeStamp, event.position);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _activePointer) return;
    if (event is PointerMoveEvent || event is PointerUpEvent) {
      _velocityTracker?.addPosition(event.timeStamp, event.position);
    }

    if (event is PointerMoveEvent) {
      if (_startGlobal == null) return;
      final delta = event.position - _startGlobal!;
      final dx = delta.dx;
      final dy = delta.dy.abs();

      if (!_accepted) {
        if (!enabledCallback()) {
          resolve(GestureDisposition.rejected);
          _reset();
          return;
        }
        if (delta.distance < _minDistance) return;

        final isRight = dx > 0;
        final isHorizontal = dx.abs() > dy * 1.5;
        final bool eligible = _startedNearLeftEdge || (!_startedInHorizontal);

        if (isRight && isHorizontal && eligible) {
          _accepted = true;
          resolve(GestureDisposition.accepted);
          onStart(DragStartDetails(
            globalPosition: _startGlobal!, 
            localPosition: event.localPosition
          ));
        } else {
          resolve(GestureDisposition.rejected);
          _reset();
        }
      }

      if (_accepted) {
        onUpdate(DragUpdateDetails(
          globalPosition: event.position,
          localPosition: event.localPosition,
          primaryDelta: event.delta.dx,
          delta: Offset(event.delta.dx, 0),
        ));
      }
    } else if (event is PointerUpEvent) {
      if (_accepted) {
        final Velocity velocity = _velocityTracker?.getVelocity() ?? Velocity.zero;
        
        onEnd(DragEndDetails(
          velocity: velocity,
          primaryVelocity: velocity.pixelsPerSecond.dx
        ));
      }
      _reset();
    } else if (event is PointerCancelEvent) {
      if (_accepted) {
        onCancel();
      }
      _reset();
    }
  }

  @override
  void rejectGesture(int pointer) {
    if (pointer == _activePointer) {
      if (_accepted) {
        onCancel();
      }
      _reset();
    }
    super.rejectGesture(pointer);
  }

  void _reset() {
    final pointer = _activePointer;
    _activePointer = null;
    if (pointer != null) {
      stopTrackingPointer(pointer);
    }
    _accepted = false;
    _startGlobal = null;
    _startedInHorizontal = false;
    _startedNearLeftEdge = false;
    _velocityTracker = null;
  }

  @override
  String get debugDescription => 'IOSBackSwipe';

  @override
  void didStopTrackingLastPointer(int pointer) {
    _activePointer = null;
    _accepted = false;
    _startGlobal = null;
    _startedInHorizontal = false;
    _startedNearLeftEdge = false;
    _velocityTracker = null;
  }
}

class SlidePageTransitionBuilder extends PageTransitionsBuilder {
  @override
  Widget buildTransitions<T>(
      PageRoute<T> route,
      BuildContext context,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
      Widget child) {
    if (MediaQuery.disableAnimationsOf(context) && !route.popGestureInProgress) {
      // Keep the wrappers stable so an interactive back swipe retains the page.
      animation = kAlwaysCompleteAnimation;
      secondaryAnimation = kAlwaysDismissedAnimation;
    }
    // Keep both pages locked to the finger until the back gesture settles.
    final dragging = route.popGestureInProgress;
    final timing = CurveTween(curve: AppCurves.page);
    final primaryAnimation = dragging ? animation : animation.drive(timing);
    final secondaryCurve =
        dragging ? secondaryAnimation : secondaryAnimation.drive(timing);

    final background = Theme.of(context).scaffoldBackgroundColor.withAlpha(255);
    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(1, 0),
        end: Offset.zero,
      ).animate(primaryAnimation),
      child: SlideTransition(
        position: Tween<Offset>(
          begin: Offset.zero,
          end: const Offset(-0.18, 0),
        ).animate(secondaryCurve),
        child: PhysicalModel(
          color: background,
          borderRadius: BorderRadius.zero,
          clipBehavior: Clip.hardEdge,
          elevation: 3,
          child: Material(color: background, child: child),
        ),
      ),
    );
  }
}

/// Keeps the iOS full-screen back swipe off its child, like a horizontal
/// list: the swipe then only starts at the screen's left edge. For areas
/// with horizontal drags of their own, such as a video player's seek bar.
class NoBackSwipe extends StatelessWidget {
  const NoBackSwipe({super.key, required this.child});

  final Widget child;

  static const marker = #venera_no_back_swipe;

  @override
  Widget build(BuildContext context) {
    return MetaData(
      metaData: marker,
      behavior: HitTestBehavior.translucent,
      child: child,
    );
  }
}
