part of 'components.dart';

/// Inset the paint, not the hit target. This is also used by Flutter's
/// checkbox, radio and switch tiles through ListTileTheme.
class AppListTileShape extends RoundedRectangleBorder {
  AppListTileShape({this.inset = AppSpacing.sm})
    : super(borderRadius: BorderRadius.circular(AppRadius.md));

  final double inset;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final padding = EdgeInsets.symmetric(horizontal: inset, vertical: 2);
    return super.getOuterPath(
      padding.deflateRect(rect),
      textDirection: textDirection,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AppListTileShape && other.inset == inset && super == other;

  @override
  int get hashCode => Object.hash(super.hashCode, inset);
}

/// Custom rows that need a different layout from Material's ListTile.
class AppListTile extends StatelessWidget {
  const AppListTile({
    super.key,
    required this.child,
    required this.onTap,
    this.inset = AppSpacing.sm,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double inset;

  @override
  Widget build(BuildContext context) => InkWell(
    mouseCursor:
        (context
                    .findAncestorWidgetOfExactType<AppReorderCards>()
                    ?.children
                    .length ??
                0) >
            1
        ? SystemMouseCursors.grab
        : null,
    customBorder: AppListTileShape(inset: inset),
    hoverDuration: AppDuration.motion(context, AppDuration.feedback),
    onTap: onTap,
    child: child,
  );
}

/// Keep the entire row accessible as one switch, even with compact padding.
class AppSwitchTile extends StatelessWidget {
  const AppSwitchTile({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.secondary,
    this.compact = false,
  });

  final Widget title;
  final Widget? subtitle;
  final Widget? secondary;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    title: title,
    subtitle: subtitle,
    secondary: secondary,
    value: value,
    onChanged: onChanged,
    shape: AppListTileShape(inset: compact ? 0 : AppSpacing.sm),
    contentPadding: compact ? const EdgeInsets.symmetric(horizontal: 8) : null,
    dense: compact ? true : null,
    visualDensity: compact ? VisualDensity.standard : null,
  );
}
