part of 'main_page.dart';

// Stable identifiers survive obfuscation and class renames. Only reconstruct
// routes that can be opened without replaying an action or a form submission.
final _destinations = <Type, (String, Widget Function())>{
  HistoryPage: ('history', () => const HistoryPage()),
  LocalComicsPage: ('local', () => const LocalComicsPage()),
  WatchLaterPage: ('later', () => const WatchLaterPage()),
  FollowUpdatesPage: ('updates', () => const FollowUpdatesPage()),
  ImageFavoritesPage: ('images', () => const ImageFavoritesPage()),
  ReadingStatsPage: ('stats', () => const ReadingStatsPage()),
  SyncPage: ('sync', () => const SyncPage()),
  ComicSourcePage: ('sources', () => const ComicSourcePage()),
  SourceHealthPage: ('health', () => const SourceHealthPage()),

  BangumiCalendarPage: ('calendar', () => const BangumiCalendarPage()),
  BangumiTrendingPage: ('trending', () => const BangumiTrendingPage()),
};

BuildContext? _tree(Route route) =>
    route is ModalRoute && route.isActive ? route.subtreeContext : null;

void _walk(BuildContext parent, void Function(Element) visit) {
  parent.visitChildElements((e) {
    final w = e.widget;
    if (w is Navigator ||
        w is Offstage && w.offstage ||
        w is IgnorePointer && w.ignoring && w.child is TickerMode) {
      return;
    }
    visit(e);
    _walk(e, visit);
  });
}

bool _immersive(NaviObserver observer) {
  bool found = false;
  for (final route in [
    observer.routes.lastOrNull,
    UpdateSession.root.routes.lastOrNull,
  ]) {
    if (route == null) continue;
    final context = _tree(route);
    if (context != null) {
      _walk(context, (e) {
        if (e.widget is Reader || e.widget is VideoPlayerPage) found = true;
      });
    }
  }
  return found;
}

SessionMap _snapshot(int index, NaviObserver observer) {
  final routes = <SessionMap>[];
  SessionMap? base;
  for (final route in [
    ...observer.routes,
    ...UpdateSession.root.routes.skip(1),
  ]) {
    final context = _tree(route);
    if (context == null || route is! PageRoute && route is! SubPageRoute) {
      continue;
    }
    final isBase = route == observer.routes.firstOrNull;
    try {
      final data = _capture(context, isBase ? index : null);
      if (isBase) {
        base = data;
        continue;
      }
      if (data['kind'] == null) continue;
      data['panel'] = route is SubPageRoute;
      data['root'] = route.navigator == App.rootNavigatorKey.currentState;
      routes.add(data);
    } catch (e, s) {
      Log.error('Capture page', e, s);
    }
  }
  return {
    'index': index,
    'base': base,
    'routes': routes.skip(routes.length > 16 ? routes.length - 16 : 0).toList(),
  };
}

