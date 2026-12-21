part of 'components.dart';

/// Keep the range anchor tied to an item across filtering or reordering.
class AppSelection<T> {
  static bool get modifier =>
      HardwareKeyboard.instance.isControlPressed ||
      HardwareKeyboard.instance.isMetaPressed ||
      HardwareKeyboard.instance.isShiftPressed;
  T? _anchor;
  static Map<T, bool> all<T>(Iterable<T> items) => {
    for (final item in items) item: true,
  };
  static Map<T, bool> inverse<T>(Iterable<T> items, Map<T, bool> selected) => {
    for (final item in items)
      if (!selected.containsKey(item)) item: true,
  };
  bool toggle(
    Map<T, bool> selected,
    List<T> visible,
    T item, {
    bool invertRange = false,
  }) {
    final anchor = _anchor;
    final from = anchor != null && selected.isNotEmpty
        ? visible.indexOf(anchor)
        : -1;
    final to = visible.indexOf(item);
    if ((invertRange || HardwareKeyboard.instance.isShiftPressed) &&
        from >= 0 &&
        to >= 0) {
      for (int i = math.min(from, to); i <= math.max(from, to); i++) {
        if (invertRange && i == from) continue;
        if (!invertRange || selected.remove(visible[i]) == null) {
          selected[visible[i]] = true;
        }
      }
    } else if (selected.remove(item) == null) {
      selected[item] = true;
    }
    _anchor = selected.isEmpty ? null : item;
    return selected.isNotEmpty;
  }
}

class AppSelectionScope extends StatefulWidget {
  const AppSelectionScope({
    super.key,
    required this.active,
    required this.selectAll,
    required this.canPop,
    required this.onPopInvokedWithResult,
    required this.child,
  });
  final bool active, canPop;
  final VoidCallback selectAll;
  final void Function(bool, Object?) onPopInvokedWithResult;
  final Widget child;
  @override
  State<AppSelectionScope> createState() => _AppSelectionScopeState();
}

class _AppSelectionScopeState extends State<AppSelectionScope> {
  final focus = FocusNode();
  @override
  void didUpdateWidget(AppSelectionScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active && !focus.hasFocus) {
      focus.requestFocus();
    }
  }

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: widget.canPop,
    onPopInvokedWithResult: widget.onPopInvokedWithResult,
    child: Focus(
      focusNode: focus,
      skipTraversal: true,
      onKeyEvent: (_, event) {
        if (!widget.active ||
            event is! KeyDownEvent ||
            ModalRoute.of(context)?.isCurrent == false) {
          return KeyEventResult.ignored;
        }
        if (FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<EditableText>() !=
            null) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          widget.onPopInvokedWithResult(false, null);
        } else if (event.logicalKey == LogicalKeyboardKey.keyA &&
            (HardwareKeyboard.instance.isControlPressed ||
                HardwareKeyboard.instance.isMetaPressed)) {
          widget.selectAll();
        } else {
          return KeyEventResult.ignored;
        }
        return KeyEventResult.handled;
      },
      child: widget.child,
    ),
  );
}
