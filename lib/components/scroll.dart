part of 'components.dart';

class SmoothCustomScrollView extends StatelessWidget {
  const SmoothCustomScrollView({
    super.key,
    required this.slivers,
    this.controller,
  });

  final ScrollController? controller;

  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) {
    return SmoothScrollProvider(
      controller: controller,
      builder: (context, controller, physics) {
        return CustomScrollView(
          controller: controller,
          physics: physics,
          slivers: [
            ...slivers,
            SliverPadding(
              padding: EdgeInsets.only(bottom: context.padding.bottom),
            ),
          ],
        );
      },
    );
  }
}

class SmoothScrollProvider extends StatefulWidget {
  const SmoothScrollProvider({
    super.key,
    this.controller,
    required this.builder,
  });

  final ScrollController? controller;

  final Widget Function(BuildContext, ScrollController, ScrollPhysics) builder;

  static bool get isMouseScroll => _SmoothScrollProviderState._isMouseScroll;

  @override
  State<SmoothScrollProvider> createState() => _SmoothScrollProviderState();
}

class _SmoothScrollProviderState extends State<SmoothScrollProvider> {
  ScrollController? _internal;
  ScrollController get _controller =>
      widget.controller ?? (_internal ??= ScrollController());

  final _wheel = AppScrollMotion();

  static bool _isMouseScroll = App.isDesktop;

  late int id;

  static int _id = 0;

  var activeChildren = <int>{};

  ScrollState? parent;

  @override
  void initState() {
    super.initState();
    id = _id;
    _id++;
  }

  @override
  void didUpdateWidget(covariant SmoothScrollProvider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) _wheel.reset();
  }

  @override
  void didChangeDependencies() {
    parent = ScrollState.maybeOf(context);
    super.didChangeDependencies();
  }

  @override
  void dispose() {
    parent?.onChildInactive(id);
    _wheel.reset();
    _internal?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (App.isMacOS) {
      return widget.builder(
        context,
        _controller,
        const BouncingScrollPhysics(),
      );
    }
    Widget child = Listener(
      onPointerDown: (event) {
        _wheel.reset();
        if (!App.isDesktop && _isMouseScroll) {
          setState(() {
            _isMouseScroll = false;
          });
        }
      },
      onPointerSignal: App.isDesktop ? null : (pointerSignal) {
        if (activeChildren.isNotEmpty) {
          return;
        }
        if (pointerSignal is PointerScrollEvent) {
          // Smooth scrolling animates directly, outside the signal resolver.
          if (HorizontalWheelTabSwitcher.isHorizontalScroll(
            pointerSignal.scrollDelta,
          )) {
            final tabs = context
                .findAncestorWidgetOfExactType<WheelTabBarView>();
            if (tabs != null && tabs.controller.length > 1) return;
          }
          if (HardwareKeyboard.instance.isShiftPressed) {
            return;
          }
          if (pointerSignal.kind == PointerDeviceKind.mouse &&
              !_isMouseScroll) {
            setState(() {
              _isMouseScroll = true;
            });
          }
          if (!_isMouseScroll) return;
          _wheel.wheel(context, _controller, pointerSignal.scrollDelta.dy);
        }
      },
      child: ScrollState._(
        controller: _controller,
        onChildActive: (id) {
          activeChildren.add(id);
        },
        onChildInactive: (id) {
          activeChildren.remove(id);
        },
        child: widget.builder(
          context,
          _controller,
          !App.isDesktop && _isMouseScroll
              ? const NeverScrollableScrollPhysics()
              : const BouncingScrollPhysics(),
        ),
      ),
    );

    if (App.isDesktop) {
      child = DesktopWheelListener(
        onSignal: (event) {
          if (event is! PointerScrollEvent ||
              event.kind != PointerDeviceKind.mouse ||
              activeChildren.isNotEmpty ||
              HardwareKeyboard.instance.isShiftPressed ||
              HorizontalWheelTabSwitcher.isHorizontalScroll(event.scrollDelta)) {
            return;
          }
          GestureBinding.instance.pointerSignalResolver.register(event, (_) {
            if (mounted) _wheel.wheel(context, _controller, event.scrollDelta.dy);
          });
        },
        child: child,
      );
    }
    if (parent != null) {
      return MouseRegion(
        onEnter: (_) {
          parent!.onChildActive(id);
        },
        onExit: (_) {
          parent!.onChildInactive(id);
        },
        child: child,
      );
    }

    return child;
  }
}

class ScrollState extends InheritedWidget {
  const ScrollState._({
    required this.controller,
    required super.child,
    required this.onChildActive,
    required this.onChildInactive,
  });

