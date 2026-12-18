part of 'components.dart';

class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.highlighted = false,
    this.margin = const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    this.padding,
  }) : _sliver = false;

  /// The same card surface around lazy sliver content.
  const AppCard.sliver({
    super.key,
    required this.child,
    this.highlighted = false,
    this.margin = const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    this.padding = const EdgeInsets.all(8),
  }) : _sliver = true,
       onTap = null,
       onLongPress = null;

  final bool _sliver;
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool highlighted;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final radiusScale =
        radiusScaleOf(appdata.settings['uiCornerRadius'] as String?);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.lg * radiusScale),
      side: BorderSide(
        color: highlighted
            ? colors.primary
            : MediaQuery.highContrastOf(context)
                ? colors.outline
                : colors.outlineVariant.withValues(alpha: 0.55),
        width: highlighted ? 1.5 : 1,
      ),
    );
    if (_sliver) {
      return SliverPadding(
        padding: margin,
        sliver: DecoratedSliver(
          decoration: ShapeDecoration(
            color: colors.surfaceContainerLow,
            shape: shape,
          ),
          sliver: SliverPadding(
            padding: padding ?? EdgeInsets.zero,
            sliver: child,
          ),
        ),
      );
    }
    Widget content = padding == null
        ? child
        : Padding(padding: padding!, child: child);
    if (onTap != null || onLongPress != null) {
      content = InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        mouseCursor: SystemMouseCursors.click,
        child: content,
      );
    }
    return Card(
      elevation: 0,
      color: colors.surfaceContainerLow,
      margin: margin,
      clipBehavior: Clip.antiAlias,
      shape: shape,
      child: content,
    );
  }
}

class AppAccountTile extends StatelessWidget {
  const AppAccountTile({
    super.key,
    required this.title,
    required this.status,
    required this.actionLabel,
    required this.onAction,
  });

  final String title;
  final String status;
  final String actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(title),
    subtitle: Text(status),
    trailing: FilledButton.tonal(
      onPressed: onAction,
      child: Text(actionLabel),
    ).minimumHeight(32),
  );
}

class AppBadge extends StatelessWidget {
  const AppBadge(
    this.text, {
    super.key,
    this.highlighted = false,
    this.backgroundColor,
    this.foregroundColor,
  });

  final String text;
  final bool highlighted;
  final Color? backgroundColor;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final background = highlighted
        ? colors.primaryContainer
        : colors.surfaceContainerHigh;
    final foreground = highlighted
        ? colors.onPrimaryContainer
        : colors.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: backgroundColor ?? background,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Text(
        text,
        style: ts.s12.copyWith(color: foregroundColor ?? foreground),
      ),
    );
  }
}

/// A single-choice filter shared by source pickers and category lists.
class AppChoiceChip extends StatelessWidget {
  const AppChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      side: BorderSide.none,
      backgroundColor: colors.surfaceContainer,
      selectedColor: colors.primaryContainer,
      labelStyle: ts.s14.copyWith(
        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        color: selected ? colors.onPrimaryContainer : colors.onSurfaceVariant,
      ),
      onSelected: onSelected,
    );
  }
}

/// Wrapping labels keep their own actions, including context menus.
class AppTag extends StatelessWidget {
  const AppTag({
    super.key,
    required this.label,
    this.highlighted = false,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTapDown,
    this.onSecondaryTapUp,
  });

  final String label;
  final bool highlighted;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final GestureTapDownCallback? onSecondaryTapDown;
  final GestureTapUpCallback? onSecondaryTapUp;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final radius = BorderRadius.circular(AppRadius.sm);
    final text = Text(
      label,
      style: ts.s14.copyWith(
        color: highlighted ? colors.onPrimaryContainer : colors.onSurface,
        fontWeight: highlighted ? FontWeight.w600 : FontWeight.w400,
      ),
    );
    if (onTap == null) return text;
    return Material(
      color: highlighted ? colors.primaryContainer : colors.surfaceContainer,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        onLongPress: onLongPress,
        onSecondaryTapDown: onSecondaryTapDown,
        onSecondaryTapUp: onSecondaryTapUp,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: text,
        ),
      ),
    );
  }
}

class AppIconBox extends StatelessWidget {
  const AppIconBox(
    this.icon, {
    super.key,
    this.size = 44,
    this.color,
    this.iconColor,
  });

  final IconData icon;
  final double size;
  final Color? color;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final foreground =
        iconColor ??
        (color == null
            ? colors.onSecondaryContainer
            : ThemeData.estimateBrightnessForColor(color!) == Brightness.dark
            ? Colors.white
            : Colors.black);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color ?? colors.secondaryContainer,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Icon(icon, color: foreground),
    );
  }
}

class CollapsibleBody extends StatefulWidget {
  const CollapsibleBody({
    super.key,
    required this.expanded,
    required this.builder,
  });

  final bool expanded;
  final WidgetBuilder builder;

  @override
  State<CollapsibleBody> createState() => _CollapsibleBodyState();
}

class _CollapsibleBodyState extends State<CollapsibleBody>
    with SingleTickerProviderStateMixin {
  late final controller =
      AnimationController(
        vsync: this,
        duration: AppDuration.standard,
        value: widget.expanded ? 1 : 0,
      )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed) {
          setState(() {});
        }
      });
  late final animation = CurvedAnimation(
    parent: controller,
    curve: AppCurves.expand,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && controller.isAnimating) {
      controller.value = widget.expanded ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(covariant CollapsibleBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.expanded != oldWidget.expanded) {
      controller.duration = AppDuration.motion(context, AppDuration.standard);
      if (widget.expanded) {
        controller.forward();
      } else {
        controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    animation.dispose();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizeTransition(
      sizeFactor: animation,
      axisAlignment: -1,
      child: FadeTransition(
        opacity: animation,
        child: !widget.expanded && controller.isDismissed
            ? const SizedBox.shrink()
            : widget.builder(context),
      ),
    );
  }
}

Future<T?> showOptionsSheet<T>(
  BuildContext context, {
  String? title,
  required Map<T, String> options,
  T? selected,
  // Each icon may be IconData or a custom Widget.
  Map<T, Object>? icons,
  Widget? content,
  bool forceBottomSheet = false,
  Rect? anchor,
}) {
  final colors = context.colorScheme;
  final screen = MediaQuery.sizeOf(context);
  final searchable = content == null && options.length >= _pickerSearchThreshold;

  Widget buildContent(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: screen.height * 0.7),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: Text(
                  title,
                  style: ts.s18.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            Flexible(
              child: content ??
                  _PickerOptions<T>(
                    options: options, selected: selected, icons: icons),
            ),
          ],
        ),
      ),
    );
  }

  if (anchor != null && screen.width >= 600 && !forceBottomSheet) {
    return showDialog<T>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: .12),
      animationStyle: AppMotion.dialogStyle(context),
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: CustomSingleChildLayout(
          delegate: _PickerPlacement(anchor),
          child: Material(
            elevation: 6,
            shadowColor: colors.shadow.withValues(alpha: .3),
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.only(top: 18, bottom: 10),
              child: buildContent(context),
            ),
          ),
        ),
      ),
    );
  }
  if (screen.width < 600 || forceBottomSheet) {
    return showModalBottomSheet<T>(
      context: context,
      sheetAnimationStyle: AppMotion.sheetStyle(context),
      useRootNavigator: true,
      showDragHandle: true,
      isScrollControlled: true,
      elevation: 0,
      backgroundColor: colors.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: searchable ? MediaQuery.viewInsetsOf(context).bottom : 0),
        child: buildContent(context),
      ),
    );
  }
  return showDialog<T>(
    context: context,
    animationStyle: AppMotion.dialogStyle(context),
    builder: (context) => ContentDialog(
      title: title,
      content: SizedBox(
        // Lazy search results cannot supply ContentDialog's intrinsic dimensions.
        width: searchable ? 400 : null,
        height: searchable ? (MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).vertical - 140).clamp(140.0, 520.0) : null,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: screen.height * 0.7),
          child: content ?? _PickerOptions<T>(
            options: options, selected: selected, icons: icons),
        ),
      ),
    ),
  );
}

