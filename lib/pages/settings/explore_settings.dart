part of 'settings_page.dart';

class ExploreSettings extends StatefulWidget {
  const ExploreSettings({super.key});

  @override
  State<ExploreSettings> createState() => _ExploreSettingsState();
}

class _ExploreSettingsState extends State<ExploreSettings> {
  @override
  Widget build(BuildContext context) {
    return AppContentWidth(
      maxWidth: 800,
      child: SmoothCustomScrollView(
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
                subtitle:
                    'Automatically order search sources by measured speed'.tl,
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
                builder: () => const _ManageBlockingWordView(comments: true),
              ),
              _SelectSetting(
                item: _Item.defaultSearchTarget,
                settingKey: "defaultSearchTarget",
                optionTranslation: {
                  '_aggregated_': "Aggregated".tl,
                  ...(() {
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
      ),
    );
  }
}

class _ManageBlockingWordView extends StatefulWidget {
  const _ManageBlockingWordView({this.comments = false});
  final bool comments;
  String get setting => comments ? 'blockedCommentWords' : 'blockedWords';

  @override
  State<_ManageBlockingWordView> createState() =>
      _ManageBlockingWordViewState();
}

class _ManageBlockingWordViewState extends State<_ManageBlockingWordView> {
  final list = GlobalKey<AnimatedListState>();
  @override
  Widget build(BuildContext context) {
    assert(appdata.settings[widget.setting] is List);
    return SubPage(
      title: (widget.comments ? "Comment keyword blocking" : "Keyword blocking")
          .tl,
      actions: [
        TextButton.icon(
          icon: const Icon(PhosphorIconsRegular.plus),
          label: Text("Add".tl),
          onPressed: add,
        ),
      ],
      body: AnimatedList(
        key: list,
        initialItemCount: appdata.settings[widget.setting].length,
        itemBuilder: (context, index, animation) {
          final word = appdata.settings[widget.setting][index] as String;
          return AppListTransition(
            animation: animation,
            child: ListTile(
              title: Text(word),
              trailing: IconButton(
                tooltip: 'Delete'.tl,
                color: Theme.of(context).colorScheme.error,
                icon: const Icon(PhosphorIconsRegular.trash),
                onPressed: () {
                  appdata.settings[widget.setting] = List.of(
                    appdata.settings[widget.setting] as List,
                  )..removeAt(index);
                  list.currentState?.removeItem(
                    index,
                    (_, animation) => AppListTransition(
                      animation: animation,
                      child: ListTile(title: Text(word)),
                    ),
                    duration: AppListTransition.durationOf(context),
                  );
                  appdata.saveData();
                },
              ),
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
        var input = '';
        String? error;
        return StatefulBuilder(
          builder: (context, setState) {
            return ContentDialog(
              title: "Add keyword".tl,
              content: TextField(
                decoration: InputDecoration(
                  border: AppRadius.inputBorder,
                  label: Text("Keyword".tl),
                  errorText: error,
                ),
                onChanged: (s) {
                  input = s;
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
                    final word = input.trim();
                    if (word.isEmpty) {
                      setState(() => error = "Cannot be empty".tl);
                      return;
                    }
                    if (appdata.settings[widget.setting].contains(word)) {
                      setState(() {
                        error = "Keyword already exists".tl;
                      });
                      return;
                    }
                    appdata.settings[widget.setting] = [
                      ...appdata.settings[widget.setting] as List,
                      word,
                    ];
                    appdata.saveData();
                    list.currentState?.insertItem(
                      appdata.settings[widget.setting].length - 1,
                      duration: AppListTransition.durationOf(context),
                    );
                    context.pop();
                  },
                  child: Text("Add".tl),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