SessionMap _capture(BuildContext context, int? tab) {
  final data = <String, dynamic>{};
  BuildContext? scope = tab == null ? context : null;
  if (tab != null) {
    final type = [HomePage, FavoritesPage, ExplorePage, CategoriesPage][tab];
    _walk(context, (e) {
      if (e.widget.runtimeType == type) scope = e;
    });
  }
  if (scope == null) return data;
  void identify(Element e) {
    final w = e.widget;
    final state = e is StatefulElement ? e.state : null;
    if (state is SessionParticipant &&
        data['kind'] == null &&
        (tab == null || scope == e)) {
      data.addAll((state as SessionParticipant).updateLocation);
    }
    if (tab != null || data['kind'] != null) return;
    if (w is DownloadingPage) {
      data.addAll({
        'kind': 'downloads',
        'subject': w.initialSubjectId,
        'groupKey': w.initialGroupKey,
        'episode': w.initialEpisodeId,
        'chapter': w.initialChapterId,
      });
    } else if (w is AnimeCachePage) {
      data.addAll({
        'kind': 'cache',
        'subject': w.subjectId,
        'groupKey': w.groupKey,
        'title': w.title,
        'episode': w.initialEpisodeId,
      });
    } else if (w is ComicPage) {
      data.addAll({
        'kind': 'details',
        'id': w.id,
        'source': w.sourceKey,
        'title': w.title,
      });
    } else if (w is BangumiSubjectPage) {
      data.addAll({'kind': 'subject', 'subject': w.subjectId});
    } else if (_destinations.containsKey(w.runtimeType)) {
      data['kind'] = _destinations[w.runtimeType]!.$1;
    } else if (w is AboutSettings ||
        w is AppearanceSettings ||
        w is AppSettings ||
        w is ReaderSettingsPage ||
        w is ExploreSettings ||
        w is NetworkSettings ||
        w is LocalFavoritesSettings ||
        w is DanmakuSettings ||
        w is WebdavSettings ||
        w is DebugPage) {
      data.addAll({'kind': 'setting', 'name': settingName(w)});
    }
  }

  identify(scope as Element);
  _walk(scope!, (e) {
    identify(e);
    if (e is StatefulElement && e.state is ComicListState) {
      final list = e.state as ComicListState;
      data['listPage'] = list.sessionPage;
    }
  });
  if (data['kind'] == 'reader' || data['kind'] == 'video') return data;
  final scroll = _scrollable(scope!);
  if (scroll != null) {
    data['offset'] = scroll.position.pixels;
    double best = double.infinity;
    _walk(scroll.context, (e) {
      final tile = e.widget;
      if (tile is! ComicTile) return;
      final y = _tileOffset(e, scroll);
      if (y == null || y.abs() >= best) return;
      best = y.abs();
      data['anchor'] = [tile.comic.sourceKey, tile.comic.id, y];
    });
  }
  return data;
}

double? _tileOffset(Element element, ScrollableState scroll) {
  final box = element.findRenderObject();
  final parent = scroll.context.findRenderObject();
  if (box is! RenderBox || !box.hasSize || parent == null || !box.attached) {
    return null;
  }
  final y = box.localToGlobal(Offset.zero, ancestor: parent).dy;
  return y.isFinite &&
          y + box.size.height > 0 &&
          y < scroll.position.viewportDimension
      ? y
      : null;
}

ScrollableState? _scrollable(BuildContext scope) {
  ScrollableState? best;
  double score = 0;
  _walk(scope, (e) {
    if (e is! StatefulElement || e.state is! ScrollableState) return;
    final state = e.state as ScrollableState;
    final p = state.position;
    if (!p.hasPixels ||
        !p.hasContentDimensions ||
        p.axis != Axis.vertical ||
        p.maxScrollExtent <= 0) {
      return;
    }
    final box = e.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return;
    final size = box.size;
    final left = box.localToGlobal(Offset.zero).dx;
    if (left + size.width <= 0 ||
        left >=
            View.of(scope).physicalSize.width /
                View.of(scope).devicePixelRatio) {
      return;
    }
    final area = size.width * size.height;
    if (area > score) {
      score = area;
      best = state;
    }
  });
  return best;
}

