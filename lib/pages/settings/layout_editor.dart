part of 'settings_page.dart';

typedef _SectionInfo = ({String title, String? subtitle, IconData icon});

Widget setHomeLayoutWidget() {
  final settings = appdata.settings;
  final rows = {
    for (final section in HomeSection.values)
      section.name: (
        title: section.title.tl,
        subtitle: section == HomeSection.calendar
            ? 'Only when a video source is installed'.tl
            : null,
        icon: switch (section) {
          HomeSection.sync => PhosphorIconsRegular.arrowsClockwise,
          HomeSection.resume => PhosphorIconsRegular.playCircle,
          HomeSection.shortcuts => PhosphorIconsRegular.squaresFour,
          HomeSection.history => PhosphorIconsRegular.clockCounterClockwise,
          HomeSection.later => PhosphorIconsRegular.clock,
          HomeSection.calendar => PhosphorIconsRegular.calendarBlank,
          HomeSection.local => PhosphorIconsRegular.folder,
          HomeSection.updates => PhosphorIconsRegular.bell,
          HomeSection.images => PhosphorIconsRegular.image,
        },
      ),
  };
  return _LayoutEditor(
    title: 'Home layout'.tl,
    rows: rows,
    order: HomeSection.ordered(settings).map((e) => e.name).toList(),
    visible: {
      for (final item in HomeSection.values)
        if (item.visible(settings)) item.name,
    },
    apply: (order, visible) => HomeSection.apply(settings, order, visible),
  );
}

Widget setCategoryPagesWidget() {
  final rows = <String, _SectionInfo>{
    for (final source in ComicSource.all())
      if (source.categoryData case final page?)
        page.key: (
          title: page.title,
          subtitle: source.isEnabled
              ? source.name
              : '${source.name} · ${'Disabled'.tl}',
          icon: PhosphorIconsRegular.squaresFour,
        ),
  };
  final settings = appdata.settings;
  final selected = (settings['categories'] as List).whereType<String>().toSet();
  return _LayoutEditor(
    title: 'Category Pages'.tl,
    rows: rows,
    order: {
      ...(settings['categoryPageOrder'] as List).whereType<String>().where(
        (key) => rows.containsKey(key) || selected.contains(key),
      ),
      ...selected,
      ...rows.keys,
    }.toList(),
    visible: selected,
    apply: (order, visible) => settings.updateLayout({
      'categoryPageOrder': List<String>.of(order),
      'categories': order.where(visible.contains).toList(),
    }),
  );
}

Widget setExplorePagesWidget() {
  final catalog = ExploreCatalog(ComicSource.all());
  final selected = catalog.configured(appdata.settings, editing: true);
  final rows = <String, _SectionInfo>{
    ExploreCatalog.trending: (
      title: 'Trending anime'.tl,
      subtitle: 'Only when a video source is installed'.tl,
      icon: PhosphorIconsRegular.televisionSimple,
    ),
    for (final entry in catalog.entries.entries)
      entry.key: (
        title: entry.value.page.title.ts(entry.value.source.key),
        subtitle: entry.value.source.isEnabled
            ? entry.value.source.name
            : '${entry.value.source.name} · ${'Disabled'.tl}',
        icon: PhosphorIconsRegular.compass,
      ),
  };
  return _LayoutEditor(
    title: 'Explore Pages'.tl,
    rows: rows,
    order: {
      ...catalog
          .resolve(appdata.settings['explorePageOrder'], keepUnknown: true)
          .where((id) => rows.containsKey(id) || selected.contains(id)),
      ...selected,
      ...rows.keys,
    }.toList(),
    visible: selected.toSet(),
    apply: (order, visible) {
      appdata.settings.updateLayout({
        'explorePageOrder': List<String>.of(order),
        'explore_pages': order.where(visible.contains).toList(),
        'showBangumiTrendingInExplore': visible.contains(
          ExploreCatalog.trending,
        ),
      });
    },
  );
}

class _LayoutEditor extends StatefulWidget {
  const _LayoutEditor({
    required this.title,
    required this.rows,
    required this.order,
    required this.visible,
    required this.apply,
  });