/// Opens a bottom-aligned form with room for the keyboard and outside dismissal.
Future<T?> showFormSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) => showModalBottomSheet<T>(
  context: context,
  sheetAnimationStyle: AppMotion.sheetStyle(context),
  isScrollControlled: true,
  useSafeArea: true,
  enableDrag: false,
  constraints: const BoxConstraints(maxWidth: 800),
  builder: builder,
);

/// Actions always use a bottom sheet on mobile, including tablets.
Future<void> showActionSheet(
  BuildContext context,
  List<MenuEntry> entries, {
  String? title,
}) async {
  final colors = context.colorScheme;
  MenuEntry? chosen;
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    sheetAnimationStyle: AppMotion.sheetStyle(context),
    isScrollControlled: true,
    elevation: 0,
    backgroundColor: colors.surfaceContainerLow,
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * 0.6,
    ),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
    ),
    builder: (context) => SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.6,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ts.s16.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
              ),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final entry in entries) ...[
                      if (entry.section case final String section)
                        _MenuSection(section),
                      InkWell(
                        onTap: () {
                          if (chosen != null) {
                            return;
                          }
                          chosen = entry;
                          Navigator.of(context).pop();
                        },
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24, vertical: 12),
                            child: Row(
                              children: [
                                if (entry.icon != null) ...[
                                  Icon(
                                    entry.icon,
                                    size: 22,
                                    color: entry.color ?? colors.onSurface,
                                  ),
                                  const SizedBox(width: 16),
                                ],
                                Expanded(
                                  child: Text(
                                    entry.text,
                                    style: ts.s16.copyWith(
                                      color: entry.color ?? colors.onSurface),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  // The sheet has popped before an action can push another route.
  if (chosen != null) {
    await Future<void>.microtask(chosen!.onClick);
  }
}

const _pickerSearchThreshold = 12;

/// Player options use a side panel even on narrow landscape screens.
Future<T?> showSidePicker<T>(
  BuildContext context, {
  required String title,
  required Map<T, String> options,
  T? selected,
  // Each icon may be IconData or a custom Widget.
  Map<T, Object>? icons,
  Widget? content,
}) {
  return showSidePanel<T>(context, title: title,
    avoidKeyboard: content == null && options.length >= _pickerSearchThreshold,
    builder: (context) => content ?? _PickerOptions<T>(
      options: options, selected: selected, icons: icons));
}

/// A titled bottom sheet on portrait phones, a right-side panel otherwise.
Future<T?> showSidePanel<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
  double? heightFactor,
  bool showCloseButton = false,
  bool avoidKeyboard = false,
  // Header buttons, placed before the close button.
  List<Widget>? actions,
}) {
  final media = MediaQuery.of(context);
  final portraitPhone = media.size.width < 600 &&
      media.orientation == Orientation.portrait;
  Widget header(BuildContext context) => Padding(
    padding: portraitPhone
        ? const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.sm)
        : const EdgeInsets.fromLTRB(
            AppSpacing.xl, AppSpacing.xl, AppSpacing.xl, AppSpacing.sm),
    child: Row(children: [
      Expanded(child: Text(title, style: ts.s18)),
      ...?actions,
      if (showCloseButton)
        IconButton(tooltip: 'Close'.tl, icon: const Icon(PhosphorIconsRegular.x),
          onPressed: () => Navigator.pop(context)),
    ]),
  );
  if (portraitPhone) {
    return showModalBottomSheet<T>(
      context: context,
      sheetAnimationStyle: AppMotion.sheetStyle(context),
      useRootNavigator: true,
      showDragHandle: true,
      isScrollControlled: true,
      elevation: 0,
      backgroundColor: context.colorScheme.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: avoidKeyboard ? MediaQuery.viewInsetsOf(context).bottom : 0),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: media.size.height * (heightFactor ?? 0.7)),
          child: SizedBox(
            height: heightFactor == null ? null : media.size.height * heightFactor,
            child: SafeArea(top: false,
              child: Column(mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [header(context), Flexible(child: Builder(builder: builder))]),
            ),
          ),
        ),
      ),
    );
  }
  final navigator = Navigator.of(context, rootNavigator: true);
  return navigator.push<T>(_SidePanelRoute<T>(
    context: context,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    builder: (context) {
      // The dialog's own insets: a caller inside a SafeArea (the player's
      // controls) sees none.
      final media = MediaQuery.of(context);
      // Half the screen, within 360-480: on a landscape phone 360 wraps most
      // setting texts. The panel sits at the right edge: only the right
      // inset (a landscape iPhone's notch side) is its own. It is added to
      // the width rather than taken from the content.
      final panelWidth = _sidePanelWidth(media);
      return Dialog(
        elevation: 0,
        alignment: Alignment.centerRight,
        insetPadding: EdgeInsets.zero,
        constraints: BoxConstraints(maxWidth: panelWidth),
        backgroundColor: context.colorScheme.surfaceContainerLow,
        surfaceTintColor: context.colorScheme.surface.withValues(alpha: 0),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(left: Radius.circular(AppRadius.xl))),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(width: panelWidth, height: double.infinity,
          // The left inset is the other side of the screen: removed, so
          // content with a SafeArea of its own leaves no notch-wide gap.
          child: MediaQuery.removePadding(context: context, removeLeft: true,
            child: SafeArea(left: false, child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [header(context), Expanded(child: Builder(builder: builder))],
            ))),
        ),
      );
    },
  ));
}

double _sidePanelWidth(MediaQueryData media) => math.min(
  media.size.width,
  (media.size.width / 2).clamp(360.0, 480.0) + media.padding.right,
);

