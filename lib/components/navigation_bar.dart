part of 'components.dart';

class PaneItemEntry {
  String label;

  IconData icon;

  IconData activeIcon;

  PaneItemEntry({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });
}

class PaneActionEntry {
  String label;

  IconData icon;

  VoidCallback onTap;

  PaneActionEntry({
    required this.label,
    required this.icon,
    required this.onTap,
  });
}

class NaviPane extends StatefulWidget {
  /// Visible bar content height; the toast already accounts for the safe area.
  static final bottomBarHeight = ValueNotifier<double>(0);

  const NaviPane({
    required this.paneItems,
    required this.paneActions,
    required this.pageBuilder,
    this.initialPage = 0,
    this.onPageChanged,
    required this.observer,
    required this.navigatorKey,
    super.key,
  });

  final List<PaneItemEntry> paneItems;

  final List<PaneActionEntry> paneActions;

  final Widget Function(int page) pageBuilder;

  final void Function(int index)? onPageChanged;

  final int initialPage;

  final NaviObserver observer;

  final GlobalKey<NavigatorState> navigatorKey;

  @override
  State<NaviPane> createState() => NaviPaneState();

  static NaviPaneState of(BuildContext context) {
    return context.findAncestorStateOfType<NaviPaneState>()!;
  }
}

typedef NaviItemTapListener = void Function(int);

/// Listen only while this page is mounted. Returning from a different
/// destination must restore the scroll position instead of resetting it.
mixin MainPageScroll<T extends StatefulWidget> on State<T> {
  final scrollController = ScrollController();
  NaviPaneState? _pane;
  int get navigationIndex;
  bool get activeTab => true;

  void _onNavigationTap(int index) {
    if (index == navigationIndex && index == _pane?.currentPage &&
        activeTab && scrollController.positions.length == 1) {
      AppMotion.scrollTo(context, scrollController, 0);
    }
  }

  @override
  void initState() {
    super.initState();
    _pane = context.findAncestorStateOfType<NaviPaneState>();
    _pane?.addNaviItemTapListener(_onNavigationTap);
  }

  @override
  void dispose() {
    _pane?.removeNaviItemTapListener(_onNavigationTap);
    scrollController.dispose();
    super.dispose();
  }
}

