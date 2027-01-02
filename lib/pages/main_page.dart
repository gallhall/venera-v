import 'dart:async';
import 'package:flutter/material.dart';
import 'package:venera/foundation/app_page_route.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/pages/aggregated_search_page.dart';
import 'package:venera/pages/bangumi/bangumi_calendar_page.dart';
import 'package:venera/pages/bangumi/bangumi_search_page.dart';
import 'package:venera/pages/bangumi/bangumi_subject_page.dart';
import 'package:venera/pages/bangumi/bangumi_trending_page.dart';
import 'package:venera/pages/bangumi/anime_cache_page.dart';
import 'package:venera/pages/category_comics_page.dart';
import 'package:venera/pages/ranking_page.dart';
import 'package:venera/pages/comic_details_page/comic_page.dart';
import 'package:venera/pages/comic_source_page.dart';
import 'package:venera/pages/downloading_page.dart';
import 'package:venera/pages/follow_updates_page.dart';
import 'package:venera/pages/history_page.dart';
import 'package:venera/pages/image_favorites_page/image_favorites_page.dart';
import 'package:venera/pages/local_comics_page.dart';
import 'package:venera/pages/reader/reader.dart';
import 'package:venera/pages/reading_stats_page.dart';
import 'package:venera/pages/search_result_page.dart';
import 'package:venera/pages/source_health_page.dart';
import 'package:venera/pages/sync_page.dart';
import 'package:venera/pages/watch_later_page.dart';
import 'package:venera/pages/video/video_player_page.dart';

import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/pages/categories_page.dart';
import 'package:venera/pages/search_page.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

import '../components/components.dart';
import '../foundation/app.dart';
import 'explore_page.dart';
import 'favorites/favorites_page.dart';
import 'home_page.dart';
part 'update_navigation.dart';

class MainPage extends StatefulWidget {
  const MainPage({super.key});

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> {
  late final NaviObserver _observer;

  GlobalKey<NavigatorState>? _navigatorKey;

  void to(Widget Function() widget, {bool preventDuplicate = false}) async {
    if (preventDuplicate) {
      var page = widget();
      if ("/${page.runtimeType}" == _observer.routes.last.toString()) return;
    }
    _navigatorKey!.currentContext!.to(widget);
  }

  void back() {
    _navigatorKey!.currentContext!.pop();
  }

  @override
  void initState() {
    _observer = NaviObserver();
    _navigatorKey = GlobalKey();
    App.mainNavigatorKey = _navigatorKey;
    index = int.tryParse(appdata.settings['initialPage'].toString()) ?? 0;
    super.initState();
    _observer.addListener(UpdateSession.offerWhenReady);
    UpdateSession.snapshot = () => _snapshot(index, _observer);
    UpdateSession.inReader = () => _immersive(_observer);
    final saved = UpdateSession.take();
    if (saved != null) {
      final tab = saved['index'];
      if (tab is int && tab >= 0 && tab < _pages.length) index = tab;
      if (saved['base'] case SessionMap data) {
        _pages[index] = RestoredLocation(data: data, child: _pages[index]);
      }
      // Let both navigators report their initial back handling before
      // restoring. Otherwise the startup notification can mask the new stack.
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await WidgetsBinding.instance.endOfFrame;
        if (mounted && _observer.routes.length == 1) {
          _restore(_observer, saved, context);
        }
      });
    }
  }

  @override
  void dispose() {
    _observer.removeListener(UpdateSession.offerWhenReady);
    if (App.mainNavigatorKey == _navigatorKey) {
      UpdateSession.snapshot = null;
      UpdateSession.inReader = null;
      App.mainNavigatorKey = null;
    }
    super.dispose();
  }

  final _pages = <Widget>[
    const HomePage(),
    const FavoritesPage(key: PageStorageKey('favorites')),
    const ExplorePage(key: PageStorageKey('explore')),
    const CategoriesPage(key: PageStorageKey('categories')),
  ];

  var index = 0;

  @override
  Widget build(BuildContext context) {
    return NaviPane(
      initialPage: index,
      observer: _observer,
      navigatorKey: _navigatorKey!,
      paneItems: [
        PaneItemEntry(
          label: 'Home'.tl,
          icon: PhosphorIconsRegular.house,
          activeIcon: PhosphorIconsFill.house,
        ),
        PaneItemEntry(
          label: 'Favorites'.tl,
          icon: PhosphorIconsRegular.bookmarksSimple,
          activeIcon: PhosphorIconsFill.bookmarksSimple,
        ),
        PaneItemEntry(
          label: 'Explore'.tl,
          icon: PhosphorIconsRegular.compass,
          activeIcon: PhosphorIconsFill.compass,
        ),
        PaneItemEntry(
          label: 'Categories'.tl,
          icon: PhosphorIconsRegular.shapes,
          activeIcon: PhosphorIconsFill.shapes,
        ),
      ],
      onPageChanged: (i) {
        setState(() {
          index = i;
        });
      },
      paneActions: [
        if (index != 0)
          PaneActionEntry(
            icon: PhosphorIconsRegular.magnifyingGlass,
            label: "Search".tl,
            onTap: () {
              to(() => const SearchPage(), preventDuplicate: true);
            },
          ),
        PaneActionEntry(
          icon: PhosphorIconsRegular.gearSix,
          label: "Settings".tl,
          onTap: () {
            to(() => const SettingsPage(), preventDuplicate: true);
          },
        ),
      ],
      pageBuilder: (index) {
        return _pages[index];
      },
    );
  }
}