/// Keep dialog focus, semantics and the animated scrim, replacing only the fade.
class _SidePanelRoute<T> extends DialogRoute<T> with _PanelTransition<T> {
  _SidePanelRoute({
    required super.context,
    required super.builder,
    required super.themes,
  }) : super(
         useSafeArea: false,
         traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
         barrierColor: DialogTheme.of(context).barrierColor ??
             Theme.of(context).dialogTheme.barrierColor ??
             Colors.black54,
         animationStyle: AnimationStyle(
           duration: AppDuration.motion(context, AppDuration.page),
         ),
       );

  @override
  double panelWidth(MediaQueryData media) => _sidePanelWidth(media);
}

class _PickerOptions<T> extends StatefulWidget {
  const _PickerOptions({required this.options, this.selected, this.icons});

  final Map<T, String> options;
  final T? selected;
  final Map<T, Object>? icons;

  @override
  State<_PickerOptions<T>> createState() => _PickerOptionsState<T>();
}

class _PickerOptionsState<T> extends State<_PickerOptions<T>> {
  final selectedKey = GlobalKey();
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _filter(String value) {
    final query = value.trim().toLowerCase();
    setState(() => _query = query);
    if (query.isEmpty) _revealSelection();
  }

  @override
  void initState() {
    super.initState();
    _revealSelection();
  }

  void _revealSelection() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final selectedContext = selectedKey.currentContext;
      if (mounted && selectedContext != null) {
        Scrollable.ensureVisible(selectedContext, alignment: 0.5);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final matches = widget.options.entries
        .where(
          (entry) =>
              _query.isEmpty || entry.value.toLowerCase().contains(_query),
        )
        .toList();
    Widget row(MapEntry<T, String> option) => OptionRow(
      key: option.key == widget.selected ? selectedKey : null,
      icon: widget.icons?[option.key],
      radio: widget.icons == null || widget.selected != null,
      text: option.value,
      selected: option.key == widget.selected,
      onTap: () => Navigator.of(context).pop(option.key),
    );
    // Only the unfiltered selection needs all variable-height rows mounted
    // for ensureVisible. Search results always start at the top.
    final searchable = widget.options.length >= _pickerSearchThreshold;
    final Widget rows;
    if (!searchable || (_query.isEmpty && widget.selected != null)) {
      rows = SingleChildScrollView(
        primary: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: matches.map(row).toList(),
        ),
      );
    } else if (matches.isEmpty) {
      rows = AppEmptyView(icon: PhosphorIconsRegular.magnifyingGlass, text: 'No results found'.tl);
    } else {
      rows = ListView.builder(
        key: ValueKey(_query),
        primary: false,
        padding: EdgeInsets.zero,
        itemCount: matches.length,
        itemBuilder: (_, index) => row(matches[index]),
      );
    }
    if (!searchable) return rows;
    void find() {
      _searchFocus.requestFocus();
      _search.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _search.text.length,
      );
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): find,
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true): find,
      },
      // Unfocusing the field should return focus to the picker, keeping
      // its shortcuts on the focus path until the panel closes.
      child: FocusScope(
        autofocus: true,
        skipTraversal: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                controller: _search,
                focusNode: _searchFocus,
                onChanged: _filter,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) {
                  if (matches.length == 1) {
                    Navigator.pop(context, matches.single.key);
                  }
                },
                decoration: InputDecoration(
                  hintText: 'Search'.tl,
                  prefixIcon: const Icon(PhosphorIconsRegular.magnifyingGlass, size: 20),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear'.tl,
                          icon: const Icon(PhosphorIconsRegular.x, size: 20),
                          onPressed: () {
                            _search.clear();
                            _filter('');
                            _searchFocus.requestFocus();
                          },
                        ),
                  filled: true,
                  fillColor: context.colorScheme.surfaceContainerHigh,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(child: rows),
          ],
        ),
      ),
    );
  }
}

class OptionRow extends StatelessWidget {
  const OptionRow({
    super.key,
    required this.text,
    required this.selected,
    required this.onTap,
    this.leftPadding = 24,
    this.icon,
    this.radio = true,
  }) : assert(icon == null || icon is IconData || icon is Widget);

  final String text;
  final bool selected;
  final VoidCallback onTap;
  final double leftPadding;

  /// Show a trailing check on the selected row, except in action menus.
  final bool radio;

  /// IconData, or a custom widget for player actions.
  final Object? icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final radius = BorderRadius.circular(AppRadius.md);
    return Semantics(
      selected: radio ? selected : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: 2,
        ),
        child: Material(
          color: selected
              ? colors.primary.withValues(alpha: .08)
              : Colors.transparent,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  math.max(12, leftPadding - AppSpacing.md),
                  10,
                  14,
                  10,
                ),
                child: Row(
                  children: [
                    if (icon != null) ...[
                      IconTheme(
                        data: IconThemeData(
                          size: 20,
                          color: selected
                              ? colors.primary
                              : colors.onSurfaceVariant,
                        ),
                        child: icon is IconData
                            ? Icon(icon as IconData)
                            : icon as Widget,
                      ),
                      const SizedBox(width: 16),
                    ],
                    Expanded(
                      child: Text(
                        text,
                        style: ts.s14.copyWith(
                          color: selected ? colors.primary : colors.onSurface,
                          fontWeight: selected ? FontWeight.w500 : null,
                        ),
                      ),
                    ),
                    if (radio && selected) ...[
                      const SizedBox(width: 12),
                      Icon(
                        PhosphorIconsRegular.check,
                        size: 17,
                        color: colors.primary,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class InlineSelectTile<T> extends StatefulWidget {
  const InlineSelectTile({
    super.key,
    required this.title,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.sheetTitle,
    this.inlineValue = false,
    this.adaptive = false,
  });

  final Widget title;
  final Map<T, String> options;
  final T? selected;
  final ValueChanged<T> onChanged;
  final String? sheetTitle;
  final bool inlineValue;
  final bool adaptive;

  @override
  State<InlineSelectTile<T>> createState() => _InlineSelectTileState<T>();
}

class _InlineSelectTileState<T> extends State<InlineSelectTile<T>> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.adaptive) return _list(context, widget.options.length > 8);
    return LayoutBuilder(
      builder: (context, constraints) {
        final count = widget.options.length;
        final width = constraints.maxWidth;
        final longest = count > 6
            ? 0.0
            : _labelWidth(context, widget.options.values);
        if (count >= 2 &&
            count <= 3 &&
            widget.options.containsKey(widget.selected) &&
            width.isFinite &&
            longest + 24 <= (width - 40) / count) {
          return _SettingSegments<T>(tile: widget);
        }
        return _list(context, count > 6 || longest > width - 90);
      },
    );
  }

  Widget _list(BuildContext context, bool useSheet) {
    final hideValue = widget.adaptive && expanded && !useSheet;
    final value = Text(
      widget.options[widget.selected] ?? 'None'.tl,
      style: ts.s14.copyWith(color: context.colorScheme.primary),
      textAlign: widget.inlineValue ? TextAlign.end : TextAlign.start,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSize(
          duration: AppDuration.motion(context, AppDuration.fast),
          alignment: Alignment.topCenter,
          child: ListTile(
            title: widget.inlineValue && !hideValue
                ? Row(
                    children: [
                      Expanded(flex: 3, child: widget.title),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(flex: 2, child: value),
                    ],
                  )
                : widget.title,
            subtitle: widget.inlineValue || hideValue ? null : value,
            // Long lists open a sheet instead of expanding.
            trailing: useSheet
                ? const Icon(PhosphorIconsRegular.caretRight)
                : AnimatedChevron(expanded: expanded),
            onTap: () async {
              if (useSheet) {
                final box = context.findRenderObject() as RenderBox;
                final value = await showOptionsSheet<T>(
                  context,
                  anchor: widget.adaptive
                      ? box.localToGlobal(Offset.zero) & box.size
                      : null,
                  title: widget.sheetTitle,
                  options: widget.options,
                  selected: widget.selected,
                );
                if (mounted && value != null) {
                  widget.onChanged(value);
                }
              } else {
                setState(() {
                  expanded = !expanded;
                });
              }
            },
          ),
        ),
        CollapsibleBody(
          expanded: expanded && !useSheet,
          builder: (context) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final option in widget.options.entries)
                OptionRow(
                  text: option.value,
                  selected: option.key == widget.selected,
                  leftPadding: 28,
                  onTap: () {
                    setState(() {
                      expanded = false;
                    });
                    widget.onChanged(option.key);
                  },
                ),
              const SizedBox(height: AppSpacing.sm),
            ],
          ),
        ),
      ],
    );
  }
}

