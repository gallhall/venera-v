import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_page_route.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/consts.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/image_provider/image_favorites_provider.dart';
import 'package:venera/pages/comic_details_page/comic_page.dart';
import 'package:venera/pages/image_favorites_page/type.dart';
import 'package:venera/pages/reader/reader.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/file_type.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/tags_translation.dart';
import 'package:venera/utils/translations.dart';

part "image_favorites_item.dart";

part "image_favorites_photo_view.dart";

class ImageFavoritesPage extends StatefulWidget {
  const ImageFavoritesPage({super.key, this.initialKeyword});

  final String? initialKeyword;

  @override
  State<ImageFavoritesPage> createState() => _ImageFavoritesPageState();
}

class _ImageFavoritesPageState extends State<ImageFavoritesPage> {
  late ImageFavoriteSortType sortType;
  late TimeRange timeFilterSelect;
  late int numFilterSelect;

  // 所有的图片收藏
  List<ImageFavoritesComic> comics = [];

  late var controller = TextEditingController(
    text: widget.initialKeyword ?? "",
  );

  String get keyword => controller.text;

  // 进入关键词搜索模式
  bool searchMode = false;

  bool multiSelectMode = false;

  // 多选的时候选中的图片
  Map<ImageFavorite, bool> selectedImageFavorites = {};

  void update() {
    if (mounted) {
      setState(() {});
    }
  }

  void updateImageFavorites() async {
    comics = searchMode
        ? ImageFavoriteManager().search(keyword)
        : ImageFavoriteManager().getAll();
    sortImageFavorites();
    update();
  }

  void sortImageFavorites() {
    comics = searchMode
        ? ImageFavoriteManager().search(keyword)
        : ImageFavoriteManager().getAll();
    // 筛选到最终列表
    comics = comics.where((ele) {
      bool isFilter = true;
      if (timeFilterSelect != TimeRange.all) {
        isFilter = timeFilterSelect.contains(ele.time);
      }
      if (numFilterSelect != numFilterList[0]) {
        isFilter = isFilter && ele.images.length > numFilterSelect;
      }
      return isFilter;
    }).toList();
    // 给列表排序
    switch (sortType) {
      case ImageFavoriteSortType.title:
        comics.sort((a, b) => a.title.compareTo(b.title));
      case ImageFavoriteSortType.timeAsc:
        comics.sort((a, b) => a.time.compareTo(b.time));
      case ImageFavoriteSortType.timeDesc:
        comics.sort((a, b) => b.time.compareTo(a.time));
      case ImageFavoriteSortType.maxFavorites:
        comics.sort((a, b) => b.images.length.compareTo(a.images.length));
      case ImageFavoriteSortType.favoritesCompareComicPages:
        comics.sort((a, b) {
          double tempA = a.images.length / a.maxPageFromEp;
          double tempB = b.images.length / b.maxPageFromEp;
          return tempB.compareTo(tempA);
        });
    }
  }

  @override
  void initState() {
    if (widget.initialKeyword != null) {
      searchMode = true;
    }
    sortType =
        ImageFavoriteSortType.values.firstWhereOrNull(
          (e) => e.value == appdata.implicitData["image_favorites_sort"],
        ) ??
        ImageFavoriteSortType.title;
    timeFilterSelect = TimeRange.fromString(
      appdata.implicitData["image_favorites_time_filter"],
    );
    numFilterSelect =
        appdata.implicitData["image_favorites_number_filter"] ??
        numFilterList[0];
    updateImageFavorites();
    ImageFavoriteManager().addListener(updateImageFavorites);
    super.initState();
  }

  @override
  void dispose() {
    ImageFavoriteManager().removeListener(updateImageFavorites);
    controller.dispose();
    scrollController.dispose();
    super.dispose();
  }

  Widget buildMultiSelectMenu() {
    return IconButton.filledTonal(
      tooltip: 'Delete'.tl,
      icon: const Icon(PhosphorIconsRegular.trash),
      onPressed: selectedImageFavorites.isEmpty
          ? null
          : () {
              showConfirmDialog(
                context: context,
                title: "Delete".tl,
                confirmText: 'Delete',
                content: "Delete @a images?".tlParams({
                  'a': selectedImageFavorites.length,
                }),
                btnColor: context.colorScheme.error,
                onConfirm: () {
                  ImageFavoriteManager().deleteImageFavorite(
                    selectedImageFavorites.keys,
                  );
                  if (mounted) {
                    setState(() {
                      multiSelectMode = false;
                      selectedImageFavorites.clear();
                    });
                  }
                },
              );
            },
    );
  }