Widget? _openSaved(SessionMap data) {
  final source = data['source'] as String?;
  final id = data['id'] as String?;
  final query = data['query'] as String? ?? '';
  final options = (data['options'] as List?)?.cast<String>().toList();
  final kind = data['kind'];
  switch (kind) {
    case 'downloads':
      return DownloadingPage(
        initialSubjectId: data['subject'],
        initialGroupKey: data['groupKey'],
        initialEpisodeId: data['episode'],
        initialChapterId: data['chapter'],
      );
    case 'cache':
      return AnimeCachePage(
        title: data['title'],
        subjectId: data['subject'],
        groupKey: data['groupKey'],
        initialEpisodeId: data['episode'],
      );
    case 'search':
      return const SearchPage();
    case 'results':
      if (source == null ||
          !ComicSource.enabled().any(
            (s) => s.key == source && s.searchPageData != null,
          )) {
        return null;
      }
      return SearchResultPage(text: query, sourceKey: source, options: options);
    case 'aggregate':
      return AggregatedSearchPage(
        keyword: query,
        videoOnly: data['video'] == true,
      );
    case 'animeSearch':
      return BangumiSearchPage(keyword: query);
    case 'subject':
      return BangumiSubjectPage(subjectId: data['subject']);
    case 'settings':
      return const SettingsPage();
    case 'setting':
      return restoredSetting(data['name']);
    case 'category':
    case 'ranking':
      final key = data['key'];
      final cat = ComicSource.enabled()
          .where((s) => s.categoryData?.key == key)
          .firstOrNull
          ?.categoryComicsData;
      if (cat == null) return null;
      if (kind == 'ranking') {
        return cat.rankingData == null ? null : RankingPage(categoryKey: key);
      }
      return CategoryComicsPage(
        category: data['category'],
        categoryKey: key,
        param: data['param'],
        options: options,
      );
    case 'details':
    case 'reader':
    case 'video':
      if (id == null || source == null) return null;
      final online = ComicSource.find(source);
      if (online?.isEnabled != true &&
          LocalManager().find(id, ComicType.fromKey(source)) == null) {
        return null;
      }
      if (kind == 'details') {
        return ComicPage(id: id, sourceKey: source, title: data['title']);
      }
      return ReaderWithLoading(
        id: id,
        sourceKey: source,
        initialGroup: data['group'],
        initialEp: data['ep'],
        initialPage: data['page'],
        position: kind == 'video'
            ? Duration(milliseconds: data['milliseconds'])
            : null,
      );
    default:
      return _destinations.values.where((e) => e.$1 == kind).firstOrNull?.$2();
  }
}

void _restore(NaviObserver observer, SessionMap saved, BuildContext context) {
  bool skipped = false;
  try {
    final main = App.mainNavigatorKey!.currentState!;
    final root = App.rootNavigatorKey.currentState!;
    if (UpdateSession.root.routes.length > 1) return;
    if (saved['base'] case SessionMap base) {
      _restoreOffset(observer.routes.first, base);
    }
    for (final data in (saved['routes'] as List).whereType<SessionMap>().take(
      16,
    )) {
      Widget? page;
      try {
        page = _openSaved(data);
      } catch (e, s) {
        Log.error('Reopen saved page', e, s);
      }
      if (page == null) {
        skipped = true;
        continue;
      }
      final child = RestoredLocation(data: data, child: page);
      final nav = data['root'] == true || page is ReaderWithLoading
          ? root
          : main;
      final Route<void> route = data['panel'] == true
          ? SubPageRoute<void>(child, transitionDuration: Duration.zero)
          : AppPageRoute<void>(builder: (_) => child);
      nav.push(route);
      _restoreOffset(route, data);
    }
  } catch (e, s) {
    skipped = true;
    Log.error('Reopen update session', e, s);
  }
  if (skipped && context.mounted) {
    context.showMessage(message: 'Some pages are no longer available.'.tl);
  }
}

// Wait for asynchronous data and lazy pagination. Stop on user input.
void _restoreOffset(Route route, SessionMap data) {
  final target = data['offset'];
  if (target is! num || !target.isFinite || target <= 0) return;
  int tries = 0;
  double? last;
  Timer.periodic(const Duration(milliseconds: 180), (timer) {
    if (!route.isActive || ++tries > 40) {
      timer.cancel();
      return;
    }
    final context = _tree(route);
    if (context == null) return;
    final scroll = _scrollable(context);
    if (scroll == null) return;
    final p = scroll.position;
    if (p.isScrollingNotifier.value ||
        last != null && (p.pixels - last!).abs() > 2) {
      timer.cancel();
      return;
    }
    double? anchor;
    if (data['anchor'] case [String source, String id, num y]) {
      _walk(scroll.context, (e) {
        final tile = e.widget;
        if (tile is ComicTile &&
            tile.comic.id == id &&
            tile.comic.sourceKey == source) {
          final dy = _tileOffset(e, scroll);
          if (dy != null) anchor = p.pixels + dy - y;
        }
      });
    }
    final next = (anchor ?? target).toDouble().clamp(
      p.minScrollExtent,
      p.maxScrollExtent,
    );
    if (anchor != null || last == next && next == target) timer.cancel();
    if (p.pixels != next) p.jumpTo(next);
    last = next;
  });
}