class AnimatedChevron extends StatelessWidget {
  const AnimatedChevron({super.key, required this.expanded});

  final bool expanded;

  @override
  Widget build(BuildContext context) {
    return AnimatedRotation(
      turns: expanded ? 0.5 : 0,
      duration: AppDuration.motion(context, AppDuration.standard),
      curve: AppCurves.expand,
      child: const Icon(PhosphorIconsRegular.caretDown),
    );
  }
}

/// A toolbar that floats over a poster until the details scroll underneath it.
class FloatingDetailsAppBar extends StatelessWidget {
  const FloatingDetailsAppBar({
    super.key,
    required this.title,
    this.actions,
    required this.solid,
  });

  final Widget title;
  final List<Widget>? actions;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final topPadding = MediaQuery.paddingOf(context).top;
    final brightness = Theme.of(context).brightness;
    final normalStyle = brightness == Brightness.light
        ? SystemUiOverlayStyle.dark
        : SystemUiOverlayStyle.light;
    final opaque = solid || MediaQuery.highContrastOf(context);
    final overlayStyle = (opaque ? normalStyle : SystemUiOverlayStyle.light)
        .copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: brightness == Brightness.light
              ? Brightness.dark
              : Brightness.light,
        );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: opaque ? 1 : 0),
        duration: AppDuration.motion(context, AppDuration.standard),
        curve: AppCurves.fade,
        builder: (context, value, child) {
          final foreground = Color.lerp(Colors.white, colors.onSurface, value)!;
          return SizedBox(
            height: topPadding + MediaQuery.textScalerOf(context).scale(56),
            child: Stack(
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.25 * (1 - value)),
                        Colors.black.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
                if (value > 0)
                  BlurEffect(
                    blur: 15 * value,
                    child: ColoredBox(
                      color: colors.surface.toOpacity(0.86 * value),
                    ),
                  ),
                Material(
                  type: MaterialType.transparency,
                  child: IconTheme.merge(
                    data: IconThemeData(color: foreground),
                    child: IconButtonTheme(
                      data: IconButtonThemeData(
                        style: IconButton.styleFrom(
                          foregroundColor: foreground,
                        ),
                      ),
                      child: Padding(
                        padding: EdgeInsets.only(
                          top: topPadding,
                          left: MediaQuery.paddingOf(context).left,
                          right: MediaQuery.paddingOf(context).right,
                        ),
                        child: Row(
                          children: [
                            const SizedBox(width: 8),
                            if (Navigator.of(context).canPop())
                              IconButton(
                                tooltip: "Back".tl,
                                icon: const Icon(PhosphorIconsRegular.arrowLeft),
                                onPressed: () => Navigator.maybePop(context),
                              ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: DefaultTextStyle(
                                style: DefaultTextStyle.of(context).style
                                    .s20.copyWith(color: foreground),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                child: title,
                              ),
                            ),
                            ...?actions,
                            const SizedBox(width: 8),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A cover and metadata over a softly blurred poster backdrop.
class PosterHeader extends StatelessWidget {
  const PosterHeader({
    super.key,
    this.backdrop,
    required this.cover,
    required this.title,
    this.details = const [],
    this.coverHeight = 168,
    this.topInset = 0,
  });

  final ImageProvider? backdrop;
  final Widget cover;
  final Widget title;
  final List<Widget> details;
  final double coverHeight;
  final double topInset;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final position = Scrollable.maybeOf(context)?.position;
    return AnimatedBuilder(
      animation: position ?? const AlwaysStoppedAnimation<double>(0),
      builder: (context, child) {
        final overscroll =
            position != null &&
                position.hasPixels &&
                position.hasContentDimensions
            ? math.max(0.0, position.minScrollExtent - position.pixels)
            : 0.0;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            // Keep the backdrop behind the toolbar during a pull past the top.
            Positioned(
              top: -overscroll,
              left: 0,
              right: 0,
              bottom: 0,
              child: ClipRect(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned.fill(
                      child: ColoredBox(
                        color: colors.surface,
                        child: backdrop == null || MediaQuery.highContrastOf(context)
                            ? null
                            : LayoutBuilder(
                                builder: (context, constraints) =>
                                    _BlurredPoster(
                                      provider: backdrop!,
                                      size: Size(
                                        constraints.maxWidth,
                                        constraints.maxHeight - overscroll,
                                      ),
                                    ),
                              ),
                      ),
                    ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              colors.surface.withValues(alpha: 0.12),
                              colors.surface.withValues(alpha: 0.55),
                              colors.surface,
                            ],
                            stops: const [0, 0.55, 1],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            child!,
          ],
        );
      },
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.gutter + MediaQuery.paddingOf(context).left,
          topInset + AppSpacing.sm,
          AppSpacing.gutter + MediaQuery.paddingOf(context).right, AppSpacing.md,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: coverHeight * 0.72,
              height: coverHeight,
              child: _buildCover(),
            ),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title,
                  for (final detail in details) ...[
                    const SizedBox(height: AppSpacing.sm),
                    detail,
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCover() {
    const radius = BorderRadius.all(Radius.circular(AppRadius.md));
    // Avoid a costly shadow during the page transition on Windows.
    if (App.isWindows) {
      return ClipRRect(borderRadius: radius, child: cover);
    }
    return DecoratedBox(
      decoration: const BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, 2)),
        ],
      ),
      child: ClipRRect(borderRadius: radius, child: cover),
    );
  }
}

/// Rasterizes the blur at reduced resolution once per cover and size.
class _BlurredPoster extends StatefulWidget {
  const _BlurredPoster({required this.provider, required this.size});

  final ImageProvider provider;
  final Size size;

  @override
  State<_BlurredPoster> createState() => _BlurredPosterState();
}

class _BlurredPosterState extends State<_BlurredPoster> {
  // This bitmap is only used behind the sharp cover. One pixel per four
  // logical pixels is enough for a 24-logical-pixel blur radius.
  static const _scale = 0.25;
  ImageStream? _stream;
  ImageInfo? _cover;
  ui.Image? _blurred;
  int _revision = 0;

  late final _listener = ImageStreamListener(
    _onImage,
    onError: (error, stack) {},
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveCover();
  }

  @override
  void didUpdateWidget(covariant _BlurredPoster oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.provider != widget.provider) {
      _resolveCover();
    } else if (oldWidget.size != widget.size) {
      _renderBlur();
    }
  }

  void _resolveCover() {
    final next = widget.provider.resolve(createLocalImageConfiguration(context));
    if (_stream?.key == next.key) return;
    _revision++;
    _stream?.removeListener(_listener);
    _cover?.dispose();
    _cover = null;
    _blurred?.dispose();
    _blurred = null;
    _stream = next..addListener(_listener);
  }

  void _onImage(ImageInfo image, bool synchronousCall) {
    _cover?.dispose();
    _cover = image;
    _renderBlur();
  }

  Future<void> _renderBlur() async {
    final revision = ++_revision;
    final cover = _cover;
    if (cover == null || widget.size.isEmpty) return;

    final width = (widget.size.width * _scale).ceil();
    final height = (widget.size.height * _scale).ceil();
    final bounds = Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, bounds);
    canvas.saveLayer(
      bounds,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: 24 * _scale,
          sigmaY: 24 * _scale,
        ),
    );
    paintImage(
      canvas: canvas,
      rect: bounds,
      image: cover.image,
      fit: BoxFit.cover,
    );
    canvas.restore();
    final picture = recorder.endRecording();

    try {
      final blurred = await picture.toImage(width, height);
      if (!mounted || revision != _revision) {
        blurred.dispose();
        return;
      }
      setState(() {
        _blurred?.dispose();
        _blurred = blurred;
      });
    } finally {
      picture.dispose();
    }
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _cover?.dispose();
    _blurred?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RawImage(
    image: _blurred,
    fit: BoxFit.fill,
    opacity: const AlwaysStoppedAnimation(0.45),
  );
}

/// The poster and floating back button shown while details are loading.
class DetailsLoadingView extends StatelessWidget {
  const DetailsLoadingView({
    super.key,
    this.cover,
    this.title,
    this.coverHeroTag,
  });

  final ImageProvider? cover;
  final String? title;
  final Object? coverHeroTag;

  @override
  Widget build(BuildContext context) {
    Widget coverWidget = cover == null
        ? ColoredBox(color: context.colorScheme.surfaceContainerHigh)
        : AnimatedImage(
            image: cover!,
            width: double.infinity,
            height: double.infinity,
            fit: BoxFit.cover,
          );
    if (coverHeroTag != null) {
      coverWidget = Hero(tag: coverHeroTag!, child: coverWidget);
    }
    return Stack(
      children: [
        Column(
          children: [
            AppContentWidth(
              child: PosterHeader(
                topInset: MediaQuery.paddingOf(context).top +
                    MediaQuery.textScalerOf(context).scale(56),
                backdrop: cover,
                cover: coverWidget,
                title: title == null
                    ? const SizedBox.shrink()
                    : Text(
                        title!,
                        style: ts.s20.copyWith(fontWeight: FontWeight.w600),
                      ),
              ),
            ),
            const _DetailsLoadingIndicator(),
          ],
        ),
        const Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: FloatingDetailsAppBar(title: SizedBox(), solid: false),
        ),
      ],
    );
  }
}

class _DetailsLoadingIndicator extends StatelessWidget {
  const _DetailsLoadingIndicator();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(top: 48),
      child: Center(
        child: SizedBox(
          width: 32,
          height: 32,
          child: CircularProgressIndicator(strokeWidth: 3),
        ),
      ),
    );
  }
}

