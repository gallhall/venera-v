part of 'settings_page.dart';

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
  return _layout(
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
  final rows = <String, AppLayoutRow>{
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
  return _layout(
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
  final rows = <String, AppLayoutRow>{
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
  return _layout(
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

Widget _layout({
  required String title,
  required Map<String, AppLayoutRow> rows,
  required List<String> order,
  required Set<String> visible,
  required void Function(List<String>, Set<String>) apply,
  bool speedTools = false,
}) {
  return AppLayoutEditor(
    title: title,
    rows: rows,
    order: order,
    visible: visible,
    missingTitle: _missingTitle,
    apply: (order, visible) {
      apply(order, visible);
      appdata.saveData();
    },
    sort: speedTools ? _sortSources : null,
    detail: speedTools
        ? (context, id) {
            final speed = SourceSpeedRegistry()[id];
            if (speed == null) return null;
            final colors = context.colorScheme;
            final status = speed.label();
            final info = rows[id]?.subtitle;
            return Text(
              info == null ? status : '$info · $status',
              style: ts.s12.copyWith(
                color: speed.ok ? colors.primary : colors.error,
              ),
            );
          }
        : null,
  );
}

Future<List<String>> _sortSources(
  List<String> ids,
  bool Function() cancelled,
  VoidCallback refresh,
) async {
  final samples = await measureSearchSources(
    [
      for (final id in ids)
        if (ComicSource.find(id) case final source?) source,
    ],
    cancelled: cancelled,
    onResult: (_, _) => refresh(),
  );
  return SourceSpeedRegistry().sortBySpeed(
    ids.where(samples.containsKey),
    (id) => id,
  );
}

Widget setFavoritesPagesWidget() => _sourceLayout(
  title: 'Network Favorite Pages'.tl,
  key: 'favorites',
  orderKey: 'favoritePageOrder',
  rows: {
    for (final source in ComicSource.all())
      if (source.favoriteData case final page?)
        page.key: (
          title: page.title,
          subtitle: source.isEnabled
              ? (page.title == source.name ? null : source.name)
              : '${source.name} · ${'Disabled'.tl}',
          icon: PhosphorIconsRegular.bookmarkSimple,
        ),
  },
);

Widget setSearchSourcesWidget({bool comicsOnly = false}) => _sourceLayout(
  title: 'Search Sources'.tl,
  key: 'searchSources',
  orderKey: 'searchSourceOrder',
  partial: comicsOnly,
  speedTools: true,
  rows: {
    for (final source in ComicSource.all())
      if (comicsOnly
          ? source.supportsGeneralSearch
          : source.searchPageData != null)
        source.key: (
          title: source.name,
          subtitle: source.isEnabled ? null : 'Disabled'.tl,
          icon: source.isVideoSource
              ? PhosphorIconsRegular.televisionSimple
              : PhosphorIconsRegular.magnifyingGlass,
        ),
  },
);

// Editing general search must not change the relative order or selection of
// animation sources used by the player.
List<String> _replaceSubset(
  List<String> original,
  Set<String> subset,
  List<String> replacement,
) {
  final remaining = replacement.iterator;
  final result = [
    for (final id in original)
      if (!subset.contains(id))
        id
      else if (remaining.moveNext())
        remaining.current,
  ];
  while (remaining.moveNext()) {
    result.add(remaining.current);
  }
  return result;
}

Widget _sourceLayout({
  required String title,
  required String key,
  required String orderKey,
  required Map<String, AppLayoutRow> rows,
  bool partial = false,
  bool speedTools = false,
}) {
  final settings = appdata.settings;
  final selected =
      (settings[key] as List?)
          ?.whereType<String>()
          .where((id) => id.isNotEmpty)
          .toSet() ??
      rows.keys.toSet();
  final fullOrder = <String>{
    for (final id
        in (settings[orderKey] as List? ?? const []).whereType<String>())
      if (selected.contains(id) || rows.containsKey(id) || partial) id,
    ...selected,
    ...rows.keys,
  }.toList();
  final subset = rows.keys.toSet();
  return _layout(
    title: title,
    rows: rows,
    speedTools: speedTools,
    order: partial ? fullOrder.where(subset.contains).toList() : fullOrder,
    visible: partial ? selected.intersection(subset) : selected,
    apply: (order, visible) {
      final nextOrder = partial
          ? _replaceSubset(fullOrder, subset, order)
          : List<String>.of(order);
      final enabled = partial
          ? {...selected.difference(subset), ...visible}
          : visible;
      final active = partial
          ? _replaceSubset(
              selected.toList(),
              subset,
              order.where(visible.contains).toList(),
            )
          : nextOrder.where(enabled.contains).toList();
      settings.updateLayout({
        orderKey: partial
            ? _replaceSubset(nextOrder, enabled, active)
            : nextOrder,
        key: active,
      });
    },
  );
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
