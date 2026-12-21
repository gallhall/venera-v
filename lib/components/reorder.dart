part of 'components.dart';

/// Shared feedback around a vertical reorderable list or a favorite grid.
/// The underlying list still owns gestures, auto-scroll, semantics and order.
class AppReorderRegion extends StatefulWidget {
  const AppReorderRegion({
    super.key,
    required this.builder,
    this.cards = false,
    this.grid = false,
  });
  final Widget Function(AppReorderFeedback drag) builder;
  final bool cards;
  final bool grid;

  @override
  AppReorderFeedback createState() => AppReorderFeedback();
}

class AppReorderFeedback extends State<AppReorderRegion> {
  final _rows = <_ReorderPressState>{};
  final _gap = ValueNotifier<Rect?>(null);
  final _target = ValueNotifier<int?>(null);
  final _landing = ValueNotifier<int?>(null);
  int? _source;
  int _generation = 0;
  bool _touch = false;
  final _contacts = <int, PointerDownEvent>{};
  final _pressedRows = <int, int>{};
  int? _owner;

  Rect? _origin;
  double _startScroll = 0;
  ScrollPosition? _scroll;

  EdgeInsets get _margin => widget.cards
      ? const EdgeInsets.symmetric(horizontal: 16, vertical: 6)
      : const EdgeInsets.symmetric(horizontal: 8, vertical: 2);

  void start(int index) {
    _landing.value = null;
    _source = index;
    _target.value = index;
    final contact =
        _contacts.values
            .where((event) => _pressedRows[event.pointer] == index)
            .firstOrNull ??
        _contacts.values.firstOrNull;
    _owner = contact?.pointer;
    _touch = contact?.kind == PointerDeviceKind.touch;
    if (_touch) AppHaptics.lift();
    if (widget.grid || widget.cards) return;
    final row = _rows.where((r) => r.widget.index == index).firstOrNull;
    if (row == null) return;
    final box = row.context.findRenderObject() as RenderBox;
    _scroll = Scrollable.of(row.context).position;
    _startScroll = _scroll!.pixels;
    _origin =
        box.localToGlobal(Offset.zero, ancestor: context.findRenderObject()) &
        box.size;
    _gap.value = _origin;
    _observe(++_generation);
  }

  void move(int index) {
    if (_source == null || _target.value == index) return;
    _target.value = index;
    if (_touch) AppHaptics.tick();
  }