/// Applies poster accents while retaining the application's surface palette.
ThemeData posterTheme(ThemeData theme, ColorScheme? tint) {
  if (tint == null) {
    return theme;
  }
  final colors = theme.colorScheme;
  return theme.copyWith(
    colorScheme: tint.copyWith(
      surface: colors.surface,
      surfaceDim: colors.surfaceDim,
      surfaceBright: colors.surfaceBright,
      surfaceContainerLowest: colors.surfaceContainerLowest,
      surfaceContainerLow: colors.surfaceContainerLow,
      surfaceContainer: colors.surfaceContainer,
      surfaceContainerHigh: colors.surfaceContainerHigh,
      surfaceContainerHighest: colors.surfaceContainerHighest,
      onSurface: colors.onSurface,
      onSurfaceVariant: colors.onSurfaceVariant,
    ),
  );
}

class DetailProgressCard extends StatelessWidget {
  const DetailProgressCard({
    super.key,
    required this.video,
    required this.description,
    required this.position,
    required this.total,
    required this.onTap,
  });

  final bool video;
  final String description;
  final int position;
  final int? total;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final length = total ?? 0;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        children: [
          Row(
            children: [
              AppIconBox(
                video ? PhosphorIconsRegular.monitorPlay : PhosphorIconsRegular.bookOpen,
                size: 36,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      video ? 'Last Watched'.tl : 'Last Reading'.tl,
                      style: ts.s12.copyWith(color: colors.onSurfaceVariant),
                    ),
                    Text(
                      description,
                      style: ts.s14.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                Icon(PhosphorIconsRegular.caretRight, color: colors.onSurfaceVariant),
            ],
          ),
          if (length > 0 && position > 0) ...[
            const SizedBox(height: AppSpacing.md),
            LinearProgressIndicator(
              value: (position / length).clamp(0.0, 1.0),
              borderRadius: BorderRadius.circular(AppRadius.xs),
              backgroundColor: colors.surfaceContainerHighest,
            ),
          ],
        ],
      ),
    );
  }
}

class DetailActions extends StatelessWidget {
  const DetailActions({
    super.key,
    required this.actions,
    required this.compact,
    required this.onDownload,
    required this.onStart,
    required this.startLabel,
    this.loading = false,
  });

