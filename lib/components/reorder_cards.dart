part of 'components.dart';

/// Short stacks of variable-height cards. Unlike a lazy list, all card
/// boundaries are available even when a pointer jumps several slots at once.
class AppReorderCards extends StatefulWidget {
  const AppReorderCards({
    super.key,
    required this.feedback,
    required this.children,
    required this.onReorder,
  });

  final AppReorderFeedback feedback;
  final List<Widget> children;
  final ReorderCallback onReorder;

  @override
  State<AppReorderCards> createState() => _AppReorderCardsState();
}

class _AppReorderCardsState extends State<AppReorderCards>
    with SingleTickerProviderStateMixin {
  final _keys = <Key, GlobalKey>{};
  late final AnimationController _lift;

  @override
  void initState() {
    super.initState();
    _lift = AnimationController(vsync: this);
  }

  late List<Rect> _bounds;
  late Offset _pointer;
  late double _anchor;
  int? _source;
  int? _owner;
  final _pointers = <int, int>{};
  Size? _initialSize;
  void _checkSize() {
    if (_source == null || _dropping) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    if (box.size != _initialSize ||
        widget.children.indexed.any((entry) {
          final row =
              _key(entry.$2).currentContext?.findRenderObject() as RenderBox?;
          return row == null ||
              !row.hasSize ||
              row.size != _bounds[entry.$1].size;
        })) {
      setState(_cancel);
      widget.feedback._clear();
    }
  }

  int _slot = 0;
  double _top = 0;
  bool _dropping = false;
  ScrollPosition? _scroll;
  EdgeDraggingAutoScroller? _auto;

  GlobalKey _key(Widget child) =>
      _keys.putIfAbsent(child.key!, () => GlobalKey());

  double get _destination {
    final source = _source!;
    return _slot <= source
        ? _bounds[_slot].top
        : _bounds[_slot].bottom - _bounds[source].height;
  }

  void _start(int index, LongPressStartDetails details) {
    if (_source != null) return;
    final host = context.findRenderObject()! as RenderBox;
    _owner = _pointers[index];
    _initialSize = host.size;
    _bounds = [
      for (final child in widget.children)
        _rect(
          _key(child).currentContext!.findRenderObject()! as RenderBox,
          host,
        ),
    ];
    _pointer = details.globalPosition;
    _top = _bounds[index].top;
    final scrollable = Scrollable.of(context);
    _scroll = scrollable.position..addListener(_update);
    _anchor = _pointer.dy + _scroll!.pixels - _top;
    _auto = EdgeDraggingAutoScroller(
      scrollable,
      velocityScalar: 32,
      onScrollViewScrolled: _scrollAtEdge,
    );
    _lift.duration = AppDuration.motion(context, AppDuration.standard);
    _lift.forward(from: 0);
    widget.feedback.start(index);
    setState(() {
      _source = _slot = index;
    });
  }

  Rect _rect(RenderBox box, RenderBox host) =>
      box.localToGlobal(Offset.zero, ancestor: host) & box.size;

  void _move(LongPressMoveUpdateDetails details) {
    if (_source == null || _dropping) return;
    _pointer = details.globalPosition;
    _update();
    _scrollAtEdge();
  }

  void _scrollAtEdge() {
    if (!mounted || _auto == null) return;
    _auto!.startAutoScrollIfNecessary(
      Rect.fromCenter(
        center: _pointer,
        width: 1,
        height: math.min(88, _scroll!.viewportDimension),
      ),
    );
  }

  void _update() {
    final index = _source;
    if (!mounted || index == null || _dropping) return;
    final top = _pointer.dy + _scroll!.pixels - _anchor;
    final bottom = top + _bounds[index].height;
    // Compare the leading edge against the original geometry. Never let the
    // dragged card or another row's transition overwrite the chosen slot.
    var slot = index;
    while (slot > 0 && top < _bounds[slot - 1].center.dy) {
      slot--;
    }
    if (slot == index) {
      while (slot + 1 < _bounds.length &&
          bottom > _bounds[slot + 1].center.dy) {
        slot++;
      }
    }
    widget.feedback.move(slot);
    setState(() {
      _slot = slot;
      _top = top;
    });
  }

  void _stopScrolling() {
    _auto?.stopAutoScroll();
    _scroll?.removeListener(_update);
    _scroll = null;
    _auto = null;
  }

  void _drop(LongPressEndDetails details) {
    final from = _source;
    if (from == null || _dropping) return;
    _pointer = details.globalPosition;
    _update();
    _stopScrolling();
    final to = _slot;
    widget.feedback.end(to);
    setState(() => _dropping = true);
    _lift.reverse(from: 1).then((_) {
      if (!mounted || _source == null) return;
      setState(() {
        _dropping = false;
        _source = null;
      });
      if (from != to) widget.onReorder(from, to > from ? to + 1 : to);
    });
  }

  void _cancel() {
    _stopScrolling();
    _lift.stop();
    _source = null;
    _dropping = false;
  }

  @override
  void didUpdateWidget(AppReorderCards oldWidget) {
    super.didUpdateWidget(oldWidget);
    final keys = widget.children.map((e) => e.key).toList();
    if (!listEquals(keys, oldWidget.children.map((e) => e.key).toList())) {
      _keys.removeWhere((key, _) => !keys.contains(key));
      if (_source != null) {
        _cancel();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _source == null) widget.feedback._clear();
        });
      }
    }
  }

  @override
  void dispose() {
    _stopScrolling();
    _lift.dispose();
    super.dispose();
  }

  Widget _card(int index) {
    final card = widget.children[index];
    return SizeChangedLayoutNotifier(key: _key(card), child: card);
  }

  Widget _row(int index) {
    final source = _source;
    final active = index == source;
    final enabled = widget.children.length > 1;
    var shift = 0.0;
    if (source != null) {
      if (index < source && index >= _slot) shift = _bounds[source].height;
      if (index > source && index <= _slot) shift = -_bounds[source].height;
    }
    return TweenAnimationBuilder<double>(
      key: ValueKey(widget.children[index].key),
      tween: Tween(end: shift),
      duration: source == null
          ? Duration.zero
          : AppDuration.motion(context, AppDuration.standard),
      curve: AppCurves.layout,
      builder: (context, y, child) =>
          Transform.translate(offset: Offset(0, y), child: child),
      child: Semantics(
        customSemanticsActions: {
          if (index > 0)
            CustomSemanticsAction(
              label: WidgetsLocalizations.of(context).reorderItemToStart,
            ): () =>
                widget.onReorder(index, 0),
          if (index < widget.children.length - 1)
            CustomSemanticsAction(
              label: WidgetsLocalizations.of(context).reorderItemToEnd,
            ): () =>
                widget.onReorder(index, widget.children.length),
          if (index > 0)
            CustomSemanticsAction(
              label: WidgetsLocalizations.of(context).reorderItemUp,
            ): () =>
                widget.onReorder(index, index - 1),
          if (index < widget.children.length - 1)
            CustomSemanticsAction(
              label: WidgetsLocalizations.of(context).reorderItemDown,
            ): () =>
                widget.onReorder(index, index + 2),
        },
        child: Listener(
          onPointerDown: (event) =>
              _pointers.putIfAbsent(index, () => event.pointer),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onLongPressStart: enabled
                ? (details) => _start(index, details)
                : null,
            onLongPressMoveUpdate: enabled
                ? (details) {
                    if (_source == index) _move(details);
                  }
                : null,
            onLongPressEnd: enabled
                ? (details) {
                    if (_source == index) _drop(details);
                  }
                : null,
            child: _ReorderPress(
              index: index,
              enabled: enabled,
              child: active
                  ? SizedBox(height: _bounds[index].height)
                  : _card(index),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final source = _source;
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        if (_source != null && !_dropping) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _checkSize();
          });
        }
        return false;
      },
      child: Listener(
        onPointerUp: (e) {
          _pointers.removeWhere((_, v) => v == e.pointer);
          if (_owner == e.pointer) _owner = null;
        },
        onPointerCancel: (e) {
          _pointers.removeWhere((_, v) => v == e.pointer);
          if (e.pointer != _owner) return;
          _owner = null;
          if (_source != null && !_dropping) {
            setState(_cancel);
            widget.feedback._clear();
          }
        },
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (source != null)
              Positioned(
                left: 0,
                right: 0,
                top: _destination,
                height: _bounds[source].height,
                child: Padding(
                  padding: widget.feedback._margin,
                  child: DecoratedBox(
                    key: const ValueKey('reorder-gap'),
                    decoration: widget.feedback._decoration(context, gap: true),
                  ),
                ),
              ),
            Column(
              key: const ValueKey('card-column'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < widget.children.length; i++) _row(i),
              ],
            ),
            if (source != null)
              AnimatedBuilder(
                animation: _lift,
                builder: (context, child) => Positioned(
                  left: 0,
                  right: 0,
                  top: _dropping
                      ? ui.lerpDouble(
                          _destination,
                          _top,
                          Curves.easeOut.transform(_lift.value),
                        )
                      : _top,
                  height: _bounds[source].height,
                  child: child!,
                ),
                child: widget.feedback.proxy(
                  SizedBox(width: _bounds[source].width, child: _card(source)),
                  source,
                  _lift,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
