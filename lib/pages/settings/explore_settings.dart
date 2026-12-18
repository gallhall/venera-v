part of 'settings_page.dart';

class ExploreSettings extends StatefulWidget {
  const ExploreSettings({super.key});

  @override
  State<ExploreSettings> createState() => _ExploreSettingsState();
}

class _ExploreSettingsState extends State<ExploreSettings> {
  @override
  Widget build(BuildContext context) {
    return AppContentWidth(maxWidth: 800, child: SmoothCustomScrollView(
      slivers: [
        SliverAppbar(title: Text("Explore and home".tl)),
        _SettingsGroup(
          children: [
            _SelectSetting(
              item: _Item.displayModeOfComicTile,
              settingKey: "comicDisplayMode",
              optionTranslation: {
                "detailed": "Detailed".tl,
                "brief": "Brief".tl,
              },
            ),
            _SliderSetting(
              item: _Item.sizeOfComicTile,
              settingsIndex: "comicTileScale",
              interval: 0.05,
              min: 0.5,
              max: 1.5,
            ),
            _PopupWindowSetting(
              item: _Item.homeLayout,
              builder: setHomeLayoutWidget,
            ),
            _PopupWindowSetting(
              item: _Item.explorePages,
              builder: setExplorePagesWidget,
            ),
            _PopupWindowSetting(
              item: _Item.categoryPages,
              builder: setCategoryPagesWidget,
            ),
            _PopupWindowSetting(
              item: _Item.networkFavoritePages,
              builder: setFavoritesPagesWidget,
            ),
            _PopupWindowSetting(
              item: _Item.searchSources,
              builder: setSearchSourcesWidget,
            ),
            _SwitchSetting(
              item: _Item.smartSortSearchSources,
              subtitle: 'Automatically order search sources by measured speed'.tl,
              settingKey: 'smartSortSearchSources',
            ),
            _SwitchSetting(
              item: _Item.showFavoriteStatusOnComicTile,
              settingKey: "showFavoriteStatusOnTile",
            ),
            _SwitchSetting(
              item: _Item.showHistoryOnComicTile,
              settingKey: "showHistoryStatusOnTile",
            ),
            _SwitchSetting(
              item: _Item.reverseDefaultChapterOrder,
              settingKey: "reverseChapterOrder",
            ),
            _PopupWindowSetting(
              item: _Item.keywordBlocking,
              builder: () => const _ManageBlockingWordView(),
            ),
            _PopupWindowSetting(
              item: _Item.commentKeywordBlocking,
              builder: () => const _ManageBlockingCommentWordView(),
            ),
            _SelectSetting(
              item: _Item.defaultSearchTarget,
              settingKey: "defaultSearchTarget",
              optionTranslation: {
                '_aggregated_': "Aggregated".tl,
                ...((){
                  var map = <String, String>{};
                  for (var c in ComicSource.all()) {
                    if (!c.isEnabled || !c.supportsGeneralSearch) {
                      continue;
                    }
                    map[c.key] = c.name;
                  }
                  return map;
                }()),
              },
            ),
            _SelectSetting(
              item: _Item.autoLanguageFilters,
              settingKey: "autoAddLanguageFilter",
              optionTranslation: {
                'none': "None".tl,
                'chinese': "Chinese",
                'english': "English",
                'japanese': "Japanese",
              },
            ),
            _SelectSetting(
              item: _Item.initialPage,
              settingKey: "initialPage",
              optionTranslation: {
                '0': "Home Page".tl,
                '1': "Favorites Page".tl,
                '2': "Explore Page".tl,
                '3': "Categories Page".tl,
              },
            ),
            _SelectSetting(
              item: _Item.displayModeOfComicList,
              settingKey: "comicListDisplayMode",
              optionTranslation: {
                "paging": "Paging".tl,
                "Continuous": "Continuous".tl,
              },
            ),
          ],
        ),
        SliverToBoxAdapter(
          child: SizedBox(height: context.padding.bottom + 16),
        ),
      ],
    ));
  }
}

class _ManageBlockingWordView extends StatefulWidget {
  const _ManageBlockingWordView();

  @override
  State<_ManageBlockingWordView> createState() =>
      _ManageBlockingWordViewState();
}

class _ManageBlockingWordViewState extends State<_ManageBlockingWordView> {
  @override
  Widget build(BuildContext context) {
    assert(appdata.settings["blockedWords"] is List);
    return SubPage(
      title: "Keyword blocking".tl,
      actions: [
        TextButton.icon(
          icon: const Icon(PhosphorIconsRegular.plus),
          label: Text("Add".tl),
          onPressed: add,
        ),
      ],
      body: ListView.builder(
        itemCount: appdata.settings["blockedWords"].length,
        itemBuilder: (context, index) {
          return ListTile(
            title: Text(appdata.settings["blockedWords"][index]),
            trailing: IconButton(
              tooltip: 'Delete'.tl,
              color: Theme.of(context).colorScheme.error,
              icon: const Icon(PhosphorIconsRegular.trash),
              onPressed: () {
                appdata.settings["blockedWords"] =
                    List.of(appdata.settings["blockedWords"] as List)..removeAt(index);
                appdata.saveData();
                setState(() {});
              },
            ),
          );
        },
      ),
    );
  }

