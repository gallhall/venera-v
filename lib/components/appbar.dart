part of 'components.dart';

class Appbar extends StatefulWidget implements PreferredSizeWidget {
  const Appbar({
    required this.title,
    this.leading,
    this.actions,
    this.backgroundColor,
    this.style = AppbarStyle.blur,
    super.key,
  });

  final Widget title;

  final Widget? leading;

  final List<Widget>? actions;

  final Color? backgroundColor;

  final AppbarStyle style;

  @override
  State<Appbar> createState() => _AppbarState();

  @override
  Size get preferredSize => const Size.fromHeight(56);
}

class _AppbarState extends State<Appbar> {
  ScrollNotificationObserverState? _scrollNotificationObserver;
  bool _scrolledUnder = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scrollNotificationObserver?.removeListener(_handleScrollNotification);
    _scrollNotificationObserver = ScrollNotificationObserver.maybeOf(context);
    _scrollNotificationObserver?.addListener(_handleScrollNotification);
  }

  @override
  void dispose() {
    if (_scrollNotificationObserver != null) {
      _scrollNotificationObserver!.removeListener(_handleScrollNotification);
      _scrollNotificationObserver = null;
    }
    super.dispose();
  }

  void _handleScrollNotification(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification &&
        defaultScrollNotificationPredicate(notification)) {
      final bool oldScrolledUnder = _scrolledUnder;
      final ScrollMetrics metrics = notification.metrics;
      switch (metrics.axisDirection) {
        case AxisDirection.up:
          // Scroll view is reversed
          _scrolledUnder = metrics.extentAfter > 0;
        case AxisDirection.down:
          _scrolledUnder = metrics.extentBefore > 0;
        case AxisDirection.right:
        case AxisDirection.left:
          // Scrolled under is only supported in the vertical axis, and should
          // not be altered based on horizontal notifications of the same
          // predicate since it could be a 2D scroller.
          break;
      }

      if (_scrolledUnder != oldScrolledUnder) {
        setState(() {
          // React to a change in MaterialState.scrolledUnder
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    var content = Container(
      decoration: BoxDecoration(
        color: widget.backgroundColor ??
            context.colorScheme.surface.toOpacity(0.86),
      ),
      constraints: BoxConstraints(minHeight: _kAppBarHeight + context.padding.top),
      child: Row(
        children: [
          const SizedBox(width: 8),
          widget.leading ?? const SubPageBackButton(),
          const SizedBox(
            width: 16,
          ),
          Expanded(
            child: DefaultTextStyle(
              style: DefaultTextStyle.of(context).style.s20,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              child: widget.title,
            ),
          ),
          ...?widget.actions,
          const SizedBox(
            width: 8,
          )
        ],
      ).paddingTop(context.padding.top),
    );
    if (widget.style == AppbarStyle.shadow) {
      return Material(
        color: context.colorScheme.surface,
        elevation: _scrolledUnder ? 2 : 0,
        child: content,
      );
    } else {
      return BlurEffect(
        blur: _scrolledUnder ? 15 : 0,
        child: content,
      );
    }
  }
}

enum AppbarStyle {
  blur,
  shadow,
}

class SliverAppbar extends StatelessWidget {
  const SliverAppbar({
    super.key,
    required this.title,
    this.leading,
    this.actions,
    this.radius = 0,
    this.style = AppbarStyle.blur,
  });

  final Widget? leading;

  final Widget title;

  final List<Widget>? actions;

  final double radius;

  final AppbarStyle style;

  @override
  Widget build(BuildContext context) {
    return SliverPersistentHeader(
      pinned: true,
      delegate: _MySliverAppBarDelegate(
        leading: leading,
        title: title,
        actions: actions,
        topPadding: MediaQuery.of(context).padding.top,
        barHeight: MediaQuery.textScalerOf(context).scale(_kAppBarHeight),
        radius: radius,
        style: style,
      ),
    );
  }
}

const _kAppBarHeight = 52.0;

class _MySliverAppBarDelegate extends SliverPersistentHeaderDelegate {
  final Widget? leading;

  final Widget title;

  final List<Widget>? actions;

  final double topPadding;

  final double barHeight;

  final double radius;

  final AppbarStyle style;

  _MySliverAppBarDelegate({
    this.leading,
    required this.title,
    this.actions,
    required this.topPadding,
    required this.barHeight,
    this.radius = 0,
    this.style = AppbarStyle.blur,
  });

  @override
  Widget build(
      BuildContext context, double shrinkOffset, bool overlapsContent) {
    var body = Row(
      children: [
        const SizedBox(width: 8),
        leading ??
            (Navigator.of(context).canPop()
                ? const SubPageBackButton()
                : const SizedBox()),
        const SizedBox(
          width: 16,
        ),
        Expanded(
          child: DefaultTextStyle(
            style: DefaultTextStyle.of(context).style.s20,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            child: title,
          ),
        ),
        ...?actions,
        const SizedBox(
          width: 8,
        )
      ],
    ).paddingTop(topPadding);

    if (style == AppbarStyle.blur) {
      return SizedBox.expand(
        child: BlurEffect(
          blur: 15,
          child: Material(
            color: context.colorScheme.surface.toOpacity(0.86),
            elevation: 0,
            borderRadius: BorderRadius.circular(radius),
            child: body,
          ),
        ),
      );
    } else {
      return SizedBox.expand(
        child: Material(
          color: context.colorScheme.surface,
          elevation: shrinkOffset == 0 ? 0 : 2,
          borderRadius: BorderRadius.circular(radius),
          child: body,
        ),
      );
    }
  }

  @override
  double get maxExtent => barHeight + topPadding;

  @override
  double get minExtent => barHeight + topPadding;

  @override
  bool shouldRebuild(SliverPersistentHeaderDelegate oldDelegate) {
    return oldDelegate is! _MySliverAppBarDelegate ||
        leading != oldDelegate.leading ||
        title != oldDelegate.title ||
        actions != oldDelegate.actions ||
        topPadding != oldDelegate.topPadding ||
        barHeight != oldDelegate.barHeight ||
        radius != oldDelegate.radius ||
        style != oldDelegate.style;
  }
}

class AppTabBar extends StatefulWidget {
  const AppTabBar({
    super.key,
    this.controller,
    required this.tabs,
    this.actionButton,
    this.withUnderLine = false,
    this.rememberTabByKey = false,
  });

  final TabController? controller;

  final List<Tab> tabs;

  final Widget? actionButton;

  final bool withUnderLine;
  final bool rememberTabByKey;

  @override
  State<AppTabBar> createState() => _AppTabBarState();
}

class _AppTabBarState extends State<AppTabBar>
    with SingleTickerProviderStateMixin {
  TabController? _controller;
  late List<GlobalKey> keys;
  int? previousIndex;
  final scrollController = ScrollController();
  final contentKey = GlobalKey();
  ScrollState? scrollParent;
  late final scrollId = -identityHashCode(this);
  late final Ticker _wheelTicker;
  double? _wheelTarget;
  Duration? _lastWheelTick;
  static const double _wheelSmoothingRate = 18.0;

  @override
  void initState() {
    super.initState();
    keys = widget.tabs.map((e) => GlobalKey()).toList();
    _wheelTicker = createTicker(_onWheelTick);
  }

  @override
  void dispose() {
    _stopWheelScroll();
    _wheelTicker.dispose();
    _controller?.animation?.removeListener(onTabChanged);
    scrollParent?.onChildInactive(scrollId);
    scrollController.dispose();
    super.dispose();
  }

  void bindController() {
    final controller = widget.controller ?? DefaultTabController.of(context);
    if (controller == _controller) {
      return;
    }
    _controller?.animation?.removeListener(onTabChanged);
    _controller = controller;
    final bucket = PageStorage.of(context);
    final saved = bucket.readState(context);
    final index = widget.rememberTabByKey
        ? widget.tabs.indexWhere((tab) => saved != null && tab.key == saved)
        : saved is int ? saved : -1;
    if (index >= 0 && index < widget.tabs.length) controller.index = index;
    if (widget.rememberTabByKey && widget.tabs.isNotEmpty) {
      bucket.writeState(context, widget.tabs[controller.index].key);
    }
    previousIndex = controller.index;
    controller.animation?.addListener(onTabChanged);
    scrollToTab(controller.index);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final parent = ScrollState.maybeOf(context);
    if (parent != scrollParent) {
      scrollParent?.onChildInactive(scrollId);
      scrollParent = parent;
    }
    bindController();
  }

  @override
  void didUpdateWidget(covariant AppTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (keys.length != widget.tabs.length) {
      keys = List.generate(
        widget.tabs.length,
        (i) => i < keys.length ? keys[i] : GlobalKey(),
      );
    }
    bindController();
  }

  void onTabChanged() {
    final i = _controller!.index;
    if (i == previousIndex) {
      return;
    }
    previousIndex = i;
    if (i < widget.tabs.length) {
      PageStorage.of(context).writeState(
        context, widget.rememberTabByKey ? widget.tabs[i].key : i,
      );
    }
    scrollToTab(i);
  }

  void scrollToTab(int i) {
    _stopWheelScroll();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || i < 0 || i >= keys.length) {
        return;
      }
      // Not ensureVisible: it reveals the tab in the TabBar's own viewport,
      // which is as wide as all tabs, so a long tab far right scrolled the
      // strip back to the start.
      final tab = keys[i].currentContext?.findRenderObject() as RenderBox?;
      final content = contentKey.currentContext?.findRenderObject();
      if (!scrollController.hasClients || tab == null || content == null) {
        return;
      }
      final position = scrollController.position;
      final x = tab.localToGlobal(Offset.zero, ancestor: content).dx;
      final offset = x - (position.viewportDimension - tab.size.width) / 2;
      AppMotion.scrollTo(context, scrollController, offset);
    });
  }

  void _stopWheelScroll() {
    _wheelTarget = null;
    _lastWheelTick = null;
    if (_wheelTicker.isActive) {
      _wheelTicker.stop();
    }
  }

  void _onWheelTick(Duration elapsed) {
    final target = _wheelTarget;
    if (!mounted || target == null || !scrollController.hasClients) {
      _stopWheelScroll();
      return;
    }
    final position = scrollController.position;
    if (!position.hasContentDimensions ||
        position.maxScrollExtent <= position.minScrollExtent) {
      _stopWheelScroll();
      return;
    }
    final clampedTarget = target.clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    final previous = _lastWheelTick;
    _lastWheelTick = elapsed;
    final dt = previous == null
        ? 1 / 60
        : ((elapsed - previous).inMicroseconds / 1000000.0).clamp(0.001, 0.05);
    final current = position.pixels;
    final remaining = clampedTarget - current;
    if (remaining.abs() <= 0.5) {
      if (current != clampedTarget) {
        position.jumpTo(clampedTarget);
      }
      _stopWheelScroll();
      return;
    }
    // Exponential smoothing keeps discrete wheel ticks fluid without
    // restarting a fixed-duration curve on every event.
    final alpha = 1 - math.exp(-_wheelSmoothingRate * dt);
    position.jumpTo(current + remaining * alpha);
  }

  void onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollInertiaCancelEvent) {
      _stopWheelScroll();
      return;
    }
    if (event is! PointerScrollEvent || keys.isEmpty) {
      return;
    }
    if (!scrollController.hasClients) {
      return;
    }
    final position = scrollController.position;
    if (!position.hasContentDimensions) {
      return;
    }
    final isHorizontal = event.scrollDelta.dx != 0;
    final canScroll = position.maxScrollExtent > position.minScrollExtent;
    if (!canScroll) {
      if (isHorizontal) {
        GestureBinding.instance.pointerSignalResolver.register(event, (_) {});
      }
      return;
    }
    scrollParent?.onChildActive(scrollId);
    GestureBinding.instance.pointerSignalResolver.register(event, (signal) {
      if (!mounted || !scrollController.hasClients) {
        return;
      }
      final pos = scrollController.position;
      if (!pos.hasContentDimensions ||
          pos.maxScrollExtent <= pos.minScrollExtent) {
        _stopWheelScroll();
        return;
      }
      final delta = isHorizontal ? event.scrollDelta.dx : event.scrollDelta.dy;
      final direction = pos.axisDirection == AxisDirection.left ? -1 : 1;
      final signedDelta = delta * direction;
      final immediate =
          event.kind == PointerDeviceKind.trackpad ||
          MediaQuery.disableAnimationsOf(context);
      if (immediate) {
        _stopWheelScroll();
        pos.jumpTo(
          (pos.pixels + signedDelta).clamp(
            pos.minScrollExtent,
            pos.maxScrollExtent,
          ),
        );
        return;
      }
      final current = pos.pixels;
      final pending = _wheelTarget;
      final base =
          pending != null && signedDelta.sign == (pending - current).sign
          ? pending
          : current;
      final target = (base + signedDelta).clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
      );
      if ((target - current).abs() <= 0.5) {
        _stopWheelScroll();
        if (current != target) {
          pos.jumpTo(target);
        }
        return;
      }
      _wheelTarget = target;
      if (!_wheelTicker.isActive) {
        _lastWheelTick = null;
        _wheelTicker.start();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final height = MediaQuery.textScalerOf(context).scale(36) + 12;
    final strip = MouseRegion(
      onEnter: (_) {
        if (scrollController.hasClients &&
            scrollController.position.hasContentDimensions &&
            scrollController.position.maxScrollExtent >
                scrollController.position.minScrollExtent) {
          scrollParent?.onChildActive(scrollId);
        }
      },
      onExit: (_) => scrollParent?.onChildInactive(scrollId),
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => _stopWheelScroll(),
        onPointerPanZoomStart: (_) => _stopWheelScroll(),
        onPointerSignal: onPointerSignal,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(
            dragDevices: {
              ...ScrollConfiguration.of(context).dragDevices,
              PointerDeviceKind.mouse,
            },
          ),
          child: widget.tabs.isEmpty
              ? const SizedBox.shrink()
              : SingleChildScrollView(
                  key: const PageStorageKey('scroll'),
                  controller: scrollController,
                  scrollDirection: Axis.horizontal,
                  child: Listener(
                    // Register before SingleChildScrollView's own Scrollable
                    // so wheel dx/dy both use smooth accumulation instead of
                    // the inner Scrollable jumping directly on dx.
                    behavior: HitTestBehavior.translucent,
                    onPointerSignal: onPointerSignal,
                    child: Row(
                      key: contentKey,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TabBar(
                          controller: _controller,
                          isScrollable: true,
                          physics: const NeverScrollableScrollPhysics(),
                          tabAlignment: TabAlignment.start,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm, vertical: 6,
                          ),
                          labelPadding: const EdgeInsets.symmetric(horizontal: 16),
                          indicatorSize: TabBarIndicatorSize.tab,
                          indicator: BoxDecoration(
                            color: colors.secondaryContainer,
                            borderRadius: BorderRadius.circular(AppRadius.md),
                          ),
                          dividerColor: Colors.transparent,
                          automaticIndicatorColorAdjustment: false,
                          labelColor: colors.onSecondaryContainer,
                          unselectedLabelColor: colors.onSurfaceVariant,
                          labelStyle: ts.s14.copyWith(fontWeight: FontWeight.w600),
                          unselectedLabelStyle: ts.s14.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                          splashBorderRadius: BorderRadius.circular(AppRadius.md),
                          tabs: List.generate(widget.tabs.length, (i) => SizedBox(
                            key: keys[i],
                            height: MediaQuery.textScalerOf(context).scale(36),
                            child: widget.tabs[i],
                          )),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
    return SizedBox(
      height: height,
      width: double.infinity,
      child: widget.actionButton == null
          ? strip
          : Row(
              children: [
                Expanded(child: strip),
                const VerticalDivider(width: 1, indent: 12, endIndent: 12),
                widget.actionButton!.paddingHorizontal(AppSpacing.xs),
              ],
            ),
    );
  }
}

InputDecoration appSearchDecoration(
  BuildContext context, {
  String? hint,
  Widget? prefixIcon,
  Widget? suffixIcon,
  bool dense = false,
}) {
  final colors = context.colorScheme;
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(AppRadius.lg),
    borderSide: BorderSide.none,
  );
  return InputDecoration(
    hintText: hint ?? 'Search'.tl,
    filled: true,
    isDense: dense,
    fillColor: colors.surfaceContainer,
    prefixIcon: prefixIcon,
    suffixIcon: suffixIcon,
    contentPadding: EdgeInsets.symmetric(
      horizontal: AppSpacing.lg,
      vertical: dense ? AppSpacing.md : AppSpacing.lg,
    ),
    border: border,
    enabledBorder: border,
    focusedBorder: border.copyWith(
      borderSide: BorderSide(color: colors.primary, width: 1.5),
    ),
  );
}

class SearchBarController {
  _SearchBarMixin? _state;

  final void Function(String text)? onSearch;

  String currentText;

  void setText(String text) {
    _state?.setText(text);
  }

  String get text => _state?.getText() ?? '';

  set text(String text) {
    setText(text);
  }

  SearchBarController({this.onSearch, this.currentText = ''});
}

abstract mixin class _SearchBarMixin {
  void setText(String text);

  String getText();
}

class SliverSearchBar extends StatefulWidget {
  const SliverSearchBar({
    super.key,
    required this.controller,
    this.onChanged,
    this.action,
    this.focusNode,
    this.title,
  });

  final SearchBarController controller;

  final void Function(String)? onChanged;

  final Widget? action;

  final FocusNode? focusNode;

  /// Shown in an app bar row with the back button above the field, which
  /// then has no back button of its own.
  final String? title;

  @override
  State<SliverSearchBar> createState() => _SliverSearchBarState();
}

class _SliverSearchBarState extends State<SliverSearchBar>
    with _SearchBarMixin {
  late TextEditingController _editingController;

  late SearchBarController _controller;

  @override
  void initState() {
    _controller = widget.controller;
    _controller._state = this;
    _editingController = TextEditingController(text: _controller.currentText);
    super.initState();
  }

  @override
  void setText(String text) {
    _editingController.text = text;
  }

  @override
  String getText() {
    return _editingController.text;
  }

  @override
  Widget build(BuildContext context) {
    return SliverPersistentHeader(
      pinned: true,
      delegate: _SliverSearchBarDelegate(
        editingController: _editingController,
        controller: _controller,
        topPadding: MediaQuery.of(context).padding.top,
        barHeight: MediaQuery.textScalerOf(context).scale(56),
        onChanged: widget.onChanged,
        action: widget.action,
        focusNode: widget.focusNode,
        title: widget.title,
      ),
    );
  }
}

class _SliverSearchBarDelegate extends SliverPersistentHeaderDelegate {
  final TextEditingController editingController;

  final SearchBarController controller;

  final double topPadding;

  final double barHeight;

  final void Function(String)? onChanged;

  final Widget? action;

  final String? title;

  final FocusNode? focusNode;

  const _SliverSearchBarDelegate({
    required this.editingController,
    required this.controller,
    required this.topPadding,
    required this.barHeight,
    this.onChanged,
    this.action,
    this.focusNode,
    this.title,
  });

  static const _kAppBarHeight = 72.0;

  /// The title row of a normal app bar, then the field.
  static const _kTitledHeight = _kAppBarHeight + 52.0;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return _RoundedSearchBar(
      editingController: editingController,
      controller: controller,
      topPadding: topPadding,
      focusNode: focusNode,
      onChanged: onChanged,
      action: action,
      title: title,
    );
  }

  @override
  double get maxExtent =>
      (title == null ? _kAppBarHeight : _kTitledHeight) + topPadding + barHeight - 56;

  @override
  double get minExtent => maxExtent;

  @override
  bool shouldRebuild(covariant SliverPersistentHeaderDelegate oldDelegate) {
    return oldDelegate is! _SliverSearchBarDelegate ||
        editingController != oldDelegate.editingController ||
        controller != oldDelegate.controller ||
        topPadding != oldDelegate.topPadding ||
        barHeight != oldDelegate.barHeight ||
        onChanged != oldDelegate.onChanged ||
        action != oldDelegate.action ||
        focusNode != oldDelegate.focusNode ||
        title != oldDelegate.title;
  }
}

class AppSearchBar extends StatefulWidget {
  const AppSearchBar({super.key, required this.controller, this.action});

  final SearchBarController controller;

  final Widget? action;

  @override
  State<AppSearchBar> createState() => _SearchBarState();
}

class _SearchBarState extends State<AppSearchBar> with _SearchBarMixin {
  late TextEditingController _editingController;

  late SearchBarController _controller;

  @override
  void setText(String text) {
    _editingController.text = text;
  }

  @override
  String getText() {
    return _editingController.text;
  }

  @override
  void initState() {
    _controller = widget.controller;
    _controller._state = this;
    _editingController = TextEditingController(text: _controller.currentText);
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;
    return _RoundedSearchBar(
      editingController: _editingController,
      controller: _controller,
      topPadding: topPadding,
      action: widget.action,
    );
  }
}

class _RoundedSearchBar extends StatelessWidget {
  const _RoundedSearchBar({
    required this.editingController,
    required this.controller,
    required this.topPadding,
    this.focusNode,
    this.onChanged,
    this.action,
    this.title,
  });

  final TextEditingController editingController;
  final SearchBarController controller;
  final double topPadding;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final String? title;

  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final field = Padding(
        padding: title == null
            ? EdgeInsets.fromLTRB(8, topPadding + 8, 16, 8)
            : EdgeInsets.fromLTRB(16, topPadding + 52, 16, 8),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Row(
                children: [
                  if (title == null) ...[
                    const BackButton(),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: TextField(
                      focusNode: focusNode,
                      controller: editingController,
                      textInputAction: TextInputAction.search,
                      decoration: appSearchDecoration(
                        context,
                        prefixIcon: Icon(
                          PhosphorIconsRegular.magnifyingGlass,
                          size: 22,
                          color: colors.onSurfaceVariant,
                        ),
                        suffixIcon: ListenableBuilder(
                          listenable: editingController,
                          builder: (context, child) =>
                              editingController.text.isEmpty
                              ? const SizedBox.shrink()
                              : IconButton(
                                  tooltip: "Clear".tl,
                                  icon: const Icon(PhosphorIconsRegular.x, size: 20),
                                  onPressed: () {
                                    editingController.clear();
                                    onChanged?.call("");
                                  },
                                ),
                        ),
                      ),
                      onSubmitted: (text) => controller.onSearch?.call(text),
                      onChanged: onChanged,
                    ),
                  ),
                  if (action != null) ...[
                    const SizedBox(width: AppSpacing.sm),
                    action!,
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    return ColoredBox(
      color: colors.surface,
      child: title == null
          ? field
          : Stack(
              children: [
                // Laid out like the other pages' app bars.
                Positioned(
                  top: topPadding,
                  left: 0,
                  right: 0,
                  height: 52,
                  child: Row(
                    children: [
                      const SizedBox(width: 8),
                      Tooltip(
                        message: "Back".tl,
                        child: IconButton(
                          icon: const Icon(PhosphorIconsRegular.arrowLeft),
                          onPressed: () => Navigator.maybePop(context),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text(
                          title!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DefaultTextStyle.of(
                            context,
                          ).style.s20,
                        ),
                      ),
                    ],
                  ),
                ),
                field,
              ],
            ),
    );
  }
}

class TabActionButton extends StatelessWidget {
  const TabActionButton({
    super.key,
    required this.icon,
    required this.text,
    required this.onPressed,
  });

  final Icon icon;

  final String text;

  final void Function() onPressed;

  static const _kTabHeight = 46.0;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Container(
        height: _kTabHeight,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: IconTheme(
          data: IconThemeData(size: 20, color: context.colorScheme.primary),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ts.withColor(context.colorScheme.primary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
