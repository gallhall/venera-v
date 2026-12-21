part of 'components.dart';

/// A regular vertical grid. Hit testing uses the original slots even as tiles
/// shift. The gesture lives above the lazy viewport so scrolling a source tile
/// off screen does not discard the active gesture.
class AppReorderGrid extends StatefulWidget {
  const AppReorderGrid({
    super.key,
    required this.feedback,
    required this.delegate,
    required this.children,
    required this.onMove,
  });
  final AppReorderFeedback feedback;
  final SliverGridDelegate delegate;
  final List<Widget> children;

  /// Both indices refer to the final grid slots.
  final void Function(int from, int to) onMove;
  @override
  State<AppReorderGrid> createState() => _AppReorderGridState();
}

class _AppReorderGridState extends State<AppReorderGrid> {
  final _scroll = ScrollController();
  final _viewport = GlobalKey();
  SliverGridRegularTileLayout? _layout;
  int? _from;
  int _to = 0;
  Offset _finger = Offset.zero, _anchor = Offset.zero;
  EdgeDraggingAutoScroller? _auto;

  Offset _origin(int index) {
    final geometry = _layout!.getGeometryForChildIndex(index);
    return Offset(geometry.crossAxisOffset, geometry.scrollOffset);
  }

  int? _slot(Offset point, {bool clamp = false}) {
    final g = _layout;
    if (g == null ||
        g.crossAxisStride <= 0 ||
        g.mainAxisStride <= 0 ||
        !_scroll.hasClients ||
        widget.children.isEmpty) {
      return null;
    }
    var column = (point.dx / g.crossAxisStride).floor().clamp(
      0,
      g.crossAxisCount - 1,
    );
    if (g.reverseCrossAxis) column = g.crossAxisCount - 1 - column;
    final row = ((point.dy + _scroll.offset) / g.mainAxisStride).floor();
    final index = row * g.crossAxisCount + column;
    if (!clamp && (index < 0 || index >= widget.children.length)) return null;
    return index.clamp(0, widget.children.length - 1);
  }

  void _start(LongPressStartDetails details) {
    final index = _slot(details.localPosition);
    if (index == null || _from != null) return;
    final viewport = _viewport.currentContext;
    if (viewport == null) return;
    _finger = details.localPosition;
    _anchor = _finger + Offset(0, _scroll.offset) - _origin(index);
    _from = _to = index;
    widget.feedback.start(index);
    _auto = EdgeDraggingAutoScroller(
      Scrollable.of(viewport),
      velocityScalar: 24,
    );
    _scroll.addListener(_update);
    setState(() {});
  }

  void _update() {
    if (_from == null || !mounted) return;
    final next = _slot(_finger, clamp: true);
    if (next == null) return;
    if (_to != next) widget.feedback.move(next);
    setState(() => _to = next);
  }

  void _move(LongPressMoveUpdateDetails details) {
    if (_from == null) return;
    _finger = details.localPosition;
    _update();
    _auto?.startAutoScrollIfNecessary(
      Rect.fromCenter(center: details.globalPosition, width: 1, height: 80),
    );
  }

  void _stop() {
    _auto?.stopAutoScroll();
    _auto = null;
    _scroll.removeListener(_update);
    _from = null;
  }

  void _finish(LongPressEndDetails details) {
    final from = _from;
    if (from == null) return;
    final to = _slot(details.localPosition, clamp: true) ?? _to;
    _stop();
    widget.feedback.end(to);
    setState(() {});
    if (from != to) widget.onMove(from, to);
  }

  void _cancel() {
    if (_from == null) return;
    _stop();
    widget.feedback._clear();
    setState(() {});
  }

  @override
  void didUpdateWidget(AppReorderGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_from != null &&
        !listEquals(
          oldWidget.children.map((c) => c.key).toList(),
          widget.children.map((c) => c.key).toList(),
        )) {
      _stop();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _from == null) widget.feedback._clear();
      });
    }
  }

  @override
  void dispose() {
    _stop();
    _scroll.dispose();
    super.dispose();
  }

  Widget _tile(BuildContext context, int index) {
    final from = _from;
    final destination = from == null
        ? index
        : index > from && index <= _to
        ? index - 1
        : index < from && index >= _to
        ? index + 1
        : index;
    final offset = _origin(destination) - _origin(index);
    return widget.feedback.gridCell(
      index,
      TweenAnimationBuilder<Offset>(
        tween: Tween(begin: Offset.zero, end: offset),
        duration: from == null
            ? Duration.zero
            : AppDuration.motion(context, AppDuration.standard),
        curve: AppCurves.layout,
        builder: (_, delta, child) =>
            Transform.translate(offset: delta, child: child),
        child: from == index ? const SizedBox.shrink() : widget.children[index],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final from = _from;
    final layout = _layout;
    final pos = _finger - _anchor;
    return Listener(
      onPointerCancel: (e) {
        if (widget.feedback._owner == e.pointer) _cancel();
      },
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          LongPressGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                () => LongPressGestureRecognizer(
                  duration: App.isDesktop
                      ? const Duration(milliseconds: 100)
                      : kLongPressTimeout,
                ),
                (gesture) => gesture
                  ..onLongPressStart = _start
                  ..onLongPressMoveUpdate = _move
                  ..onLongPressEnd = _finish
                  ..onLongPressCancel = _cancel,
              ),
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomScrollView(
              controller: _scroll,
              slivers: [
                SliverLayoutBuilder(
                  key: _viewport,
                  builder: (context, constraints) {
                    _layout =
                        widget.delegate.getLayout(constraints)
                            as SliverGridRegularTileLayout;
                    return SliverGrid.builder(
                      gridDelegate: widget.delegate,
                      itemCount: widget.children.length,
                      itemBuilder: _tile,
                    );
                  },
                ),
              ],
            ),
            if (from != null && layout != null)
              Positioned(
                left: pos.dx,
                top: pos.dy,
                width: layout.childCrossAxisExtent,
                height: layout.childMainAxisExtent,
                child: IgnorePointer(
                  child: widget.feedback.proxy(
                    widget.children[from],
                    from,
                    const AlwaysStoppedAnimation(1.0),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