class NaviPaneState extends State<NaviPane>
    with SingleTickerProviderStateMixin {
  bool _canPop = true;

  late int _currentPage = widget.initialPage;

  int get currentPage => _currentPage;

  set currentPage(int value) {
    if (value == _currentPage) {
      return;
    }
    _currentPage = value;
    widget.onPageChanged?.call(value);
  }

  void Function()? mainViewUpdateHandler;

  late AnimationController controller;

  final _naviItemTapListeners = <NaviItemTapListener>[];

  void addNaviItemTapListener(NaviItemTapListener listener) {
    _naviItemTapListeners.add(listener);
  }

  void removeNaviItemTapListener(NaviItemTapListener listener) {
    _naviItemTapListeners.remove(listener);
  }

  static const _kBottomBarHeight = 64.0;

  static const _kFoldedSideBarWidth = 72.0;

  static const _kSideBarWidth = 224.0;

  static const _kTopBarHeight = 48.0;

  double get bottomBarHeight =>
      _kBottomBarHeight + MediaQuery.of(context).padding.bottom;

  void onNavigatorStateChange() {
    onRebuild(context);
    _updateBottomBarHeight();
  }

  void _updateBottomBarHeight() {
    // Route and animation notifications may arrive during build. Publish after
    // layout, reading current state so queued callbacks cannot publish stale data.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final outerRoute = ModalRoute.of(context);
      final mainRoute = widget.observer.routes.firstOrNull;
      NaviPane.bottomBarHeight.value = controller.value < 2 &&
              (outerRoute?.isCurrent ?? true) &&
              (mainRoute?.isCurrent ?? false)
          ? _kBottomBarHeight * (2 - controller.value)
          : 0;
    });
  }

  void updatePage(int index) {
    for (var listener in _naviItemTapListeners) {
      listener(index);
    }
    if (widget.observer.routes.length > 1) {
      widget.navigatorKey.currentState!.popUntil((route) => route.isFirst);
    }
    if (currentPage == index) {
      return;
    }
    setState(() {
      currentPage = index;
    });
    mainViewUpdateHandler?.call();
  }

  @override
  void initState() {
    controller = AnimationController(
      duration: AppDuration.scaled(AppDuration.layout),
      lowerBound: 1,
      upperBound: 3,
      vsync: this,
    );
    controller.addListener(_updateBottomBarHeight);
    widget.observer.addListener(onNavigatorStateChange);
    super.initState();
  }

  @override
  void dispose() {
    controller.removeListener(_updateBottomBarHeight);
    controller.dispose();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      NaviPane.bottomBarHeight.value = 0;
    });
    widget.observer.removeListener(onNavigatorStateChange);
    super.dispose();
  }

  double targetFormContext(BuildContext context) {
    var width = MediaQuery.of(context).size.width;
    double target = 1;
    if (width > changePoint) {
      target = 2;
    }
    if (width > changePoint2) {
      target = 3;
    }
    return target;
  }

  double? animationTarget;

  void onRebuild(BuildContext context) {
    final target = targetFormContext(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (animationTarget == target && (!reduced || !controller.isAnimating)) {
      return;
    }
    final initial = animationTarget == null;
    animationTarget = target;
    if (initial || reduced) {
      controller.value = target;
      return;
    }
    // Use the same progress for the rail, labels and content inset.
    controller.animateTo(
      target,
      duration: AppDuration.scaled(AppDuration.layout),
      curve: AppCurves.layout,
    );
  }

  @override
  Widget build(BuildContext context) {
    onRebuild(context);
    // Depend on the outer route too (e.g. a reader pushed on the root navigator).
    ModalRoute.of(context)?.isCurrent;
    _updateBottomBarHeight();
    final mq = MediaQuery.of(context);
    final sideInsets = (App.isMobile && mq.orientation == Orientation.landscape)
        ? EdgeInsets.only(
            left: math.max(mq.viewPadding.left, mq.systemGestureInsets.left),
            right: math.max(mq.viewPadding.right, mq.systemGestureInsets.right),
          )
        : EdgeInsets.zero;
    return _NaviPopScope(
      action: () {
        if (App.mainNavigatorKey!.currentState!.canPop()) {
          App.mainNavigatorKey!.currentState!.maybePop();
        } else {
          SystemNavigator.pop();
        }
      },
      popGesture: App.isIOS && context.width >= changePoint,
      child: AnimatedBuilder(
        animation: controller,
        // Only the rail and the content inset change during this transition.
        child: buildMainView(),
        builder: (context, child) {
          final value = controller.value;
          Widget content = Stack(
            children: [
              Positioned(
                left: _kFoldedSideBarWidth * ((value - 2.0).clamp(-1.0, 0.0)),
                top: 0,
                bottom: 0,
                child: ExcludeFocus(
                  excluding: value < 2,
                  child: buildLeft(),
                ),
              ),
              Positioned.fill(
                left:
                    _kFoldedSideBarWidth * ((value - 1).clamp(0, 1)) +
                    (_kSideBarWidth - _kFoldedSideBarWidth) *
                        ((value - 2).clamp(0, 1)),
                child: child!,
              ),
            ],
          );
          if (sideInsets != EdgeInsets.zero) {
            content = Padding(
              padding: sideInsets,
              child: content,
            );
          }
          return content;
        },
      ),
    );
  }

  final _heroController = MaterialApp.createMaterialHeroController();

  Widget buildMainView() {
    return HeroControllerScope(
      controller: _heroController,
      child: ValueListenableBuilder(
        valueListenable: DownloadNotification.keepAppOpen,
        builder: (context, keepAppOpen, child) => PopScope(
          canPop: _canPop && !keepAppOpen,
          onPopInvokedWithResult: (didPop, result) {
            if (didPop) {
              return;
            }
            if (_canPop) {
              DownloadNotification.moveToBackground();
            } else {
              widget.navigatorKey.currentState?.maybePop(result);
            }
          },
          child: child!,
        ),
        child: NotificationListener<NavigationNotification>(
          onNotification: (NavigationNotification notification) {
            final bool nextCanPop = !notification.canHandlePop;
            if (nextCanPop != _canPop) {
              setState(() {
                _canPop = nextCanPop;
              });
            }
            // The PopScope above speaks for this navigator: it also blocks
            // the pop while a download runs. Letting the notification of the
            // inner navigator through would tell Android that the app does
            // not handle Back, and Android would then close the activity
            // itself, without asking the PopScope.
            return true;
          },
          child: Navigator(
            observers: [widget.observer],
            key: widget.navigatorKey,
            onGenerateRoute: (settings) => AppPageRoute(
              preventRebuild: false,
              builder: (context) {
                return _NaviMainView(state: this);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget buildTop(int page) {
    return Material(
      color: context.colorScheme.surface,
      child: Container(
        padding: const EdgeInsets.only(left: 16, right: 16),
        constraints: const BoxConstraints(minHeight: _kTopBarHeight),
        width: double.infinity,
        child: Row(
          children: [
            Expanded(child: Text(
              widget.paneItems[page].label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ts.s20.copyWith(fontWeight: FontWeight.w600),
            )),
            for (var action in widget.paneActions)
              Tooltip(
                message: action.label,
                child: IconButton(
                  icon: Icon(action.icon),
                  onPressed: action.onTap,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget buildBottom() {
    return Material(
      color: context.colorScheme.surfaceContainerLow,
      textStyle: Theme.of(context).textTheme.labelSmall,
      elevation: 0,
      child: SizedBox(
        height: _kBottomBarHeight,
        child: _BottomNavigation(
          items: widget.paneItems,
          selected: currentPage,
          onTap: updatePage,
        ),
      ),
    );
  }

  Widget buildLeft() {
    final value = controller.value;
    const paddingHorizontal = 8.0;
    return Material(
      color: context.colorScheme.surfaceContainerLow,
      child: Container(
        width:
            _kFoldedSideBarWidth +
            (_kSideBarWidth - _kFoldedSideBarWidth) * ((value - 2).clamp(0, 1)),
        height: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: paddingHorizontal),
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(children: [
                    const SizedBox(height: AppSpacing.lg),
                    SizedBox(height: MediaQuery.paddingOf(context).top),
                    ...List<Widget>.generate(
                      widget.paneItems.length,
                      (index) => _SideNaviWidget(
                        enabled: currentPage == index,
                        entry: widget.paneItems[index],
                        expansion: (value - 2).clamp(0.0, 1.0),
                        onTap: () {
                          updatePage(index);
                        },
                        key: ValueKey(index),
                      ),
                    ),
                  ]),
                  Column(children: [
                    ...List<Widget>.generate(
                      widget.paneActions.length,
                      (index) => _PaneActionWidget(
                        entry: widget.paneActions[index],
                        expansion: (value - 2).clamp(0.0, 1.0),
                        key: ValueKey(index + widget.paneItems.length),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SideNaviWidget extends StatelessWidget {
  const _SideNaviWidget({
    required this.enabled,
    required this.entry,
    required this.onTap,
    required this.expansion,
    super.key,
  });

  final bool enabled;

  final PaneItemEntry entry;

  final VoidCallback onTap;

  final double expansion;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final foreground = enabled
        ? colors.onSecondaryContainer
        : colors.onSurfaceVariant;
    final icon = Icon(enabled ? entry.activeIcon : entry.icon, color: foreground);
    final horizontal = expansion >= 0.5;
    final label = Text(
      entry.label,
      maxLines: 1,
      overflow: horizontal ? TextOverflow.ellipsis : null,
      softWrap: false,
      style: (horizontal ? ts.s14 : ts.s12).copyWith(
        color: foreground,
        fontWeight: enabled ? FontWeight.w600 : FontWeight.w500,
      ),
    );
    final radius = BorderRadius.circular(AppRadius.md);
    return Semantics(
      selected: enabled,
      button: true,
      child: Material(
        color: enabled ? colors.secondaryContainer : Colors.transparent,
        animationDuration: AppDuration.motion(context, AppDuration.fast),
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: SizedBox(
            width: double.infinity,
            height: MediaQuery.textScalerOf(context).scale(64 - 16 * expansion),
            child: Stack(
              alignment: AlignmentDirectional.centerStart,
              children: [
                SizedBox(
                  width: 56,
                  child: Transform.translate(
                    offset: Offset(0, -10 * (1 - expansion)),
                    child: icon,
                  ),
                ),
                // Switch label placement while it is transparent.
                Opacity(
                  opacity: (2 * expansion - 1).abs(),
                  alwaysIncludeSemantics: true,
                  child: horizontal
                      ? Padding(
                          padding: const EdgeInsetsDirectional.only(
                            start: 52,
                            end: AppSpacing.lg,
                          ),
                          child: label,
                        )
                      : SizedBox(
                          width: 56,
                          child: Transform.translate(
                            offset: const Offset(0, 14),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: label,
                            ).paddingHorizontal(AppSpacing.xs),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    ).paddingVertical(AppSpacing.xs);
  }
}

class _PaneActionWidget extends StatelessWidget {
  const _PaneActionWidget({
    required this.entry,
    required this.expansion,
    super.key,
  });

  final PaneActionEntry entry;

  final double expansion;

  @override
  Widget build(BuildContext context) {
    return _SideNaviWidget(
      enabled: false,
      entry: PaneItemEntry(
        label: entry.label,
        icon: entry.icon,
        activeIcon: entry.icon,
      ),
      onTap: entry.onTap,
      expansion: expansion,
    );
  }
}

class _BottomNavigation extends StatefulWidget {
  const _BottomNavigation({
    required this.items,
    required this.selected,
    required this.onTap,
  });

  final List<PaneItemEntry> items;
  final int selected;
  final ValueChanged<int> onTap;

  @override
  State<_BottomNavigation> createState() => _BottomNavigationState();
}

class _BottomNavigationState extends State<_BottomNavigation>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: AppDuration.scaled(AppDuration.bottomSelection),
    value: 1,
  );
  late double _from = widget.selected.toDouble();
  double _initialStretch = 0;
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced) _motion.value = 1;
  }

  // Measure travel in tab widths so resizing never changes the destination.
  double _position(int target) => ui.lerpDouble(
    _from,
    target,
    AppCurves.bottomSelection.transform(_motion.value),
  )!;

  double _stretch(int target) {
    final t = _motion.value;
    final distance = (target - _from).abs().clamp(0.0, 1.3);
    final wave = math.sin(math.pi * t);
    // Peak before halfway, then let the trailing edge catch up.
    final stretch = distance * wave * wave *
        (0.52 + 0.38 * math.sin(2 * math.pi * t));
    return math.max(_initialStretch * (1 - t), stretch);
  }

  double get _bounce {
    final t = _motion.value;
    if (t <= 0.4 || t == 1) return 0;
    final progress = (t - 0.4) / 0.6;
    return math.sin(progress * math.pi * 1.5) * (1 - progress) * 1.5;
  }

  @override
  void didUpdateWidget(_BottomNavigation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_reduced || oldWidget.selected == widget.selected) return;
    // Continue from the visible position and shape if another tap interrupts.
    _initialStretch = _stretch(oldWidget.selected);
    _from = _position(oldWidget.selected);
    _motion.forward(from: 0);
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.items.length;
    final selected = widget.selected;
    return LayoutBuilder(
      builder: (context, constraints) {
        final slot = constraints.maxWidth / count;
        return AnimatedBuilder(
          animation: _motion,
          builder: (context, _) {
            final x = _position(selected);
            final stretch = _stretch(selected);
            final width = 56 * (1 + stretch);
            final height = 32 * (1 - stretch * 0.18);
            return Stack(
              fit: StackFit.expand,
              children: [
                PositionedDirectional(
                  start: slot * (x + 0.5) - width / 2,
                  top: AppSpacing.xs + (32 - height) / 2,
                  width: width,
                  height: height,
                  child: DecoratedBox(
                    key: const ValueKey('bottom-selection'),
                    decoration: BoxDecoration(
                      color: context.colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var i = 0; i < count; i++)
                      Expanded(
                        child: _SingleBottomNaviWidget(
                          enabled: i == selected,
                          entry: widget.items[i],
                          bounce: i == selected ? _bounce : 0,
                          onTap: () => widget.onTap(i),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _SingleBottomNaviWidget extends StatelessWidget {
  const _SingleBottomNaviWidget({
    required this.enabled,
    required this.entry,
    required this.onTap,
    required this.bounce,
  });

  final double bounce;
  final bool enabled;
  final PaneItemEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return Semantics(
      selected: enabled,
      button: true,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        focusColor: colors.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            const SizedBox(height: AppSpacing.xs),
            SizedBox(
              height: 32,
              child: Transform.translate(
                offset: Offset(0, -2 * bounce),
                child: Transform.scale(
                  scale: 1 + 0.08 * bounce,
                  child: Icon(
                    enabled ? entry.activeIcon : entry.icon,
                    color: enabled
                        ? colors.onSecondaryContainer
                        : colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  entry.label,
                  maxLines: 1,
                  style: ts.s12.copyWith(
                    color: enabled ? colors.onSurface : colors.onSurfaceVariant,
                    fontWeight: enabled ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class NaviObserver extends NavigatorObserver implements Listenable {
  var routes = Queue<Route>();

  int get pageCount {
    int count = 0;
    for (var route in routes) {
      if (route is AppPageRoute) {
        count++;
      }
    }
    return count;
  }

  @override
  void didPop(Route route, Route? previousRoute) {
    routes.removeLast();
    notifyListeners();
  }

  @override
  void didPush(Route route, Route? previousRoute) {
    routes.addLast(route);
    notifyListeners();
  }

  @override
  void didRemove(Route route, Route? previousRoute) {
    routes.remove(route);
    notifyListeners();
  }

  @override
  void didReplace({Route? newRoute, Route? oldRoute}) {
    routes.remove(oldRoute);
    if (newRoute != null) {
      routes.add(newRoute);
    }
    notifyListeners();
  }

  List<VoidCallback> listeners = [];

  @override
  void addListener(VoidCallback listener) {
    listeners.add(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    listeners.remove(listener);
  }

  void notifyListeners() {
    for (var listener in listeners) {
      listener();
    }
  }
}

class _NaviPopScope extends StatelessWidget {
  const _NaviPopScope({
    required this.child,
    this.popGesture = false,
    required this.action,
  });

  final Widget child;
  final bool popGesture;
  final VoidCallback action;

  static bool panStartAtEdge = false;

  @override
  Widget build(BuildContext context) {
    Widget res = child;
    if (popGesture) {
      res = GestureDetector(
        onPanStart: (details) {
          if (details.globalPosition.dx < 64) {
            panStartAtEdge = true;
          }
        },
        onPanEnd: (details) {
          if (details.velocity.pixelsPerSecond.dx < 0 ||
              details.velocity.pixelsPerSecond.dx > 0) {
            if (panStartAtEdge) {
              action();
            }
          }
          panStartAtEdge = false;
        },
        child: res,
      );
    }
    return res;
  }
}

class _NaviMainView extends StatefulWidget {
  const _NaviMainView({required this.state});

  final NaviPaneState state;

  @override
  State<_NaviMainView> createState() => _NaviMainViewState();
}

class _NaviMainViewState extends State<_NaviMainView>
    with SingleTickerProviderStateMixin {
  NaviPaneState get state => widget.state;

  final _pageHostKey = GlobalKey();
  late bool _showAppBar = state.controller.value < 2;
  late int _visiblePage = state.currentPage;
  bool _reduced = false;
  late final AnimationController _opacity = AnimationController(
    vsync: this,
    value: 1,
    duration: AppDuration.scaled(AppDuration.tabEnter),
    reverseDuration: AppDuration.scaled(AppDuration.tabExit),
  )..addStatusListener((status) {
    if (status == AnimationStatus.dismissed) {
      setState(() => _setVisiblePage(state.currentPage));
      _opacity.forward();
    }
  });

  // ScrollPosition only writes to PageStorage on didEndScroll(), so a page
  // unmounted mid-fling or mid-wheel-scroll would otherwise lose its offset.
  void _saveScrollOffsets() {
    final root = _pageHostKey.currentContext;
    if (root == null) return;
    final inBuild = SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks;
    void visit(Element element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        final scrollable = element.state as ScrollableState;
        final position = scrollable.position;
        if (position.keepScrollOffset &&
            position.hasPixels &&
            position.isScrollingNotifier.value) {
          if (!inBuild && position is ScrollPositionWithSingleContext) {
            position.goIdle();
          } else {
            final offset = position.hasContentDimensions
                ? position.pixels.clamp(
                    position.minScrollExtent,
                    position.maxScrollExtent,
                  )
                : position.pixels;
            PageStorage.maybeOf(scrollable.storageContext)
                ?.writeState(scrollable.storageContext, offset);
          }
        }
      }
      element.visitChildren(visit);
    }
    root.visitChildElements(visit);
  }

  void _setVisiblePage(int page) {
    if (_visiblePage == page) return;
    _saveScrollOffsets();
    _visiblePage = page;
  }

  // Mount a single page. While the old one fades out, subsequent taps
  // simply change the destination. Returning to it reverses the fade.
  void _switchPage() {
    if (_reduced || ModalRoute.of(context)?.isCurrent == false) {
      _opacity.value = 1;
      _setVisiblePage(state.currentPage);
    } else if (state.currentPage == _visiblePage || _opacity.isDismissed) {
      _setVisiblePage(state.currentPage);
      _opacity.forward();
    } else if (_opacity.status != AnimationStatus.reverse) {
      _opacity.reverse();
    }
    setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced) {
      _setVisiblePage(state.currentPage);
      _opacity.value = 1;
    }
  }

  Widget _compactBar(Widget bar, Alignment alignment) {
    return AnimatedBuilder(
      animation: state.controller,
      child: bar,
      builder: (context, child) => ClipRect(
        child: Align(
          alignment: alignment,
          heightFactor: (2 - state.controller.value).clamp(0.0, 1.0),
          child: child,
        ),
      ),
    );
  }

  void _onLayoutChanged() {
    final showAppBar = state.controller.value < 2;
    if (showAppBar != _showAppBar) {
      setState(() => _showAppBar = showAppBar);
    }
  }

  @override
  void initState() {
    state.controller.addListener(_onLayoutChanged);
    state.mainViewUpdateHandler = _switchPage;
    super.initState();
  }

  @override
  void dispose() {
    state.controller.removeListener(_onLayoutChanged);
    state.mainViewUpdateHandler = null;
    _opacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ModalRoute.of(context)?.isCurrent;
    state._updateBottomBarHeight();
    var shouldShowAppBar = _showAppBar;
    return Column(
      children: [
        if (shouldShowAppBar)
          _compactBar(
            state.buildTop(_visiblePage).paddingTop(context.padding.top),
            Alignment.bottomCenter,
          ),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: shouldShowAppBar,
            removeBottom: shouldShowAppBar,
            child: ColoredBox(
              color: context.colorScheme.surface.withAlpha(255),
              child: IgnorePointer(
                ignoring: _visiblePage != state.currentPage,
                child: FadeTransition(
                  key: _pageHostKey,
                  opacity: _opacity.drive(CurveTween(curve: AppCurves.fade)),
                  child: KeyedSubtree(
                    key: ValueKey(_visiblePage),
                    child: state.widget.pageBuilder(_visiblePage),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (shouldShowAppBar)
          _compactBar(
            ColoredBox(
              color: context.colorScheme.surfaceContainerLow,
              child: state.buildBottom().paddingBottom(context.padding.bottom),
            ),
            Alignment.topCenter,
          ),
      ],
    );
  }
}