  final ScrollController controller;

  final void Function(int id) onChildActive;

  final void Function(int id) onChildInactive;

  static ScrollState of(BuildContext context) {
    final ScrollState? provider = context
        .dependOnInheritedWidgetOfExactType<ScrollState>();
    return provider!;
  }

  static ScrollState? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ScrollState>();
  }

  @override
  bool updateShouldNotify(ScrollState oldWidget) {
    return oldWidget.controller != controller;
  }
}

class CommentScrollArea extends StatelessWidget {
  const CommentScrollArea({
    super.key,
    required this.controller,
    required this.child,
    this.reverse = false,
  });

  final ScrollController controller;
  final Widget child;
  final bool reverse;

  @override
  Widget build(BuildContext context) {
    if (!App.isDesktop) return child;
    return AppScrollBar(
      controller: controller,
      persistent: true,
      reverse: reverse,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: child,
      ),
    );
  }
}

class AppScrollBar extends StatefulWidget {
  const AppScrollBar({
    super.key,
    required this.controller,
    required this.child,
    this.topPadding = 0,
    this.persistent = false,
    this.reverse = false,
  });

  final ScrollController controller;

  final Widget child;

  final double topPadding;
  final bool persistent;
  final bool reverse;

  @override
  State<AppScrollBar> createState() => _AppScrollBarState();
}

class _AppScrollBarState extends State<AppScrollBar> {
  late final ScrollController _scrollController;

  double minExtent = 0;
  double maxExtent = 0;
  double position = 0;

  double viewHeight = 0;

  final _scrollIndicatorSize = App.isDesktop ? 36.0 : 54.0;
  final _trackKey = GlobalKey();

  late final VerticalDragGestureRecognizer _dragGestureRecognizer;
  double? _grabOffset;
  double? _draggedThumbTop;

  bool _isVisible = false;
  Timer? _hideTimer;
  static const _hideDuration = Duration(seconds: 2);

  @override
  void initState() {
    super.initState();
    _scrollController = widget.controller;
    _scrollController.addListener(onChanged);
    Future.microtask(onChanged);
    _dragGestureRecognizer = VerticalDragGestureRecognizer()
      ..onUpdate = onUpdate
      ..onStart = (_) {
        _showScrollbar();
      }
      ..onEnd = (_) {
        _finishDrag();
      }
      ..onCancel = _finishDrag;
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _scrollController.removeListener(onChanged);
    _dragGestureRecognizer
      ..onCancel = null
      ..dispose();
    super.dispose();
  }

  void _showScrollbar() {
    if (widget.persistent) return;
    if (!_isVisible && mounted) {
      setState(() {
        _isVisible = true;
      });
    }
    _hideTimer?.cancel();
  }

  void _scheduleHide() {
    if (widget.persistent) return;
    _hideTimer?.cancel();
    _hideTimer = Timer(_hideDuration, () {
      if (mounted && _isVisible) {
        setState(() {
          _isVisible = false;
        });
      }
    });
  }

  void onUpdate(DragUpdateDetails details) {
    if (maxExtent - minExtent <= 0 ||
        viewHeight <= _scrollIndicatorSize ||
        !_scrollController.hasClients ||
        details.primaryDelta == null) {
      return;
    }
    final travel = viewHeight - _scrollIndicatorSize;
    final grabOffset = _grabOffset;
    if (widget.persistent && grabOffset != null) {
      final track = _trackKey.currentContext?.findRenderObject() as RenderBox?;
      if (track == null) return;
      final pointerY = track.globalToLocal(details.globalPosition).dy;
      final top = (pointerY - widget.topPadding - grabOffset).clamp(
        0.0,
        travel,
      );
      // Keep the thumb anchored while lazy rows change the estimated extent.
      setState(() => _draggedThumbTop = top);
      _jumpToThumb(top, travel);
      return;
    }
    final delta = widget.reverse ? -details.primaryDelta! : details.primaryDelta!;
    final positionOffset = delta / travel * (maxExtent - minExtent);
    _scrollController.jumpTo(
      (position + positionOffset).clamp(minExtent, maxExtent),
    );
  }

  void _jumpToThumb(double top, double travel) {
    final scroll = _scrollController.position;
    final min = scroll.minScrollExtent;
    final max = scroll.maxScrollExtent;
    final raw = (top / travel).clamp(0.0, 1.0);
    final fraction = widget.reverse ? 1.0 - raw : raw;
    final target = min + fraction * (max - min);
    if (scroll.pixels != target) scroll.jumpTo(target);
  }

