part of "components.dart";

void showMenuX(
  BuildContext context,
  Offset location,
  List<MenuEntry> entries, {
  String? title,
}) {
  if (entries.isEmpty) return;
  if (App.isDesktop) {
    Navigator.of(context, rootNavigator: true).push(
      _MenuRoute(
        List.of(entries),
        location,
        AppDuration.motion(context, AppDuration.fast),
      ),
    );
  } else {
    showActionSheet(context, entries, title: title);
  }
}

class _MenuRoute<T> extends PopupRoute<T> {
  final List<MenuEntry> entries;

  final Offset location;

  _MenuRoute(this.entries, this.location, this.transitionDuration);

  @override
  final Duration transitionDuration;

  @override
  Duration get reverseTransitionDuration => transitionDuration == Duration.zero
      ? Duration.zero
      : AppDuration.dismiss;

  late final _nodes = List.generate(entries.length, (_) => FocusNode());

  @override
  void dispose() {
    for (final node in _nodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _focus(int index) {
    final node = _nodes[index % entries.length];
    node.requestFocus();
    final context = node.context;
    if (context != null) {
      Scrollable.ensureVisible(context, alignment: 0.5);
    }
  }

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => "menu";

  double get entryHeight => 36;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final sections = entries.any((e) => e.section != null);
    final preferredWidth = sections
        ? 276.0
        : entries.any((e) => e.icon != null)
        ? 242.0
        : 216.0;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final menu = Material(
      color: context.colorScheme.surfaceContainerLow,
      elevation: 2,
      shadowColor: context.colorScheme.shadow.withValues(alpha: 0.12),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(color: context.colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: preferredWidth * scale.clamp(1.0, 1.5),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, entry) in entries.indexed) ...[
                if (entry.section case final String section)
                  _MenuSection(section, compact: true),
                buildEntry(entry, index, context),
              ],
            ],
          ),
        ),
      ),
    );
    final size = MediaQuery.sizeOf(context);
    final popup = CustomSingleChildLayout(
      delegate: _MenuPosition(location),
      child: transitionDuration == Duration.zero
          ? menu
          : ScaleTransition(
              scale: animation.drive(
                Tween(
                  begin: 0.96,
                  end: 1.0,
                ).chain(CurveTween(curve: AppCurves.menuScale)),
              ),
              alignment: Alignment(
                location.dx > size.width / 2 ? 1 : -1,
                location.dy > size.height / 2 ? 1 : -1,
              ),
              child: menu,
            ),
    );
    // Pointer-opened menus should not look as if an action was selected.
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (!node.hasPrimaryFocus || event is KeyUpEvent) {
          return KeyEventResult.ignored;
        }
        final index = switch (event.logicalKey) {
          LogicalKeyboardKey.arrowDown || LogicalKeyboardKey.home => 0,
          LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.end => entries.length - 1,
          _ => null,
        };
        if (index == null) return KeyEventResult.ignored;
        _focus(index);
        return KeyEventResult.handled;
      },
      child: popup,
    );
  }

  Widget buildEntry(MenuEntry entry, int index, BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _focus(index + 1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _focus(index - 1),
        const SingleActivator(LogicalKeyboardKey.home): () => _focus(0),
        const SingleActivator(LogicalKeyboardKey.end): () =>
            _focus(entries.length - 1),
      },
      child: InkWell(
        focusNode: _nodes[index],
        focusColor: context.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        onTap: () {
          if (!isCurrent) return;
          Navigator.of(context).pop();
          entry.onClick();
        },
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: entryHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                if (entry.icon != null) ...[
                  Icon(
                    entry.icon,
                    size: 18,
                    color: entry.color ?? context.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: AppSpacing.md),
                ],
                Expanded(
                  child: Text(
                    entry.text,
                    style: ts.s14.copyWith(
                      color: entry.color ?? context.colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (transitionDuration == Duration.zero) return child;
    return FadeTransition(
      opacity: animation.drive(
        Tween<double>(begin: 0, end: 1).chain(CurveTween(curve: AppCurves.fade)),
      ),
      child: child,
    );
  }
}

/// Position after text has wrapped so the last action stays in the window.
class _MenuPosition extends SingleChildLayoutDelegate {
  const _MenuPosition(this.anchor);

  final Offset anchor;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen().deflate(const EdgeInsets.all(AppSpacing.sm));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    double fit(double desired, double available) {
      final inset = math.min(AppSpacing.sm, available / 2);
      return desired.clamp(inset, available - inset);
    }

    return Offset(
      fit(anchor.dx, size.width - childSize.width),
      fit(anchor.dy, size.height - childSize.height),
    );
  }

  @override
  bool shouldRelayout(_MenuPosition oldDelegate) =>
      anchor != oldDelegate.anchor;
}

class MenuEntry {
  final String text;

  /// A non-interactive heading above the first action in a group.
  final String? section;
  final IconData? icon;
  final Color? color;
  final bool isDelete;
  final void Function() onClick;

  MenuEntry.delete(BuildContext context, {
    bool requiresConfirmation = false,
    String? label,
    required VoidCallback onClick,
  }) : this(
    isDelete: true,
    text: label ?? 'Delete'.tl,
    icon: PhosphorIconsRegular.trash,
    color: requiresConfirmation ? null : Theme.of(context).colorScheme.error,
    onClick: onClick,
  );

  MenuEntry({
    required this.text,
    this.section,
    this.isDelete = false,
    this.icon,
    this.color,
    required this.onClick,
  });
}

class _MenuSection extends StatelessWidget {
  const _MenuSection(this.text, {this.compact = false});

  final String text;
  final bool compact;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 24, vertical: 8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: context.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}