  void add() {
    showDialog(
      context: App.rootContext,
      builder: (context) {
        var controller = TextEditingController();
        String? error;
        return StatefulBuilder(builder: (context, setState) {
          return ContentDialog(
            title: "Add keyword".tl,
            content: TextField(
              controller: controller,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                label: Text("Keyword".tl),
                errorText: error,
              ),
              onChanged: (s) {
                if (error != null) {
                  setState(() {
                    error = null;
                  });
                }
              },
            ).paddingHorizontal(12),
            actions: [
              FilledButton(
                onPressed: () {
                  final word = controller.text.trim();
                  if (word.isEmpty) {
                    setState(() => error = "Cannot be empty".tl);
                    return;
                  }
                  if (appdata.settings["blockedWords"].contains(word)) {
                    setState(() {
                      error = "Keyword already exists".tl;
                    });
                    return;
                  }
                  appdata.settings["blockedWords"] = [
                    ...appdata.settings["blockedWords"] as List, word,
                  ];
                  appdata.saveData();
                  this.setState(() {});
                  context.pop();
                },
                child: Text("Add".tl),
              ),
            ],
          );
        });
      },
    );
  }
}

Widget setCategoryPagesWidget() {
  var pages = <String, String>{};
  for (var c in ComicSource.all()) {
    if (c.categoryData != null) {
      pages[c.categoryData!.key] = c.categoryData!.title;
    }
  }
  return _MultiPagesFilter(
    title: "Category Pages".tl,
    settingsIndex: "categories",
    pages: pages,
  );
}

Widget setFavoritesPagesWidget() {
  var pages = <String, String>{};
  for (var c in ComicSource.all()) {
    if (c.favoriteData != null) {
      pages[c.favoriteData!.key] = c.favoriteData!.title;
    }
  }
  return _MultiPagesFilter(
    title: "Network Favorite Pages".tl,
    settingsIndex: "favorites",
    pages: pages,
  );
}

Widget setSearchSourcesWidget({bool comicsOnly = false}) {
  var pages = <String, String>{};
  for (var c in ComicSource.all()) {
    if (comicsOnly ? c.supportsGeneralSearch : c.searchPageData != null) {
      pages[c.key] = c.name;
    }
  }
  return _MultiPagesFilter(
    title: "Search Sources".tl,
    settingsIndex: "searchSources",
    pages: pages,
    visiblePagesOnly: comicsOnly,
    showSpeedTools: true,
  );
}

class _ManageBlockingCommentWordView extends StatefulWidget {
  const _ManageBlockingCommentWordView();

  @override
  State<_ManageBlockingCommentWordView> createState() =>
      _ManageBlockingCommentWordViewState();
}

class _ManageBlockingCommentWordViewState extends State<_ManageBlockingCommentWordView> {
  @override
  Widget build(BuildContext context) {
    assert(appdata.settings["blockedCommentWords"] is List);
    return SubPage(
      title: "Comment keyword blocking".tl,
      actions: [
        TextButton.icon(
          icon: const Icon(PhosphorIconsRegular.plus),
          label: Text("Add".tl),
          onPressed: add,
        ),
      ],
      body: ListView.builder(
        itemCount: appdata.settings["blockedCommentWords"].length,
        itemBuilder: (context, index) {
          return ListTile(
            title: Text(appdata.settings["blockedCommentWords"][index]),
            trailing: IconButton(
              tooltip: 'Delete'.tl,
              color: Theme.of(context).colorScheme.error,
              icon: const Icon(PhosphorIconsRegular.trash),
              onPressed: () {
                appdata.settings["blockedCommentWords"] =
                    List.of(appdata.settings["blockedCommentWords"] as List)..removeAt(index);
                appdata.saveData();
                setState(() {});
              },
            ),
          );
        },
      ),
    );
  }

  void add() {
    showDialog(
      context: App.rootContext,
      builder: (context) {
        var controller = TextEditingController();
        String? error;
        return StatefulBuilder(builder: (context, setState) {
          return ContentDialog(
            title: "Add keyword".tl,
            content: TextField(
              controller: controller,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                label: Text("Keyword".tl),
                errorText: error,
              ),
              onChanged: (s) {
                if (error != null) {
                  setState(() {
                    error = null;
                  });
                }
              },
            ).paddingHorizontal(12),
            actions: [
              FilledButton(
                onPressed: () {
                  final word = controller.text.trim();
                  if (word.isEmpty) {
                    setState(() => error = "Cannot be empty".tl);
                    return;
                  }
                  if (appdata.settings["blockedCommentWords"].contains(word)) {
                    setState(() {
                      error = "Keyword already exists".tl;
                    });
                    return;
                  }
                  appdata.settings["blockedCommentWords"] = [
                    ...appdata.settings["blockedCommentWords"] as List, word,
                  ];
                  appdata.saveData();
                  this.setState(() {});
                  context.pop();
                },
                child: Text("Add".tl),
              ),
            ],
          );
        });
      },
    );
  }
}