  var scrollController = ScrollController();

  void selectAll() {
    for (var c in comics) {
      for (var i in c.images) {
        selectedImageFavorites[i] = true;
      }
    }
    update();
  }

  void deSelect() {
    setState(() {
      selectedImageFavorites.clear();
    });
  }

  void addSelected(ImageFavorite i) {
    if (selectedImageFavorites[i] == null) {
      selectedImageFavorites[i] = true;
    } else {
      selectedImageFavorites.remove(i);
    }
    if (selectedImageFavorites.isEmpty) {
      multiSelectMode = false;
    } else {
      multiSelectMode = true;
    }
    update();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = timeFilterSelect != TimeRange.all ||
        numFilterSelect != numFilterList.first;
    List<Widget> selectActions = [
      IconButton(
        icon: const Icon(PhosphorIconsRegular.selectionAll),
        tooltip: "Select All".tl,
        onPressed: selectAll,
      ),
      IconButton(
        icon: const Icon(PhosphorIconsRegular.selectionSlash),
        tooltip: "Deselect".tl,
        onPressed: deSelect,
      ),
      buildMultiSelectMenu(),
    ];

    var scrollWidget = SmoothCustomScrollView(
      controller: scrollController,
      slivers: [
        if (!searchMode && !multiSelectMode)
          SliverAppbar(
            title: Text("Image Favorites".tl),
            actions: [
              Tooltip(
                message: "Search".tl,
                child: IconButton(
                  icon: const Icon(PhosphorIconsRegular.magnifyingGlass),
                  onPressed: () {
                    setState(() {
                      searchMode = true;
                    });
                  },
                ),
              ),
              Tooltip(
                message: "Sort".tl,
                child: IconButton(
                  isSelected: filtered,
                  icon: const Icon(PhosphorIconsRegular.sortAscending),
                  onPressed: sort,
                ),
              ),
              Tooltip(
                message: multiSelectMode
                    ? "Exit Multi-Select".tl
                    : "Multi-Select".tl,
                child: IconButton(
                  icon: const Icon(PhosphorIconsRegular.listChecks),
                  onPressed: () {
                    setState(() {
                      multiSelectMode = !multiSelectMode;
                    });
                  },
                ),
              ),
            ],
          )
        else if (multiSelectMode)
          SliverAppbar(
            leading: Tooltip(
              message: "Cancel".tl,
              child: IconButton(
                icon: const Icon(PhosphorIconsRegular.x),
                onPressed: () {
                  setState(() {
                    multiSelectMode = false;
                    selectedImageFavorites.clear();
                  });
                },
              ),
            ),
            title: Align(
              alignment: AlignmentDirectional.centerStart,
              child: AppBadge(
                selectedImageFavorites.length.toString(),
                highlighted: true,
              ),
            ),
            actions: selectActions,
          )
        else if (searchMode)
          SliverAppbar(
            leading: Tooltip(
              message: "Cancel".tl,
              child: IconButton(
                icon: const Icon(PhosphorIconsRegular.x),
                onPressed: () {
                  controller.clear();
                  setState(() {
                    searchMode = false;
                    updateImageFavorites();
                  });
                },
              ),
            ),
            title: TextField(
              autofocus: true,
              textInputAction: TextInputAction.search,
              controller: controller,
              decoration: InputDecoration(
                hintText: "Search".tl,
                suffixIcon: keyword.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear'.tl,
                        icon: const Icon(PhosphorIconsRegular.x),
                        onPressed: () {
                          controller.clear();
                          updateImageFavorites();
                        },
                      ),
                filled: true,
                fillColor: context.colorScheme.surfaceContainerHigh,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  borderSide: BorderSide(color: context.colorScheme.primary),
                ),
              ),
              onChanged: (v) {
                updateImageFavorites();
              },
            ),
          ),
        if (!multiSelectMode)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  ActionChip(
                    avatar: const Icon(PhosphorIconsRegular.sortAscending, size: 18),
                    label: Text(sortType.value.tl),
                    side: BorderSide.none,
                    backgroundColor: context.colorScheme.surfaceContainer,
                    onPressed: sort,
                  ),
                  ActionChip(
                    avatar: const Icon(PhosphorIconsRegular.funnelSimple, size: 18),
                    label: Text('Filter'.tl),
                    side: BorderSide.none,
                    backgroundColor: filtered
                        ? context.colorScheme.primaryContainer
                        : context.colorScheme.surfaceContainer,
                    onPressed: () => sort(showFilters: true),
                  ),
                ],
              ),
            ),
          ),
        if (comics.isEmpty && (!searchMode || keyword.isNotEmpty))
          SliverToBoxAdapter(
            child: AppEmptyView.inline(
              searchMode ? 'No results'.tl : 'No image favorites'.tl,
            ),
          ),
        SliverList(
          delegate: SliverChildBuilderDelegate((context, index) {
            return _ImageFavoritesItem(
              imageFavoritesComic: comics[index],
              selectedImageFavorites: selectedImageFavorites,
              addSelected: addSelected,
              multiSelectMode: multiSelectMode,
              finalImageFavoritesComicList: comics,
            );
          }, childCount: comics.length),
        ),
        SliverPadding(padding: EdgeInsets.only(top: context.padding.bottom)),
      ],
    );
    Widget body = Scrollbar(
      controller: scrollController,
      thickness: App.isDesktop ? 8 : 12,
      radius: const Radius.circular(AppRadius.pill),
      interactive: true,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: context.width > changePoint
            ? scrollWidget.paddingHorizontal(8)
            : scrollWidget,
      ),
    );
    return PopScope(
      canPop: !multiSelectMode && !searchMode,
      onPopInvokedWithResult: (didPop, result) {
        if (multiSelectMode) {
          setState(() {
            multiSelectMode = false;
            selectedImageFavorites.clear();
          });
        } else if (searchMode) {
          controller.clear();
          searchMode = false;
          updateImageFavorites();
        }
      },
      child: AppContentWidth(child: body),
    );
  }

  void sort({bool showFilters = false}) {
    showDialog(
      context: context,
      builder: (context) {
        return _ImageFavoritesDialog(
          showFilters: showFilters,
          initSortType: sortType,
          initTimeFilterSelect: timeFilterSelect,
          initNumFilterSelect: numFilterSelect,
          updateConfig: (sortType, timeFilter, numFilter) {
            setState(() {
              this.sortType = sortType;
              timeFilterSelect = timeFilter;
              numFilterSelect = numFilter;
            });
            sortImageFavorites();
          },
        );
      },
    );
  }
}

