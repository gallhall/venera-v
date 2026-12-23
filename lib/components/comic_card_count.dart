part of 'components.dart';

class ComicCardCount extends StatefulWidget {
  const ComicCardCount({
    super.key,
    required this.comic,
    required this.store,
    required this.builder,
  });
  final Comic comic;
  final CardLikes store;
  final Widget Function(String) builder;

  @override
  State<ComicCardCount> createState() => _ComicCardCountState();
}

class _ComicCardCountState extends State<ComicCardCount> {
  Timer? _timer;
  ScrollPosition? _position;
  @override
  void didUpdateWidget(ComicCardCount oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store == widget.store &&
        identical(oldWidget.comic, widget.comic)) {
      return;
    }
    oldWidget.store.remove(oldWidget.comic.id, _changed, _ready);
    _count = widget.store.read(id);
    widget.store.listen(id, _changed);
    _attempts = 0;
    _position?.isScrollingNotifier.removeListener(_schedule);
    if (_missing) _position?.isScrollingNotifier.addListener(_schedule);
    _schedule();
  }

  bool _current = true;
  int? _count;
  int _attempts = 0;
  String get id => widget.comic.id;
  bool get _missing => widget.comic.description.isEmpty && _count == null;

  @override
  void initState() {
    super.initState();
    _count = widget.store.read(id);
    widget.store.listen(id, _changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _position?.isScrollingNotifier.removeListener(_schedule);
    _position = Scrollable.maybeOf(context)?.position;
    _current = ModalRoute.isCurrentOf(context) ?? true;
    if (_missing) {
      _position?.isScrollingNotifier.addListener(_schedule);
      _schedule();
    }
  }

  bool _ready() {
    if (!mounted ||
        !_current ||
        !_missing ||
        _position?.isScrollingNotifier.value == true) {
      return false;
    }
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return true;
    final bounds = MatrixUtils.transformRect(
      box.getTransformTo(viewport),
      box.paintBounds,
    );
    return bounds.overlaps(viewport.paintBounds);
  }

  void _schedule() {
    _timer?.cancel();
    if (!_current ||
        !_missing ||
        _position?.isScrollingNotifier.value == true ||
        _attempts >= 2) {
      return;
    }
    _timer = Timer(Duration(milliseconds: _attempts == 0 ? 120 : 1200), () {
      if (_ready()) widget.store.request(id, _ready);
    });
  }

  void _changed() {
    if (!mounted) return;
    _count = widget.store.read(id);
    if (!_missing) {
      _position?.isScrollingNotifier.removeListener(_schedule);
    } else {
      _attempts++;
      _schedule();
    }
    setState(() {});
  }

  @override
  void dispose() {
    _timer?.cancel();
    _position?.isScrollingNotifier.removeListener(_schedule);
    widget.store.remove(id, _changed, _ready);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = _count;
    return widget.builder(
      count != null
          ? '$count likes'
          : _missing
          ? (_attempts >= 2 ? '—' : '…')
          : widget.comic.description,
    );
  }
}