  final String title;
  final Map<String, _SectionInfo> rows;
  final List<String> order;
  final Set<String> visible;
  final void Function(List<String>, Set<String>) apply;

  @override
  State<_LayoutEditor> createState() => _LayoutEditorState();
}

class _LayoutEditorState extends State<_LayoutEditor> {
  late List<String> order = List.of(widget.order);
  late Set<String> visible = Set.of(widget.visible);

  void change(VoidCallback action) {
    setState(action);
    widget.apply(order, visible);
    appdata.saveData();
  }

  String _missingTitle(String id) {
    if (id.startsWith('explore:')) {
      try {
        final parts = jsonDecode(id.substring('explore:'.length));
        if (parts case [String source, String title]) return '$title · $source';
      } on FormatException {
        // This may be a legacy page whose title starts with "explore:".
      }
    }
    return id;
  }

  void reset() {
    showConfirmDialog(
      context: context,
      title: 'Restore defaults'.tl,
      content: 'Show all available sections in their original order?'.tl,
      onConfirm: () {
        if (!mounted) return;
        change(() {
          order = widget.rows.keys.toList();
          visible = order.toSet();
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final invalid = order.where((key) => !widget.rows.containsKey(key)).toSet();
    final colors = context.colorScheme;
    return SubPage(
      title: widget.title,
      actions: [
        IconButton(
          tooltip: 'Restore defaults'.tl,
          onPressed: reset,
          icon: const Icon(PhosphorIconsRegular.arrowCounterClockwise),
        ),
      ],
      body: ReorderableListView.builder(
        padding: EdgeInsets.only(bottom: context.padding.bottom + 16),
        buildDefaultDragHandles: false,
        header: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Drag the handles to reorder. Changes are saved automatically.'
                    .tl,
                style: ts.s14.copyWith(color: colors.onSurfaceVariant),
              ),
              if (invalid.isNotEmpty)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: colors.error),
                  onPressed: () => change(() {
                    order.removeWhere(invalid.contains);
                    visible.removeAll(invalid);
                  }),
                  icon: const Icon(PhosphorIconsRegular.trash),
                  label: Text(
                    'Remove unavailable pages (@count)'.tlParams({
                      'count': invalid.length,
                    }),
                  ),
                ),
            ],
          ),
        ),
        itemCount: order.length,
        onReorder: (from, to) => change(() {
          final key = order.removeAt(from);
          order.insert(to > from ? to - 1 : to, key);
        }),
        itemBuilder: (context, index) {
          final id = order[index];
          final row = widget.rows[id];
          final enabled = row != null && visible.contains(id);
          void toggle() => change(() {
            if (!visible.remove(id)) visible.add(id);
          });
          return Material(
            key: ValueKey(id),
            color: colors.surface,
            child: ListTile(
              contentPadding: const EdgeInsetsDirectional.only(
                start: 16,
                end: 4,
              ),
              leading: Icon(
                row?.icon ?? PhosphorIconsRegular.warningCircle,
                color: enabled ? colors.primary : colors.outline,
              ),
              title: Text(
                row?.title ?? _missingTitle(id),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: row?.subtitle == null && row != null
                  ? null
                  : Text(
                      row?.subtitle ?? 'Unavailable'.tl,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
              onTap: row == null ? null : toggle,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (row != null)
                    Switch(value: enabled, onChanged: (_) => toggle())
                  else
                    IconButton(
                      tooltip: 'Delete'.tl,
                      onPressed: () => change(() {
                        order.remove(id);
                        visible.remove(id);
                      }),
                      color: Theme.of(context).colorScheme.error,
                      icon: const Icon(PhosphorIconsRegular.trash),
                    ),
                  ReorderableDragStartListener(
                    index: index,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.grab,
                      child: SizedBox.square(
                        dimension: 44,
                        child: Icon(
                          PhosphorIconsRegular.dotsSixVertical,
                          color: colors.onSurfaceVariant,
                          semanticLabel: 'Reorder'.tl,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
