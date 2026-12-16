import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/pages/bangumi/bangumi_trending_page.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/global_state.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/comic_source_page.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/translations.dart';

class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key});

  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage>
    with TickerProviderStateMixin, AutomaticKeepAliveClientMixin<ExplorePage> {
  late TabController controller;

  bool showFB = true;

  double location = 0;

  late List<String> pages;

  static const bangumiPage = '__bangumi_trending__';
  final trendingKey = GlobalKey<BangumiTrendingPageState>();

  List<String> withBangumi(List<String> values) => [
    if (ComicSource.enabled().any((s) => s.isVideoSource)) bangumiPage,
    ...values,
  ];

  void onSettingsChanged() {
    var explorePages = List<String>.from(appdata.settings["explore_pages"]);
    var all = ComicSource.enabled()
        .map((e) => e.explorePages)
        .expand((e) => e.map((e) => e.title))
        .toList();
    explorePages = withBangumi(
      explorePages.where((e) => all.contains(e)).toList(),
    );
    if (!pages.isEqualTo(explorePages)) {
      setState(() {
        pages = explorePages;
        controller.dispose();
        controller = TabController(
          length: pages.length,
          vsync: this,
        );
      });
    }
  }

  _SingleExplorePageState? get _currentExplorePageState {
    final page = controller.index;
    if (page < 0 || page >= pages.length) return null;
    final currentPageId = pages[page];
    return GlobalState.findOrNull<_SingleExplorePageState>(currentPageId);
  }

  void onNaviItemTapped(int index) {
    if (index == 2 && pages.isNotEmpty) {
      final page = controller.index;
      if (page < 0 || page >= pages.length) return;
      if (pages[page] == bangumiPage) {
        trendingKey.currentState?.toTop();
        return;
      }
      final state = _currentExplorePageState;
      if (state == null) return;
      state.toTop();
    }
  }

  void addPage() {
    showSubPage(App.rootContext, setExplorePagesWidget());
  }

  NaviPaneState? naviPane;

  @override
  void initState() {
    pages = List<String>.from(appdata.settings["explore_pages"]);
    var all = ComicSource.enabled()
        .map((e) => e.explorePages)
        .expand((e) => e.map((e) => e.title))
        .toList();
    pages = withBangumi(pages.where((e) => all.contains(e)).toList());
    controller = TabController(
      length: pages.length,
      vsync: this,
    );
    appdata.settings.addListener(onSettingsChanged);
    NaviPane.of(context).addNaviItemTapListener(onNaviItemTapped);
    super.initState();
  }

  @override
  void didChangeDependencies() {
    naviPane = NaviPane.of(context);
    super.didChangeDependencies();
  }

  @override
  void dispose() {
    controller.dispose();
    appdata.settings.removeListener(onSettingsChanged);
    naviPane?.removeNaviItemTapListener(onNaviItemTapped);
    super.dispose();
  }

  void refresh() {
    if (pages.isEmpty) return;
    final page = controller.index;
    if (page < 0 || page >= pages.length) return;
    if (pages[page] == bangumiPage) {
      trendingKey.currentState?.refresh();
      return;
    }
    final state = _currentExplorePageState;
    if (state == null) return;
    state.refresh();
  }

  Widget buildFAB() => Material(
    color: Colors.transparent,
    child: FloatingActionButton.small(
      key: const Key("FAB"),
      onPressed: refresh,
      tooltip: "Refresh".tl,
      child: const Icon(PhosphorIconsRegular.arrowClockwise),
    ),
  );

  Tab buildTab(String i) {
    if (i == bangumiPage) return Tab(text: 'Trending anime'.tl, key: Key(i));
    var comicSource = ComicSource.enabled()
        .firstWhere((e) => e.explorePages.any((e) => e.title == i));
    return Tab(text: i.ts(comicSource.key), key: Key(i));
  }

  Widget buildBody(String i) => Material(
    child: i == bangumiPage
        ? BangumiTrendingPage(key: trendingKey)
        : Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1200),
              child: _SingleExplorePage(i, key: PageStorageKey(i)),
            ),
          ),
  );

  Widget buildEmpty() {
    var msg = "No Explore Pages".tl;
    msg += '\n';
    VoidCallback onTap;
    if (ComicSource.enabled().isEmpty) {
      msg += (ComicSource.isEmpty
          ? "Please add some sources"
          : "Please enable a source").tl;
      onTap = () {
        context.to(() => ComicSourcePage());
      };
    } else {
      msg += "Please check your settings".tl;
      onTap = addPage;
    }
    return Center(
      child: SingleChildScrollView(
        child: AppEmptyView(
          icon: PhosphorIconsRegular.compass,
          text: msg,
          action: FilledButton.tonal(onPressed: onTap, child: Text("Manage".tl)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (pages.isEmpty) {
      return buildEmpty();
    }

    Widget tabBar = Material(
      child: AppTabBar(
        key: PageStorageKey(pages.toString()),
        tabs: pages.map((e) => buildTab(e)).toList(),
        controller: controller,
        actionButton: TabActionButton(
          icon: const Icon(PhosphorIconsRegular.plus),
          text: "Add".tl,
          onPressed: addPage,
        ),
      ),
    ).paddingTop(context.padding.top);

    return Stack(
      children: [
        Positioned.fill(
          child: Column(
            children: [
              tabBar,
              Expanded(
                child: NotificationListener<ScrollNotification>(
                  onNotification: (notifications) {
                    if (notifications.metrics.axis == Axis.horizontal) {
                      if (!showFB) {
                        setState(() {
                          showFB = true;
                        });
                      }
                      return true;
                    }

                    var current = notifications.metrics.pixels;
                    var overflow = notifications.metrics.outOfRange;
                    if (current > location && current != 0 && showFB) {
                      setState(() {
                        showFB = false;
                      });
                    } else if ((current < location - 50 || current == 0) &&
                        !showFB) {
                      setState(() {
                        showFB = true;
                      });
                    }
                    if ((current > location || current < location - 50) &&
                        !overflow) {
                      location = current;
                    }
                    return false;
                  },
                  child: MediaQuery.removePadding(
                    context: context,
                    removeTop: true,
                    child: TabBarView(
                      controller: controller,
                      children: pages.map((e) => buildBody(e)).toList(),
                    ),
                  ),
                ),
              )
            ],
          ),
        ),
        Positioned(
          right: 16,
          bottom: context.padding.bottom + AppSpacing.lg,
          child: AnimatedSwitcher(
            duration: AppDuration.motion(context, AppDuration.fast),
            reverseDuration: AppDuration.motion(context, AppDuration.dismiss),
            switchInCurve: AppCurves.panel,
            switchOutCurve: AppCurves.fade,
            child: showFB ? buildFAB() : const SizedBox(),
            transitionBuilder: (widget, animation) {
              var tween = Tween<Offset>(
                  begin: const Offset(0, 0.25), end: Offset.zero);
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: tween.animate(animation),
                  child: widget,
                ),
              );
            },
          ),
        )
      ],
    );
  }

  @override
  bool get wantKeepAlive => true;
}

class _SingleExplorePage extends StatefulWidget {
  const _SingleExplorePage(this.title, {super.key});

  final String title;

  @override
  State<_SingleExplorePage> createState() => _SingleExplorePageState();
}

class _SingleExplorePageState extends AutomaticGlobalState<_SingleExplorePage>
    with AutomaticKeepAliveClientMixin<_SingleExplorePage> {
  late final ExplorePageData data;

  late final String comicSourceKey;

  bool _wantKeepAlive = true;

  var scrollController = ScrollController();

  VoidCallback? refreshHandler;

  void onSettingsChanged() {
    var explorePages = appdata.settings["explore_pages"];
    if (!explorePages.contains(widget.title)) {
      _wantKeepAlive = false;
      updateKeepAlive();
    }
  }

  @override
  void initState() {
    super.initState();
    for (var source in ComicSource.enabled()) {
      for (var d in source.explorePages) {
        if (d.title == widget.title) {
          data = d;
          comicSourceKey = source.key;
          return;
        }
      }
    }
    appdata.settings.addListener(onSettingsChanged);
    throw "Explore Page ${widget.title} Not Found!";
  }

  @override
  void dispose() {
    appdata.settings.removeListener(onSettingsChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (data.loadMultiPart != null) {
      return MultiPartExplorePage(
        key: const PageStorageKey("comic_list"),
        data: data,
        controller: scrollController,
        comicSourceKey: comicSourceKey,
        refreshHandlerCallback: (c) {
          refreshHandler = c;
        },
      );
    } else if (data.loadPage != null || data.loadNext != null) {
      return ComicList(
        enablePageStorage: true,
        loadingFooter: const SliverListFooter.linear(),
        loadPage: data.loadPage,
        loadNext: data.loadNext,
        key: const PageStorageKey("comic_list"),
        controller: scrollController,
        refreshHandlerCallback: (c) {
          refreshHandler = c;
        },
      );
    } else if (data.loadMixed != null) {
      return _MixedExplorePage(
        data,
        comicSourceKey,
        key: const PageStorageKey("comic_list"),
        controller: scrollController,
        refreshHandlerCallback: (c) {
          refreshHandler = c;
        },
      );
    } else {
      return AppEmptyView(text: "Nothing here".tl);
    }
  }

  @override
  Object? get key => widget.title;

  @override
  void refresh() {
    refreshHandler?.call();
  }

  @override
  bool get wantKeepAlive => _wantKeepAlive;

  void toTop() {
    if (scrollController.hasClients) {
      AppMotion.scrollTo(
        context,
        scrollController,
        scrollController.position.minScrollExtent,
      );
    }
  }
}

class _MixedExplorePage extends StatefulWidget {
  const _MixedExplorePage(this.data, this.sourceKey,
      {super.key, this.controller, required this.refreshHandlerCallback});

  final ExplorePageData data;

  final String sourceKey;

  final ScrollController? controller;

  final void Function(VoidCallback c) refreshHandlerCallback;

  @override
  State<_MixedExplorePage> createState() => _MixedExplorePageState();
}

class _MixedExplorePageState
    extends MultiPageLoadingState<_MixedExplorePage, Object> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.refreshHandlerCallback(refresh);
  }

  void refresh() {
    reset();
  }

  @override
  Widget buildLoading(BuildContext context) => const ComicGridPlaceholder();

  Iterable<Widget> buildSlivers(BuildContext context, List<Object> data) sync* {
    List<Comic> cache = [];
    for (var part in data) {
      if (part is ExplorePagePart) {
        if (cache.isNotEmpty) {
          yield SliverGridComics(
            comics: (cache),
          );
          cache = [];
        }
        yield* _buildExplorePagePart(part, widget.sourceKey);
      } else {
        cache.addAll(part as List<Comic>);
      }
    }
    if (cache.isNotEmpty) {
      yield SliverGridComics(
        comics: (cache),
      );
    }
  }

  @override
  Widget buildContent(BuildContext context, List<Object> data) {
    return SmoothCustomScrollView(
      controller: widget.controller,
      slivers: [
        ...buildSlivers(context, data),
        buildListFooter(context, loading: const SliverListFooter.linear()),
      ],
    );
  }

  @override
  Future<Res<List<Object>>> loadData(int page) async {
    var res = await widget.data.loadMixed!(page);
    if (res.error) {
      return res;
    }
    for (var element in res.data) {
      if (element is! ExplorePagePart && element is! List<Comic>) {
        Log.error("Explore", "function loadMixed return invalid data");
        return Res.error("The source returned invalid data".tl);
      }
    }
    return res;
  }
}

