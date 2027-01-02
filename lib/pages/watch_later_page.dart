import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/watch_later.dart';
import 'package:venera/pages/open_work.dart';
import 'package:venera/utils/translations.dart';

/// Adds [item] to 稍后看, or takes it off when it is there.
void toggleWatchLater(WatchLaterItem item) {
  var removed = WatchLater().remove(item.id, item.type);
  if (removed.isEmpty) {
    WatchLater().add(item);
    App.rootContext.showMessage(message: 'Added to Watch Later'.tl);
    return;
  }
  showUndoToast(
    context: App.rootContext,
    message: 'Deleted from Watch Later'.tl,
    onUndo: () => WatchLater().restore(removed),
  );
}

/// Shown when reading or playing a work of the list took it off.
void showWatchLaterStartedToast(List<WatchLaterItem> removed) {
  var context = App.rootNavigatorKey.currentContext;
  if (context == null) return;
  showUndoToast(
    context: context,
    message: 'Removed from Watch Later: @a'.tlParams({
      'a': removed.map((e) => e.title).join(', '),
    }),
    onUndo: () => WatchLater().restore(removed),
  );
}

/// Opens [item] like a history entry: a Bangumi subject, or an anime bound
/// to one, its subject page; anything else its details page.
void openWatchLater(WatchLaterItem item, int heroID) => openWork(
  sourceKey: item.sourceKey,
  id: item.id,
  title: item.title,
  cover: item.cover,
  coverProvider: comicCoverProvider(item),
  heroID: heroID,
);

class WatchLaterPage extends StatefulWidget {
  const WatchLaterPage({super.key});

  @override
  State<WatchLaterPage> createState() => _WatchLaterPageState();
}

class _WatchLaterPageState extends State<WatchLaterPage> {
  var items = WatchLater().all();

  final _selection = AppSelection<WatchLaterItem>();
  bool multiSelectMode = false;

  Map<WatchLaterItem, bool> selected = {};

  @override
  void initState() {
    WatchLater().addListener(onUpdate);
    super.initState();
  }

  @override
  void dispose() {
    WatchLater().removeListener(onUpdate);
    super.dispose();
  }

  void onUpdate() {
    if (!mounted) return;
    setState(() {
      items = WatchLater().all();
      // Leave multi-select only when the change took away the last
      // selected item, not when nothing was selected yet.
      var hadSelection = selected.isNotEmpty;
      selected.removeWhere((item, _) => !items.contains(item));
      if (hadSelection && selected.isEmpty) multiSelectMode = false;
    });
  }

  void exitSelectMode() {
    setState(() {
      multiSelectMode = false;
      selected.clear();
    });
  }

  void remove(List<WatchLaterItem> removed) {
    WatchLater().removeItems(removed);
    showUndoToast(
      context: context,
      message: 'Deleted from Watch Later'.tl,
      onUndo: () => WatchLater().restore(removed),
    );
  }

  @override
  Widget build(BuildContext context) {
    var selectActions = <Widget>[
      MenuButton(
        entries: [
          MenuEntry(
            icon: PhosphorIconsRegular.selectionAll,
            text: 'Select All'.tl,
            onClick: () => setState(() {
              selected = {for (var e in items) e: true};
            }),
          ),
          MenuEntry(
            icon: PhosphorIconsRegular.selectionSlash,
            text: 'Deselect'.tl,
            onClick: () => setState(selected.clear),
          ),
          MenuEntry(
            icon: PhosphorIconsRegular.flipHorizontal,
            text: 'Invert Selection'.tl,
            onClick: () => setState(() {
              selected = {
                for (var e in items)
                  if (!selected.containsKey(e)) e: true,
              };
            }),
          ),
        ],
      ),
      IconButton(
        color: Theme.of(context).colorScheme.error,
        icon: const Icon(PhosphorIconsRegular.trash),
        tooltip: 'Delete'.tl,
        onPressed: selected.isEmpty
            ? null
            : () {
                var removed = selected.keys.toList();
                exitSelectMode();
                remove(removed);
              },
      ),
    ];
    var normalActions = <Widget>[
      if (items.isNotEmpty)
        IconButton(
          icon: const Icon(PhosphorIconsRegular.listChecks),
          tooltip: 'Multi-Select'.tl,
          onPressed: () => setState(() => multiSelectMode = true),
        ),
    ];
    return AppSelectionScope(
      active: multiSelectMode,
      selectAll: () => setState(() => selected = AppSelection.all(items)),
      canPop: !multiSelectMode,
      onPopInvokedWithResult: (didPop, result) {
        if (multiSelectMode) exitSelectMode();
      },
      child: Scaffold(
        body: AppContentWidth(
          child: SmoothCustomScrollView(
            slivers: [
              Theme(
                data: Theme.of(context).copyWith(
                  colorScheme: context.colorScheme.copyWith(
                    surface: multiSelectMode
                        ? context.colorScheme.surfaceContainer
                        : context.colorScheme.surface,
                  ),
                ),
                child: SliverAppbar(
                  leading: Tooltip(
                    message: multiSelectMode ? 'Cancel'.tl : 'Back'.tl,
                    child: IconButton(
                      onPressed: multiSelectMode ? exitSelectMode : context.pop,
                      icon: Icon(
                        multiSelectMode
                            ? PhosphorIconsRegular.x
                            : PhosphorIconsRegular.arrowLeft,
                      ),
                    ),
                  ),
                  title: Text(
                    multiSelectMode
                        ? selectedWorksTitle(selected.keys)
                        : 'Watch Later'.tl,
                  ),
                  actions: multiSelectMode ? selectActions : normalActions,
                ),
              ),
              if (items.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: AppEmptyView(
                    text: 'Nothing to watch later'.tl,
                    icon: PhosphorIconsRegular.clock,
                  ),
                )
              else
                SliverGridComics(
                  comics: items,
                  selections: selected,
                  onLongPressed: null,
                  onTap: (c, heroID) {
                    var item = c as WatchLaterItem;
                    if (!multiSelectMode && !AppSelection.modifier) {
                      openWatchLater(item, heroID);
                      return;
                    }
                    setState(() {
                      multiSelectMode = _selection.toggle(
                        selected,
                        items,
                        item,
                      );
                    });
                  },
                  // The tile menu has an entry to take it off.
                  badgeBuilder: (c) =>
                      ComicType.fromKey(c.sourceKey).sourceName,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