  final List<Widget> actions;
  final bool compact;
  final VoidCallback onDownload;
  final VoidCallback? onStart;
  final String startLabel;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final style = FilledButton.styleFrom(
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (App.isDesktop || !compact)
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: actions,
          ).paddingHorizontal(AppSpacing.md)
        else
          HorizontalCoverList(
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              children: actions,
            ),
          ).fixHeight(MediaQuery.textScalerOf(context).scale(48)),
        if (compact)
          Row(
            children: [
              Expanded(
                flex: 2,
                child: FilledButton.tonal(
                  style: style,
                  onPressed: onDownload,
                  child: Text('Download'.tl),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                flex: 3,
                child: FilledButton(
                  style: style,
                  onPressed: loading ? null : onStart,
                  child: loading
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(startLabel, textAlign: TextAlign.center),
                ),
              ),
            ],
          ).paddingHorizontal(AppSpacing.lg).paddingVertical(AppSpacing.sm),
      ],
    );
  }
}

class ActionPill extends StatelessWidget {
  const ActionPill({
    super.key,
    required this.icon,
    required this.text,
    required this.onPressed,
    this.activeIcon,
    this.isActive,
    this.onLongPressed,
    this.isLoading,
    this.primary = false,
  });

  final bool primary;
  final Widget icon;
  final Widget? activeIcon;
  final bool? isActive;
  final String text;
  final VoidCallback onPressed;
  final VoidCallback? onLongPressed;
  final bool? isLoading;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final active = isActive ?? false;
    final (background, foreground) = primary
        ? (colors.primary, colors.onPrimary)
        : active
            ? (colors.secondaryContainer, colors.onSecondaryContainer)
            : (colors.surfaceContainer, colors.onSurface);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: InkWell(
          onTap: (isLoading ?? false) ? null : onPressed,
          onLongPress: onLongPressed,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: IconTheme.merge(
                data: IconThemeData(size: 20, color: foreground),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isLoading ?? false)
                      SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: foreground,
                        ),
                      )
                    else
                      active ? (activeIcon ?? icon) : icon,
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        text,
                        style: ts.s14.copyWith(
                          color: foreground,
                          fontWeight: primary ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Whether a detail section is collapsed in the local preferences.
bool isDetailSectionCollapsed(String key) {
  final stored = appdata.implicitData['collapsedDetailSections'];
  return stored is List && stored.contains(key);
}

void _setDetailSectionCollapsed(String key, bool collapsed) {
  final stored = appdata.implicitData['collapsedDetailSections'];
  final keys = stored is List ? stored.whereType<String>().toSet() : <String>{};
  if (collapsed) {
    keys.add(key);
  } else {
    keys.remove(key);
  }
  appdata.implicitData['collapsedDetailSections'] = keys.toList();
  appdata.writeImplicitData();
}

class _SectionCardHeader extends StatelessWidget {
  const _SectionCardHeader({
    required this.icon,
    this.dense = false,
    required this.title,
    required this.actions,
    required this.leadingActions,
    required this.expanded,
    this.onToggle,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final List<Widget> actions;
  final List<Widget> leadingActions;
  final bool expanded;
  final VoidCallback? onToggle;
  final bool dense;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return InkWell(
      onTap: onTap ?? onToggle,
      child: Padding(
        padding: dense
            ? const EdgeInsets.fromLTRB(12, 6, 4, 6)
            : const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          children: [
            AppIconBox(
              icon,
              size: dense ? 32 : 40,
              color: colors.primaryContainer,
              iconColor: colors.onPrimaryContainer,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      title,
                      style: ts.s16.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  ...leadingActions,
                ],
              ),
            ),
            ...actions,
            if (onToggle != null)
              IconButton(
                tooltip: (expanded ? 'Collapse' : 'Expand').tl,
                onPressed: onToggle,
                icon: AnimatedChevron(expanded: expanded),
              ),
          ],
        ),
      ),
    );
  }
}

class SectionCard extends StatefulWidget {
  const SectionCard({
    super.key,
    this.dense = false,
    required this.icon,
    required this.title,
    this.actions = const [],
    this.leadingActions = const [],
    this.footer,
    required this.body,
    this.bodyPadding = const EdgeInsets.all(16),
    this.collapseKey,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final List<Widget> actions;
  final List<Widget> leadingActions;
  final Widget? footer;
  final Widget body;
  final EdgeInsets bodyPadding;

  /// Smaller header without a divider, for dense pages like search.
  final bool dense;
  final String? collapseKey;
  final VoidCallback? onTap;

  @override
  State<SectionCard> createState() => _SectionCardState();
}

class _SectionCardState extends State<SectionCard> {
  late bool expanded =
      widget.collapseKey == null ||
      !isDetailSectionCollapsed(widget.collapseKey!);

  void toggle() {
    setState(() => expanded = !expanded);
    _setDetailSectionCollapsed(widget.collapseKey!, !expanded);
  }

  @override
  void didUpdateWidget(covariant SectionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.collapseKey != widget.collapseKey) {
      expanded =
          widget.collapseKey == null ||
          !isDetailSectionCollapsed(widget.collapseKey!);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _SectionCardHeader(
            icon: widget.icon,
            dense: widget.dense,
            title: widget.title,
            actions: widget.actions,
            leadingActions: widget.leadingActions,
            expanded: expanded,
            onTap: widget.onTap,
            onToggle: widget.collapseKey == null ? null : toggle,
          ),
          CollapsibleBody(
            expanded: expanded,
            builder: (context) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!widget.dense)
                  const Divider(height: 1, indent: 16, endIndent: 16),
                Padding(
                  padding: widget.dense
                      ? const EdgeInsets.fromLTRB(12, 0, 12, 12)
                      : widget.bodyPadding,
                  child: widget.body,
                ),
                if (widget.footer != null) widget.footer!,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SliverSectionCard extends StatefulWidget {
  const SliverSectionCard({
    super.key,
    required this.icon,
    required this.title,
    this.actions = const [],
    this.leadingActions = const [],
    this.footer,
    required this.slivers,
    this.bodyPadding = const EdgeInsets.all(16),
    this.collapseKey,
  });

  final IconData icon;
  final String title;
  final List<Widget> actions;
  final List<Widget> leadingActions;
  final Widget? footer;
  final List<Widget> slivers;
  final EdgeInsets bodyPadding;
  final String? collapseKey;

  @override
  State<SliverSectionCard> createState() => _SliverSectionCardState();
}

class _SliverSectionCardState extends State<SliverSectionCard> {
  late bool expanded =
      widget.collapseKey == null ||
      !isDetailSectionCollapsed(widget.collapseKey!);

  void toggle() {
    setState(() => expanded = !expanded);
    _setDetailSectionCollapsed(widget.collapseKey!, !expanded);
  }

  @override
  void didUpdateWidget(covariant SliverSectionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.collapseKey != widget.collapseKey) {
      expanded =
          widget.collapseKey == null ||
          !isDetailSectionCollapsed(widget.collapseKey!);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppCard.sliver(
      padding: EdgeInsets.zero,
      child: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              clipBehavior: Clip.antiAlias,
              child: _SectionCardHeader(
                icon: widget.icon,
                title: widget.title,
                actions: widget.actions,
                leadingActions: widget.leadingActions,
                expanded: expanded,
                onToggle: widget.collapseKey == null ? null : toggle,
              ),
            ),
          ),
          if (expanded) ...[
            const SliverToBoxAdapter(
              child: Divider(height: 1, indent: 16, endIndent: 16),
            ),
            SliverPadding(
              padding: widget.bodyPadding,
              sliver: SliverMainAxisGroup(slivers: widget.slivers),
            ),
            if (widget.footer != null)
              SliverToBoxAdapter(child: widget.footer!),
          ],
        ],
      ),
    );
  }
}

