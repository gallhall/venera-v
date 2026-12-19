import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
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
    with
        TickerProviderStateMixin,
        AutomaticKeepAliveClientMixin<CategoriesPage> {
  var categories = <String>[];

  late TabController controller;
  final _horizontalSwitcher = HorizontalWheelTabSwitcher();

  void _handleBodyPointerSignal(
    PointerSignalEvent event,
    TextDirection textDirection,
  ) {
    if (event is PointerScrollInertiaCancelEvent) {
      _horizontalSwitcher.reset();
      return;
    }
    if (event is! PointerScrollEvent || categories.length <= 1) {
      return;
    }
    if (!HorizontalWheelTabSwitcher.isHorizontalScroll(event.scrollDelta)) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (!mounted || categories.length <= 1) {
        return;
      }
      final step = _horizontalSwitcher.handleScroll(
        dx: event.scrollDelta.dx,
        textDirection: textDirection,
        timestamp: event.timeStamp,
      );
      if (step == 0) {
        return;
      }
      final target = (controller.index + step).clamp(0, controller.length - 1);
      if (target != controller.index) {
        controller.animateTo(target);
      }
    });
  }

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
        _horizontalSwitcher.reset();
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
    controller = TabController(length: categories.length, vsync: this);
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
            child: Builder(
              builder: (context) {
                final tabView = TabBarView(
                  controller: controller,
                  physics: App.isDesktop
                      ? _DesktopCategoryTabPhysics(
                          isAnimating: () => controller.indexIsChanging,
                        )
                      : null,
                  children: [
                    for (final id in categories)
                      _CategoryPage(id, key: PageStorageKey('category-$id')),
                  ],
                );
                if (!App.isDesktop) {
                  return tabView;
                }
                // Catch horizontal wheel events even while TabBarView ignores
                // child pointer hits during its animateToPage warp.
                return Listener(
                  onPointerSignal: (event) => _handleBodyPointerSignal(
                    event,
                    Directionality.of(context),
                  ),
                  child: tabView,
                );
              },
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
    if (!App.isDesktop) {
      return SingleChildScrollView(
        controller: scrollController,
        padding: padding,
        child: content,
      );
    }

    void handleSignal(PointerSignalEvent event) {
      context
          .findAncestorStateOfType<_CategoriesPageState>()
          ?._handleBodyPointerSignal(event, Directionality.of(context));
    }

    // Register before the vertical scrollable for diagonal wheel events.
    // The outer listener also covers empty space below short lists.
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerSignal: (event) {
        if (event is PointerScrollEvent &&
            event.scrollDelta.dx != 0 &&
            !HorizontalWheelTabSwitcher.isHorizontalScroll(event.scrollDelta)) {
          // The list has first refusal. At its boundary, keep stray dx
          // from nudging the enclosing PageView.
          GestureBinding.instance.pointerSignalResolver.register(event, (_) {});
          return;
        }
        handleSignal(event);
      },
      child: SingleChildScrollView(
        controller: scrollController,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerSignal: handleSignal,
          child: Padding(padding: padding, child: content),
        ),
      ),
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

/// Prevents TabBarView's Scrollable from intercepting horizontal wheel signals
/// while TabController is animating between tabs (when its inner IgnorePointer
/// shields the active page's Listener).
class _DesktopCategoryTabPhysics extends ScrollPhysics {
  const _DesktopCategoryTabPhysics({required this.isAnimating, super.parent});

  final bool Function() isAnimating;

  @override
  _DesktopCategoryTabPhysics applyTo(ScrollPhysics? ancestor) =>
      _DesktopCategoryTabPhysics(
        isAnimating: isAnimating,
        parent: buildParent(ancestor),
      );

  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) {
    if (isAnimating()) {
      return false;
    }
    return super.shouldAcceptUserOffset(position);
  }
}

/// Converts horizontal wheel / trackpad scroll deltas into single-step tab
/// switches while suppressing inertia tails and accidental double-switches.
@visibleForTesting
class HorizontalWheelTabSwitcher {
  HorizontalWheelTabSwitcher({Duration Function()? clock})
    : _clock = clock ?? _monotonicNow;

  static const double triggerThreshold = 28.0;
  static const double _discreteImpulseThreshold = 80.0;
  static const Duration gestureGap = Duration(milliseconds: 180);
  static const Duration cooldown = Duration(milliseconds: 350);

  static Duration _monotonicNow() =>
      Duration(microseconds: DateTime.now().microsecondsSinceEpoch);

  final Duration Function() _clock;
  double _accumulatedDx = 0;
  int _lockedDirection = 0;
  double _lastAbsDx = 0;
  Duration? _lastEventAt;
  Duration? _lastSwitchAt;

  static bool isHorizontalScroll(Offset scrollDelta) {
    return scrollDelta.dx != 0 &&
        scrollDelta.dx.abs() > scrollDelta.dy.abs() * 1.2;
  }

  void reset() {
    _accumulatedDx = 0;
    _lockedDirection = 0;
    _lastAbsDx = 0;
    _lastEventAt = null;
  }

  int handleScroll({
    required double dx,
    TextDirection textDirection = TextDirection.ltr,
    Duration? timestamp,
  }) {
    if (dx == 0) {
      return 0;
    }
    final now = timestamp ?? _clock();
    final gap = _lastEventAt == null ? null : now - _lastEventAt!;
    _lastEventAt = now;
    final absDx = dx.abs();
    final direction = dx > 0 ? 1 : -1;

    if (gap == null || gap >= gestureGap) {
      _accumulatedDx = 0;
      _lockedDirection = 0;
      _lastAbsDx = 0;
    }

    if (_lockedDirection == direction) {
      // A reversal must reach the normal trigger threshold to take the lock.
      // Discard partial reversals when the original inertia resumes.
      _accumulatedDx = 0;
      final elapsedSinceSwitch = _lastSwitchAt == null
          ? null
          : now - _lastSwitchAt!;
      final isFreshImpulse =
          elapsedSinceSwitch != null &&
          elapsedSinceSwitch >= cooldown &&
          absDx >= _discreteImpulseThreshold &&
          absDx > _lastAbsDx * 1.5;
      _lastAbsDx = absDx;
      if (!isFreshImpulse) {
        return 0;
      }
    }

    if (_accumulatedDx != 0 && _accumulatedDx.sign != dx.sign) {
      _accumulatedDx = 0;
    }
    _accumulatedDx += dx;
    if (_accumulatedDx.abs() < triggerThreshold) {
      return 0;
    }
    if (_lastSwitchAt != null && now - _lastSwitchAt! < cooldown) {
      return 0;
    }

    _lockedDirection = direction;
    _lastAbsDx = absDx;
    _accumulatedDx = 0;
    _lastSwitchAt = now;
    return textDirection == TextDirection.rtl ? -direction : direction;
  }
}
