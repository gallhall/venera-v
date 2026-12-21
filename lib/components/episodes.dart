part of 'components.dart';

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