Iterable<Widget> _buildExplorePagePart(
    ExplorePagePart part, String sourceKey) sync* {
  Widget buildTitle(ExplorePagePart part) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 12, 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                part.title,
                style: ts.s18.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            if (part.viewMore != null)
              TextButton.icon(
                onPressed: () {
                  var context = App.mainNavigatorKey!.currentContext!;
                  part.viewMore!.jump(context);
                },
                label: Text("View more".tl),
                icon: const Icon(PhosphorIconsRegular.caretRight, size: 20),
                iconAlignment: IconAlignment.end,
              ),
          ],
        ),
      ),
    );
  }

  Widget buildComics(ExplorePagePart part) {
    return SliverGridComics(comics: part.comics);
  }

  yield buildTitle(part);
  yield buildComics(part);
}

class MultiPartExplorePage extends StatefulWidget {
  const MultiPartExplorePage({
    super.key,
    required this.data,
    required this.controller,
    required this.comicSourceKey,
    required this.refreshHandlerCallback,
  });

  final ExplorePageData data;

  final ScrollController controller;

  final String comicSourceKey;

  final void Function(VoidCallback c) refreshHandlerCallback;

  @override
  State<MultiPartExplorePage> createState() => _MultiPartExplorePageState();
}

class _MultiPartExplorePageState extends State<MultiPartExplorePage> {
  Future<Res<List<ExplorePagePart>>>? _pending;
  Res<List<ExplorePagePart>>? _result;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.refreshHandlerCallback(refresh);
    if (_initialized) return;
    _initialized = true;
    final saved = PageStorage.of(context).readState(context);
    if (saved is Res<List<ExplorePagePart>>) {
      _result = saved;
    } else {
      _load();
    }
  }

  void refresh() {
    setState(() => _result = null);
    PageStorage.of(context).writeState(context, null);
    _load();
  }

  Future<void> _load() async {
    final request = Future.sync(widget.data.loadMultiPart!);
    _pending = request;
    Res<List<ExplorePagePart>> result;
    try {
      result = await request;
    } catch (error) {
      result = Res.error(error.toString(), errorCause: error);
    }
    if (!mounted || _pending != request) return;
    _pending = null;
    setState(() => _result = result);
    PageStorage.of(context).writeState(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    if (result == null) return const ComicGridPlaceholder();
    if (result.error) {
      return AppErrorView(
        message: result.errorMessage!,
        cause: result.errorCause,
        retry: refresh,
      );
    }
    return SmoothCustomScrollView(
      key: const PageStorageKey('scroll'),
      controller: widget.controller,
      slivers: _buildPage(result.data).toList(),
    );
  }

  Iterable<Widget> _buildPage(List<ExplorePagePart> parts) sync* {
    for (var part in parts) {
      yield* _buildExplorePagePart(part, widget.comicSourceKey);
    }
  }
}