class _ImageFavoritesDialog extends StatefulWidget {
  const _ImageFavoritesDialog({
    required this.showFilters,
    required this.initSortType,
    required this.initTimeFilterSelect,
    required this.initNumFilterSelect,
    required this.updateConfig,
  });

  final bool showFilters;
  final ImageFavoriteSortType initSortType;
  final TimeRange initTimeFilterSelect;
  final int initNumFilterSelect;
  final Function updateConfig;

  @override
  State<_ImageFavoritesDialog> createState() => _ImageFavoritesDialogState();
}

class _ImageFavoritesDialogState extends State<_ImageFavoritesDialog> {
  List<String> optionTypes = ['Sort', 'Filter'];
  late var sortType = widget.initSortType;
  late var numFilter = widget.initNumFilterSelect;
  late TimeRangeType timeRangeType;
  DateTime? start;
  DateTime? end;

  @override
  void initState() {
    super.initState();
    timeRangeType = switch (widget.initTimeFilterSelect) {
      TimeRange.all => TimeRangeType.all,
      TimeRange.lastWeek => TimeRangeType.lastWeek,
      TimeRange.lastMonth => TimeRangeType.lastMonth,
      TimeRange.lastHalfYear => TimeRangeType.lastHalfYear,
      TimeRange.lastYear => TimeRangeType.lastYear,
      _ => TimeRangeType.custom,
    };
    if (timeRangeType == TimeRangeType.custom) {
      end = widget.initTimeFilterSelect.end;
      start = end!.subtract(widget.initTimeFilterSelect.duration);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget tabBar = Material(
      color: context.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: AppTabBar(
        key: PageStorageKey(optionTypes),
        tabs: optionTypes.map((e) => Tab(text: e.tl, key: Key(e))).toList(),
      ),
    );
    return ContentDialog(
      content: DefaultTabController(
        initialIndex: widget.showFilters ? 1 : 0,
        length: 2,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            tabBar,
            Builder(builder: (context) {
              final controller = DefaultTabController.of(context);
              return ListenableBuilder(
                listenable: controller,
                builder: (context, child) => IndexedStack(
                  index: controller.index,
                  children: [
                    RadioGroup<ImageFavoriteSortType>(
                      groupValue: sortType,
                      onChanged: (v) {
                        setState(() {
                          sortType = v ?? sortType;
                        });
                      },
                      child: Column(
                        children: ImageFavoriteSortType.values
                            .map(
                              (e) => RadioListTile<ImageFavoriteSortType>(
                                title: Text(e.value.tl),
                                value: e,
                              ),
                            )
                            .toList(),
                      ),
                    ),
                    Column(
                      children: [
                        ListTile(
                          title: Text("Time Filter".tl),
                          trailing: TextButton(
                            child: Text(timeRangeType.value.tl),
                            onPressed: () async {
                              final value = await showOptionsSheet<TimeRangeType>(
                                context,
                                title: 'Time Filter'.tl,
                                options: {
                                  for (final value in TimeRangeType.values)
                                    value: value.value.tl,
                                },
                                selected: timeRangeType,
                              );
                              if (mounted && value != null) {
                                setState(() => timeRangeType = value);
                              }
                            },
                          ),
                        ),
                        if (timeRangeType == TimeRangeType.custom)
                          Column(
                            children: [
                              ListTile(
                                title: Text("Start Time".tl),
                                trailing: TextButton(
                                  onPressed: () async {
                                    final date = await showDatePicker(
                                      context: context,
                                      initialDate: start ?? DateTime.now(),
                                      firstDate: DateTime(2000),
                                      lastDate: end ?? DateTime.now(),
                                    );
                                    if (date != null) {
                                      setState(() {
                                        start = date;
                                      });
                                    }
                                  },
                                  child: Text(
                                    start == null
                                        ? "Select Date".tl
                                        : DateFormat("yyyy-MM-dd").format(start!),
                                  ),
                                ),
                              ),
                              ListTile(
                                title: Text("End Time".tl),
                                trailing: TextButton(
                                  onPressed: () async {
                                    final date = await showDatePicker(
                                      context: context,
                                      initialDate: end ?? DateTime.now(),
                                      firstDate: start ?? DateTime(2000),
                                      lastDate: DateTime.now(),
                                    );
                                    if (date != null) {
                                      setState(() {
                                        end = date;
                                      });
                                    }
                                  },
                                  child: Text(
                                    end == null
                                        ? "Select Date".tl
                                        : DateFormat("yyyy-MM-dd").format(end!),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ListTile(
                          title: Text("Image Favorites Greater Than".tl),
                          trailing: TextButton(
                            child: Text('$numFilter'),
                            onPressed: () async {
                              final value = await showOptionsSheet<int>(
                                context,
                                title: 'Image Favorites Greater Than'.tl,
                                options: {
                                  for (final value in numFilterList)
                                    value: '$value',
                                },
                                selected: numFilter,
                              );
                              if (mounted && value != null) {
                                setState(() => numFilter = value);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () {
            if (timeRangeType == TimeRangeType.custom &&
                (start == null || end == null)) {
              context.showMessage(message: "Select a start and end date".tl);
              return;
            }
            appdata.implicitData["image_favorites_sort"] = sortType.value;
            TimeRange timeRange;
            if (timeRangeType == TimeRangeType.custom) {
              timeRange = TimeRange(
                end: end,
                duration: end!.difference(start!),
              );
            } else {
              timeRange = switch (timeRangeType) {
                TimeRangeType.all => TimeRange.all,
                TimeRangeType.lastWeek => TimeRange.lastWeek,
                TimeRangeType.lastMonth => TimeRange.lastMonth,
                TimeRangeType.lastHalfYear => TimeRange.lastHalfYear,
                TimeRangeType.lastYear => TimeRange.lastYear,
                _ => TimeRange.all,
              };
            }
            appdata.implicitData["image_favorites_time_filter"] = timeRange
                .toString();
            appdata.implicitData["image_favorites_number_filter"] = numFilter;
            appdata.writeImplicitData();
            if (mounted) {
              Navigator.pop(context);
              widget.updateConfig(sortType, timeRange, numFilter);
            }
          },
          child: Text("Confirm".tl),
        ),
      ],
    );
  }
}
