import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/pages/ranking_page.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/translations.dart';

import 'comic_source_page.dart';

class CategoriesPage extends StatefulWidget {
  const CategoriesPage({super.key});

  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage>
    with TickerProviderStateMixin, AutomaticKeepAliveClientMixin<CategoriesPage>
    implements SessionParticipant {
  @override
  SessionMap get updateLocation => {'tab': controller.index};

  var categories = <String>[];

  late TabController controller;

  List<String> configuredCategories() {
    final available = ComicSource.enabled()
        .map((source) => source.categoryData?.key)
        .whereType<String>()
        .toSet();
    return List.from(
      appdata.settings['categories'],
    ).whereType<String>().where(available.contains).toSet().toList();
  }

  void onSourcesChanged() => onSettingsChanged(sourcesChanged: true);

  void onSettingsChanged({bool sourcesChanged = false}) {
    final next = configuredCategories();
    if (!next.isEqualTo(categories)) {
      setState(() {
        categories = next;
        controller.dispose();
        controller = TabController(length: categories.length, vsync: this);
      });
    } else if (sourcesChanged) {
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    categories = configuredCategories();
    ComicSourceManager().addListener(onSourcesChanged);
    appdata.settings.addListener(onSettingsChanged);
    controller = TabController(
      initialIndex: ((RestoredLocation.of(context)['tab'] as int?) ?? 0).clamp(
        0,
        categories.isEmpty ? 0 : categories.length - 1,
      ),
      length: categories.length,
      vsync: this,
    );
  }

  void addPage() {
    showSubPage(App.rootContext, setCategoryPagesWidget());
  }

  @override
  void dispose() {
    controller.dispose();
    ComicSourceManager().removeListener(onSourcesChanged);
    appdata.settings.removeListener(onSettingsChanged);
    super.dispose();
  }

  Widget buildEmpty() {
    var msg = "No Category Pages".tl;
    msg += '\n';
    VoidCallback onTap;
    if (ComicSource.enabled().isEmpty) {
      msg +=
          (ComicSource.isEmpty
                  ? "Please add some sources"
                  : "Please enable a source")
              .tl;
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
          icon: PhosphorIconsRegular.shapes,
          text: msg,
          action: FilledButton.tonal(
            onPressed: onTap,
            child: Text("Manage".tl),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (categories.isEmpty) {
      return buildEmpty();
    }

    return Material(
      child: Column(
        children: [
          AppTabBar(
            controller: controller,
            key: const PageStorageKey('category-tabs'),
            rememberTabByKey: true,
            tabs: categories.map((e) {
              String title = e;
              try {
                title = getCategoryDataWithKey(e).title;
              } catch (e) {
                //
              }
              return Tab(text: title, key: Key(e));
            }).toList(),
            actionButton: TabActionButton(
              icon: const Icon(PhosphorIconsRegular.slidersHorizontal),
              text: "Manage".tl,
              onPressed: addPage,
            ),
          ).paddingTop(context.padding.top),
          Expanded(
            child: WheelTabBarView(
              controller: controller,
              children: [
                for (final id in categories)
                  _CategoryPage(id, key: PageStorageKey('category-$id')),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;
}

typedef ClickTagCallback = void Function(String, String?);

class _CategoryPage extends StatefulWidget {
  const _CategoryPage(this.category, {super.key});
  final String category;

  @override
  State<_CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends State<_CategoryPage>
    with
        MainPageScroll<_CategoryPage>,
        AutomaticKeepAliveClientMixin<_CategoryPage> {
  String get category => widget.category;
  @override
  bool get wantKeepAlive => true;
  @override
  int get navigationIndex => 3;
  @override
  bool get activeTab {
    final parent = context.findAncestorStateOfType<_CategoriesPageState>();
    return parent != null &&
        parent.categories.elementAtOrNull(parent.controller.index) == category;
  }

  CategoryData get data => getCategoryDataWithKey(category);

  String findComicSourceKey() {
    for (var source in ComicSource.enabled()) {
      if (source.categoryData?.key == category) {
        return source.key;
      }
    }
    return "";
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final children = <Widget>[];
    if (data.enableRankingPage || data.buttons.isNotEmpty) {
      children.add(
        SectionCard(
          icon: PhosphorIconsRegular.ranking,
          title: data.title.tl,
          body: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (data.enableRankingPage)
                buildTag("Ranking".tl, () {
                  context.to(() => RankingPage(categoryKey: data.key));
                }, highlighted: true),
              for (var button in data.buttons)
                buildTag(button.label.tl, button.onTap),
            ],
          ),
        ),
      );
    }
    for (var part in data.categories) {
      Widget buildPart(VoidCallback? refresh) {
        return SectionCard(
          icon: PhosphorIconsRegular.tag,
          dense: true,
          title: part.title.tl,
          actions: [
            if (refresh != null)
              IconButton(
                tooltip: "Refresh".tl,
                onPressed: refresh,
                icon: const Icon(PhosphorIconsRegular.arrowClockwise),
              ),
          ],
          body: buildTags(part.categories),
        );
      }

      if (part.enableRandom) {
        children.add(
          StatefulBuilder(
            builder: (context, updater) => buildPart(() => updater(() {})),
          ),
        );
      } else {
        children.add(buildPart(null));
      }
    }
    // Top aligned: a short category list should not float in the middle.
    // Keep SingleChildScrollView filling the TabBarView viewport so blank
    // space below the cards (and beside them on wide screens) participates
    // in vertical scrolling and TabBarView horizontal swipe hit-testing.
    final content = Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1200),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
    final padding = EdgeInsets.only(
      top: 8,
      bottom: context.padding.bottom + 16,
    );
    return SingleChildScrollView(
      controller: scrollController,
      padding: padding,
      child: content,
    );
  }

  Widget buildTags(List<CategoryItem> categories) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: categories.map(buildCategory).toList(),
    );
  }

  Widget buildCategory(CategoryItem c) {
    return buildTag(c.label, () {
      var context = App.mainNavigatorKey!.currentContext!;
      c.target.jump(context);
    });
  }

  Widget buildTag(
    String label,
    VoidCallback onClick, {
    bool highlighted = false,
  }) {
    return AppTag(label: label, onTap: onClick, highlighted: highlighted);
  }

  bool get enableTranslation => App.locale.languageCode == 'zh';
}