  void _finishDrag() {
    _grabOffset = null;
    final top = _draggedThumbTop;
    if (top != null && mounted) {
      final travel = viewHeight - _scrollIndicatorSize;
      if (_scrollController.hasClients && travel > 0) {
        _jumpToThumb(top, travel);
      }
      setState(() => _draggedThumbTop = null);
    }
    _scheduleHide();
  }

  void onChanged() {
    if (!mounted || !_scrollController.hasClients) return;
    var position = _scrollController.position;
    if (!position.hasContentDimensions) return;

    bool hasChanged = false;
    if (position.minScrollExtent != minExtent ||
        position.maxScrollExtent != maxExtent ||
        position.pixels != this.position) {
      hasChanged = true;
      minExtent = position.minScrollExtent;
      maxExtent = position.maxScrollExtent;
      this.position = position.pixels;
    }

    if (hasChanged) {
      _showScrollbar();
      _scheduleHide();
    }

    if (hasChanged && mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        if (widget.persistent && notification.depth == 0) onChanged();
        return false;
      },
      child: LayoutBuilder(
        builder: (context, constrains) {
          var scrollHeight = (maxExtent - minExtent);
          var height = constrains.maxHeight - widget.topPadding;
          viewHeight = height;
          final travel = math.max(0.0, height - _scrollIndicatorSize);
          var top = scrollHeight == 0
              ? (widget.reverse ? travel : 0.0)
              : (widget.reverse
                        ? 1.0 - ((position - minExtent) / scrollHeight).clamp(0.0, 1.0)
                        : ((position - minExtent) / scrollHeight).clamp(0.0, 1.0)) *
                    travel;
          return Stack(
            key: widget.persistent ? _trackKey : null,
            children: [
              Positioned.fill(child: widget.child),
              if (!widget.persistent || (scrollHeight > 0 && travel > 0))
                Positioned(
                  top:
                      (_draggedThumbTop ?? top).clamp(0.0, travel) +
                      widget.topPadding,
                  right: 0,
                  child: AnimatedOpacity(
                    opacity: widget.persistent || _isVisible ? 1.0 : 0.0,
                    duration: AppDuration.motion(context, AppDuration.standard),
                    curve: AppCurves.fade,
                    child: MouseRegion(
                      cursor: widget.persistent
                          ? (_draggedThumbTop == null
                                ? SystemMouseCursors.grab
                                : SystemMouseCursors.grabbing)
                          : SystemMouseCursors.click,
                      onEnter: (_) => _showScrollbar(),
                      onExit: (_) => _scheduleHide(),
                      child: Listener(
                        behavior: HitTestBehavior.translucent,
                        onPointerDown: (event) {
                          if (widget.persistent) {
                            if (event.buttons != kPrimaryButton) return;
                            _grabOffset = event.localPosition.dy;
                          }
                          _dragGestureRecognizer.addPointer(event);
                        },
                        child: SizedBox(
                          width: _scrollIndicatorSize / 2,
                          height: _scrollIndicatorSize,
                          child: widget.persistent
                              ? Center(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: context.colorScheme.outline,
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.track,
                                      ),
                                    ),
                                    child: SizedBox(
                                      width: 8,
                                      height: _scrollIndicatorSize,
                                    ),
                                  ),
                                )
                              : CustomPaint(
                                  painter: _ScrollIndicatorPainter(
                                    backgroundColor:
                                        context.colorScheme.surface,
                                    shadowColor: context.colorScheme.shadow,
                                  ),
                                  child: Column(
                                    children: [
                                      const Spacer(),
                                      Icon(
                                        PhosphorIconsRegular.caretUp,
                                        size: 18,
                                      ),
                                      Icon(
                                        PhosphorIconsRegular.caretDown,
                                        size: 18,
                                      ),
                                      const Spacer(),
                                    ],
                                  ).paddingLeft(4),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _ScrollIndicatorPainter extends CustomPainter {
  final Color backgroundColor;

  final Color shadowColor;

  const _ScrollIndicatorPainter({
    required this.backgroundColor,
    required this.shadowColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    var path = Path()
      ..moveTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..arcToPoint(Offset(size.width, 0), radius: Radius.circular(size.width));
    canvas.drawShadow(path, shadowColor, 2, true);
    var backgroundPaint = Paint()
      ..color = backgroundColor
      ..style = PaintingStyle.fill;
    path = Path()
      ..moveTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..arcToPoint(Offset(size.width, 0), radius: Radius.circular(size.width));
    canvas.drawPath(path, backgroundPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return oldDelegate is! _ScrollIndicatorPainter ||
        oldDelegate.backgroundColor != backgroundColor ||
        oldDelegate.shadowColor != shadowColor;
  }
}