/// Aligned plain labels and the existing interactive values of an info card.
class DetailInformation extends StatelessWidget {
  const DetailInformation({super.key, required this.rows});

  final List<(String?, Widget)> rows;

  @override
  Widget build(BuildContext context) {
    final style = ts.s14.copyWith(color: context.colorScheme.onSurfaceVariant);
    final textStyle = DefaultTextStyle.of(context).style.merge(style);
    var labelWidth = 56.0;
    for (final row in rows) {
      if (row.$1 == null) {
        continue;
      }
      final painter = TextPainter(
        text: TextSpan(text: row.$1, style: textStyle),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.localeOf(context),
      )..layout();
      labelWidth = math
          .max(labelWidth, painter.width)
          .clamp(56.0, 96.0)
          .toDouble();
      painter.dispose();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          if (rows[i].$1 == null)
            rows[i].$2
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: labelWidth,
                  child: Text(rows[i].$1!, style: style),
                ),
                const SizedBox(width: 16),
                Expanded(child: rows[i].$2),
              ],
            ),
        ],
      ],
    );
  }
}

class DescriptionBody extends StatefulWidget {
  const DescriptionBody({super.key, required this.text});

  final String text;

  @override
  State<DescriptionBody> createState() => _DescriptionBodyState();
}

class _DescriptionBodyState extends State<DescriptionBody> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final style = DefaultTextStyle.of(context).style;
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.localeOf(context),
          maxLines: 2,
        )..layout(maxWidth: constraints.maxWidth);
        final overflows = painter.didExceedMaxLines;
        painter.dispose();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (expanded)
              SelectableText(widget.text, style: style)
            else
              Text(
                widget.text,
                style: style,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            if (overflows)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: context.colorScheme.primary,
                    minimumSize: Size.zero,
                    padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => setState(() => expanded = !expanded),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text((expanded ? 'Show less' : 'Show full text').tl),
                      const SizedBox(width: 4),
                      Icon(
                        expanded ? PhosphorIconsRegular.caretUp : PhosphorIconsRegular.caretDown,
                        size: 18,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Mouse dragging and Shift-wheel scrolling, scoped to a horizontal cover list.
/// Scrollable reads only dx normally, leaving vertical wheel input to the page.
class HorizontalCoverList extends StatelessWidget {
  const HorizontalCoverList({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context);
    return ScrollConfiguration(
      behavior: behavior.copyWith(
        dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
        pointerAxisModifiers: {
          LogicalKeyboardKey.shiftLeft,
          LogicalKeyboardKey.shiftRight,
        },
      ),
      child: child,
    );
  }
}

/// Chinese and Japanese text may wrap between any two characters, so a short
/// last word such as the season in "转生就是剑 第二季" ends up split as
/// "第 / 二季". Glue that word with word joiners; the space before it stays a
/// break, so it moves to the next line whole.
String keepLastWordTogether(String title, {int maxLength = 6}) {
  final space = title.trimRight().lastIndexOf(' ');
  if (space <= 0) {
    return title;
  }
  final last = title.substring(space + 1).trimRight();
  if (last.isEmpty || last.characters.length > maxLength) {
    return title;
  }
  return title.substring(0, space + 1) + last.characters.join(_wordJoiner);
}

const _wordJoiner = '⁠';

/// Paint the interaction overlay above opaque cover images.
class CoverButton extends StatelessWidget {
  const CoverButton({
    super.key,
    required this.onTap,
    required this.child,
    required this.label,
    this.onLongPress,
    this.borderRadius = const BorderRadius.all(Radius.circular(AppRadius.md)),
    this.clipChild = true,
  });

  /// A cover with a caption under it: the cover clips its own corners, only
  /// the press highlight is rounded, and the caption is never cut.
  const CoverButton.captioned({
    super.key,
    required this.onTap,
    required this.child,
    required this.label,
    this.onLongPress,
  }) : borderRadius = const BorderRadius.all(Radius.circular(AppRadius.xs)),
       clipChild = false;

  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget child;
  final String label;
  final BorderRadius borderRadius;

  /// Round the child's corners too. Off when the child holds text that
  /// reaches the corners, which the rounding would cut.
  final bool clipChild;

  @override
  Widget build(BuildContext context) {
    final button = Stack(
      fit: StackFit.passthrough,
      children: [
        ExcludeSemantics(
          child: ExcludeFocus(child: IgnorePointer(child: child)),
        ),
        Positioned.fill(
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              onLongPress: onLongPress,
              borderRadius: borderRadius,
              mouseCursor: SystemMouseCursors.click,
              child: Semantics(label: label, child: const SizedBox.expand()),
            ),
          ),
        ),
      ],
    );
    if (!clipChild) {
      return button;
    }
    return ClipRRect(borderRadius: borderRadius, child: button);
  }
}

class ComicCoverButton extends StatelessWidget {
  const ComicCoverButton({
    super.key,
    required this.comic,
    required this.heroID,
    required this.onTap,
  });

  final Comic comic;
  final int heroID;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 98,
      child: CoverButton(
        label: comic.title,
        onTap: onTap,
        child: Hero(
          tag: 'cover$heroID',
          child: ColoredBox(
            color: context.colorScheme.surfaceContainerHigh,
            child: FallbackImage(
              image: comicCoverProvider(comic),
              fallback: _historyCoverFallback(comic),
              width: 98,
              height: 132,
              fit: BoxFit.cover,
            ),
          ),
        ),
      ),
    );
  }
}

