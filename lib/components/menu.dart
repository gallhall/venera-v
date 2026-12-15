part of "components.dart";

void showMenuX(BuildContext context, Offset location, List<MenuEntry> entries,
    {String? title}) {
  if (App.isDesktop) {
    Navigator.of(context, rootNavigator: true).push(_MenuRoute(entries, location));
  } else {
    showActionSheet(context, entries, title: title);
  }
}

class _MenuRoute<T> extends PopupRoute<T> {
  final List<MenuEntry> entries;

  final Offset location;

  _MenuRoute(this.entries, this.location);

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => "menu";

  double get entryHeight => 36;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation) {
    final size = MediaQuery.of(context).size;
    final sections = entries.where((e) => e.section != null).length;
    final preferredWidth = sections > 0
        ? 276.0
        : entries.first.icon == null ? 216.0 : 242.0;
    final width = math.min(math.max(0.0, size.width - 20), preferredWidth);
    final left = math.max(10.0, math.min(location.dx, size.width - width - 10));
    final height = 16 + entryHeight * entries.length + sections * 32;
    final top = math.max(10.0, math.min(location.dy, size.height - height - 15));
    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          child: Material(
            color: context.colorScheme.surfaceContainer,
            elevation: 3,
            shadowColor: context.colorScheme.shadow,
            surfaceTintColor: context.colorScheme.surface.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(AppRadius.md),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: width,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: math.max(0, size.height - top - 10)),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final entry in entries) ...[
                        if (entry.section case final String section)
                          _MenuSection(section, compact: true),
                        buildEntry(entry, context),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        )
      ],
    );
  }

  Widget buildEntry(MenuEntry entry, BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.sm),
      onTap: () {
        Navigator.of(context).pop();
        entry.onClick();
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: entryHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              if (entry.icon != null)
                Icon(
                  entry.icon,
                  size: 18,
                  color: entry.color ?? context.colorScheme.onSurface,
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  entry.text,
                  style: ts.s14.copyWith(
                    color: entry.color ?? context.colorScheme.onSurface),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Duration get transitionDuration => const Duration(milliseconds: 200);

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    return FadeTransition(
      opacity: animation.drive(Tween<double>(begin: 0, end: 1)
          .chain(CurveTween(curve: Curves.ease))),
      child: child,
    );
  }
}

class MenuEntry {
  final String text;
  /// A non-interactive heading above the first action in a group.
  final String? section;
  final IconData? icon;
  final Color? color;
  final void Function() onClick;

  MenuEntry({required this.text, this.section, this.icon, this.color, required this.onClick});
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