  // Flutter exposes the final index only at release. Follow the translation
  // of mounted rows as they move past the gap, including during auto-scroll.
  // Observe frames already requested by the list, without a polling ticker.
  void _observe(int generation) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _generation || _source == null) return;
      final source = _source!;
      final origin = _origin!;
      var slot = source;
      var top = origin.top + _startScroll - _scroll!.pixels;
      final host = context.findRenderObject()!;
      for (final row in _rows) {
        final index = row.widget.index;
        if (index == source) continue;
        final box = row.context.findRenderObject() as RenderBox?;
        if (box == null || !box.attached || !box.hasSize) continue;
        RenderObject? item = box;
        while (item != null && item.parent is! RenderSliverMultiBoxAdaptor) {
          item = item.parent;
        }
        if (item is! RenderBox || !item.hasSize) continue;
        final base = item.localToGlobal(Offset.zero, ancestor: host).dy;
        final shifted =
            box.localToGlobal(Offset.zero, ancestor: host).dy - base;
        if (index < slot && shifted > origin.height / 2) {
          slot = index;
          top = base;
        } else if (index > slot && shifted < -origin.height / 2) {
          slot = index;
          top = base + item.size.height - origin.height;
        }
      }
      move(slot);
      _gap.value = Rect.fromLTWH(origin.left, top, origin.width, origin.height);
      _observe(generation);
    });
  }

  void end(int index) {
    if (!mounted) return;
    if (_source != null && _touch) AppHaptics.drop();
    if (widget.grid && _source != null) {
      _landing.value = index;
      final generation = _generation + 1;
      Future.delayed(AppDuration.dismiss, () {
        if (mounted && _generation == generation) _landing.value = null;
      });
    }
    _clear();
  }

  void _clear() {
    if (!mounted) return;
    _generation++;
    _source = null;
    _scroll = null;
    _target.value = null;
    _gap.value = null;
  }

  @override
  void dispose() {
    _gap.dispose();
    _target.dispose();
    _landing.dispose();
    super.dispose();
  }

  Widget item(
    int index,
    Widget child, {
    bool longPress = false,
    bool enabled = true,
  }) {
    return _ReorderPress(
      key: ValueKey(child.key),
      index: index,
      enabled: enabled,
      child: longPress
          ? ReorderableDelayedDragStartListener(
              index: index,
              enabled: enabled,
              child: child,
            )
          : child,
    );
  }

  BoxDecoration _decoration(
    BuildContext context, {
    bool gap = false,
    double lift = 1,
  }) {
    final colors = Theme.of(context).colorScheme;
    return BoxDecoration(
      color: gap
          ? colors.primary.withValues(alpha: .09)
          : colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(
        widget.cards || widget.grid ? AppRadius.lg : AppRadius.md,
      ),
      border: Border.all(
        color: colors.primary.withValues(alpha: gap ? .32 : .7 * lift),
        width: 1.5,
      ),
      boxShadow: gap
          ? null
          : [
              BoxShadow(
                color: colors.shadow.withValues(alpha: .20 * lift),
                blurRadius: 18 * lift,
                offset: Offset(0, 6 * lift),
              ),
            ],
    );
  }

  Widget gridCell(int index, Widget child) => Stack(
    clipBehavior: Clip.none,
    fit: StackFit.expand,
    children: [
      ValueListenableBuilder<int?>(
        valueListenable: _target,
        builder: (context, target, _) => target == index
            ? Padding(
                padding: const EdgeInsets.all(4),
                child: DecoratedBox(
                  decoration: _decoration(context, gap: true),
                ),
              )
            : const SizedBox.shrink(),
      ),
      ValueListenableBuilder<int?>(
        valueListenable: _landing,
        child: _ReorderPress(index: index, child: child),
        builder: (context, landing, tile) => AnimatedScale(
          scale: landing == index && !MediaQuery.disableAnimationsOf(context)
              ? 1.02
              : 1,
          duration: AppDuration.motion(context, AppDuration.dismiss),
          curve: Curves.easeOutBack,
          child: tile,
        ),
      ),
    ],
  );

  Widget proxy(Widget child, int index, Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      child: Material(type: MaterialType.transparency, child: child),
      builder: (context, child) {
        final reduced = MediaQuery.disableAnimationsOf(context);
        final dropping = animation.status == AnimationStatus.reverse;
        final lift = reduced ? 1.0 : Curves.easeOut.transform(animation.value);
        final scale = reduced
            ? 1.0
            : dropping
            ? 1.02 - .02 * Curves.easeOutBack.transform(1 - animation.value)
            : .98 + .04 * lift;
        return Transform.scale(
          scale: scale,
          child: Stack(
            children: [
              Positioned.fill(
                child: Padding(
                  padding: _margin,
                  child: DecoratedBox(
                    decoration: _decoration(context, lift: lift),
                  ),
                ),
              ),
              child!,
              Positioned.fill(
                child: Padding(
                  padding: _margin,
                  child: DecoratedBox(
                    decoration: _decoration(
                      context,
                      lift: lift,
                    ).copyWith(color: Colors.transparent, boxShadow: const []),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (e) {
      if (e.buttons == kPrimaryButton) _contacts[e.pointer] = e;
    },
    onPointerCancel: (e) {
      _contacts.remove(e.pointer);
      _pressedRows.remove(e.pointer);
      if (!widget.cards && !widget.grid && e.pointer == _owner) _clear();
    },
    onPointerUp: (e) {
      _contacts.remove(e.pointer);
      _pressedRows.remove(e.pointer);
      if (e.pointer != _owner || widget.grid) return;
      // A list rebuild can cancel a drag without invoking onReorderEnd.
      if (widget.cards || _source == null) return;
      final generation = _generation;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && generation == _generation) _clear();
      });
    },
    child: Stack(
      fit: StackFit.expand,
      children: [
        if (!widget.grid)
          ValueListenableBuilder<Rect?>(
            valueListenable: _gap,
            builder: (context, rect, _) => rect == null
                ? const SizedBox.shrink()
                : Positioned.fromRect(
                    rect: _margin.deflateRect(rect),
                    child: DecoratedBox(
                      key: const ValueKey('reorder-gap'),
                      decoration: _decoration(context, gap: true),
                    ),
                  ),
          ),
        widget.builder(this),
        ValueListenableBuilder<int?>(
          valueListenable: _target,
          builder: (context, index, _) => index == null
              ? const SizedBox.shrink()
              : const MouseRegion(cursor: SystemMouseCursors.grabbing),
        ),
      ],
    ),
  );
}

class _ReorderPress extends StatefulWidget {
  const _ReorderPress({
    super.key,
    required this.index,
    required this.child,
    this.enabled = true,
  });
  final int index;
  final Widget child;
  final bool enabled;
  @override
  State<_ReorderPress> createState() => _ReorderPressState();
}

class _ReorderPressState extends State<_ReorderPress> {
  AppReorderFeedback? region;
  Offset? down;
  Timer? delay;
  bool pressed = false;

  @override
  void initState() {
    super.initState();
    region = context.findAncestorStateOfType<AppReorderFeedback>();
    region?._rows.add(this);
  }

  void reset() {
    down = null;
    delay?.cancel();
    if (mounted && pressed) setState(() => pressed = false);
  }

  @override
  void dispose() {
    delay?.cancel();
    region?._rows.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || region == null) return widget.child;
    return MouseRegion(
      cursor:
          region!.widget.cards ||
              region!.widget.grid ||
              widget.child is ReorderableDelayedDragStartListener
          ? SystemMouseCursors.grab
          : MouseCursor.defer,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          if (event.buttons != kPrimaryButton) return;
          region!._pressedRows[event.pointer] = widget.index;
          reset();
          down = event.position;
          delay = Timer(const Duration(milliseconds: 90), () {
            if (region?._source == null) setState(() => pressed = true);
          });
        },
        onPointerMove: (event) {
          if (down != null && (event.position - down!).distance > kTouchSlop) {
            reset();
          }
        },
        onPointerUp: (_) => reset(),
        onPointerCancel: (_) => reset(),
        child: AnimatedScale(
          scale:
              pressed &&
                  AppMotion.press &&
                  !MediaQuery.disableAnimationsOf(context)
              ? .98
              : 1,
          duration: AppDuration.motion(context, AppDuration.dismiss),
          child: widget.child,
        ),
      ),
    );
  }
}

class AppReorderHandle extends StatelessWidget {
  const AppReorderHandle({super.key, required this.index});
  final int index;
  @override
  Widget build(BuildContext context) => ReorderableDragStartListener(
    index: index,
    child: MouseRegion(
      cursor: SystemMouseCursors.grab,
      child: SizedBox.square(
        dimension: 44,
        child: Icon(
          PhosphorIconsRegular.dotsSixVertical,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          semanticLabel: 'Reorder'.tl,
        ),
      ),
    ),
  );
}