class EpisodeGridItem {
  const EpisodeGridItem({
    required this.label,
    required this.onTap,
    this.selected = false,
    this.watched = false,
    this.downloaded = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool selected;
  final bool watched;
  final bool downloaded;
}

/// Shared sizing and collapse rules for box and lazy sliver episode grids.
class _EpisodeGridLayout {
  _EpisodeGridLayout({
    required double maxWidth,
    required bool allLabelsShort,
    required int count,
    required int maxRows,
    required bool showAll,
    int? selectedIndex,
  }) {
    final minWidth = allLabelsShort ? 64.0 : 160.0;
    columns = math.max(
      1,
      ((maxWidth + AppSpacing.sm) / (minWidth + AppSpacing.sm)).floor(),
    );
    tileWidth = (maxWidth - AppSpacing.sm * (columns - 1)) / columns;
    var limit = columns * maxRows;
    if (selectedIndex != null && selectedIndex >= limit && selectedIndex < count) {
      limit = (selectedIndex ~/ columns + 1) * columns;
    }
    visibleCount = showAll ? count : math.min(count, limit);
  }

  late final int columns;
  late final double tileWidth;
  late final int visibleCount;
}

class _EpisodeShowAll extends StatelessWidget {
  const _EpisodeShowAll({required this.count, required this.onPressed});

  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Center(
        child: TextButton(
          style: TextButton.styleFrom(
            minimumSize: Size.zero,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: onPressed,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text("${"Show all".tl} ($count)"),
              const SizedBox(width: AppSpacing.xs),
              const Icon(PhosphorIconsRegular.caretDown, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

/// Equal-width tiles, collapsed to a few rows including the selected episode.
class EpisodeGrid extends StatefulWidget {
  const EpisodeGrid({super.key, required this.items, this.maxRows = 4});

  final List<EpisodeGridItem> items;
  final int maxRows;

  @override
  State<EpisodeGrid> createState() => _EpisodeGridState();
}

class _EpisodeGridState extends State<EpisodeGrid> {
  bool showAll = false;

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = _EpisodeGridLayout(
          maxWidth: constraints.maxWidth,
          allLabelsShort: items.every((e) => e.label.length <= 4),
          count: items.length,
          maxRows: widget.maxRows,
          showAll: showAll,
          selectedIndex: items.indexWhere((e) => e.selected),
        );
        return Column(
          children: [
            SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (var i = 0; i < layout.visibleCount; i++)
                    SizedBox(
                      width: layout.tileWidth,
                      child: EpisodeTile(items[i]),
                    ),
                ],
              ),
            ),
            if (layout.visibleCount < items.length)
              _EpisodeShowAll(
                count: items.length,
                onPressed: () => setState(() => showAll = true),
              ),
          ],
        );
      },
    );
  }
}

/// A lazy chapter grid. Selection is supplied without evaluating hidden items.
class SliverEpisodeGrid extends StatefulWidget {
  const SliverEpisodeGrid({
    super.key,
    required this.count,
    required this.itemBuilder,
    required this.allLabelsShort,
    this.selectedIndex,
    this.maxRows = 8,
    this.expandedByDefault = false,
  });

  final int count;
  final EpisodeGridItem Function(int index) itemBuilder;
  final bool allLabelsShort;
  final int? selectedIndex;
  final int maxRows;
  final bool expandedByDefault;

  @override
  State<SliverEpisodeGrid> createState() => _SliverEpisodeGridState();
}

class _SliverEpisodeGridState extends State<SliverEpisodeGrid> {
  late bool showAll = widget.expandedByDefault;

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final layout = _EpisodeGridLayout(
          maxWidth: constraints.crossAxisExtent,
          allLabelsShort: widget.allLabelsShort,
          count: widget.count,
          maxRows: widget.maxRows,
          showAll: showAll,
          selectedIndex: widget.selectedIndex,
        );
        return SliverMainAxisGroup(
          slivers: [
            SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: layout.columns,
                mainAxisExtent: 48,
                crossAxisSpacing: AppSpacing.sm,
                mainAxisSpacing: AppSpacing.sm,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) => EpisodeTile(widget.itemBuilder(index)),
                childCount: layout.visibleCount,
              ),
            ),
            if (layout.visibleCount < widget.count)
              SliverToBoxAdapter(
                child: _EpisodeShowAll(
                  count: widget.count,
                  onPressed: () => setState(() => showAll = true),
                ),
              ),
          ],
        );
      },
    );
  }
}

class EpisodeTile extends StatelessWidget {
  const EpisodeTile(this.item, {super.key, this.expand = false});

  final EpisodeGridItem item;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final enabled = item.onTap != null;
    final foreground = item.selected
        ? colors.onPrimary
        : item.watched
        ? colors.onSurfaceVariant
        : colors.onSurface;
    final labelColor = enabled || item.selected
        ? foreground
        : foreground.withValues(alpha: 0.38);
    final label = Text(
      item.label,
      maxLines: !expand && MediaQuery.textScalerOf(context).scale(14) <= 15
          ? 2
          : 1,
      textAlign: expand ? TextAlign.start : TextAlign.center,
      overflow: TextOverflow.ellipsis,
      style: ts.s14.copyWith(
        height: 1.25,
        fontWeight: item.selected ? FontWeight.w600 : null,
        color: labelColor,
      ),
    );
    final radius = BorderRadius.circular(AppRadius.sm);
    Widget tile = Semantics(
      selected: item.selected,
      button: true,
      enabled: enabled,
      child: Material(
        color: item.selected
            ? colors.primary
            : item.watched
            ? colors.surfaceContainer
            : colors.surfaceContainerHigh,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: item.onTap,
          child: SizedBox(
            height: 48,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: expand ? AppSpacing.md : AppSpacing.xs,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (item.watched && !item.selected) ...[
                    Icon(PhosphorIconsRegular.check, size: 14, color: labelColor),
                    const SizedBox(width: AppSpacing.xs),
                  ],
                  Flexible(
                    fit: expand ? FlexFit.tight : FlexFit.loose,
                    child: item.label.length <= 4 && !expand
                        ? FittedBox(fit: BoxFit.scaleDown, child: label)
                        : label,
                  ),
                  if (item.downloaded) ...[
                    const SizedBox(width: AppSpacing.xs),
                    Icon(
                      PhosphorIconsRegular.downloadSimple,
                      size: 16,
                      color: item.selected ? colors.onPrimary : colors.primary,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (item.label.length > 4) {
      tile = Tooltip(message: item.label, child: tile);
    }
    return tile;
  }
}

/// Centers secondary page content without changing its scroll viewport height.
class AppContentWidth extends StatelessWidget {
  const AppContentWidth({super.key, required this.child, this.maxWidth = 1200});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: SizedBox(width: double.infinity, child: child),
      ),
    );
  }
}

/// Caps a sliver's cross axis before its children calculate their layout.
class SliverAppContentWidth extends StatelessWidget {
  const SliverAppContentWidth({
    super.key,
    required this.sliver,
    this.maxWidth = 1200,
  });

  final Widget sliver;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (context, constraints) => SliverPadding(
        padding: EdgeInsets.symmetric(
          horizontal: math.max(0.0, (constraints.crossAxisExtent - maxWidth) / 2),
        ),
        sliver: sliver,
      ),
    );
  }
}

/// Fixed-height chrome supports up to 1.5x; readers and players size their
/// reading text separately through their own controls.
class AppTextScaleClamp extends StatelessWidget {
  const AppTextScaleClamp({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MediaQuery.withClampedTextScaling(maxScaleFactor: 1.5, child: child);
  }
}
