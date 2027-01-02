import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/foundation/comic_source/source_installation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ViewportOffset;
import 'package:sliver_tools/sliver_tools.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/consts.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/home_layout.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/watch_later.dart';
import 'package:venera/pages/bangumi/bangumi_calendar_page.dart';
import 'package:venera/pages/comic_details_page/comic_page.dart';
import 'package:venera/pages/comic_source_page.dart';
import 'package:venera/pages/downloading_page.dart';
import 'package:venera/pages/follow_updates_page.dart';
import 'package:venera/pages/history_page.dart';
import 'package:venera/pages/image_favorites_page/image_favorites_page.dart';
import 'package:venera/pages/search_page.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/pages/sync_page.dart';
import 'package:venera/foundation/sync/sync_controller.dart';
import 'package:venera/pages/watch_later_page.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/tags_translation.dart';
import 'package:venera/utils/translations.dart';

import 'local_comics_page.dart';
import 'local_import.dart';
import 'package:venera/network/download_queue.dart';

({List<History> recent, int count}) visibleHomeHistory(HistoryManager manager) {
  if ((appdata.settings['blockedWords'] as List).isEmpty) {
    return (recent: manager.getRecent(), count: manager.count());
  }
  final recent = <History>[];
  var count = 0;
  for (final item in manager.getAll()) {
    if (isBlocked(item) != null) continue;
    count++;
    if (recent.length < 20) recent.add(item);
  }
  return (recent: recent, count: count);
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with MainPageScroll<HomePage> {
  @override
  int get navigationIndex => 0;

  ImageFavoritesComputed? imageFavorites;
  int? followCount;
  int? animeCount;
  int imageRequest = 0;
  ({List<History> recent, int count})? _history;
  ({List<History> recent, int count}) get history =>
      _history ??= visibleHomeHistory(HistoryManager());

  void invalidateHistory() => _history = null;

  late final changes = Listenable.merge([
    LocalManager(),
    LocalFavoritesManager(),
    DownloadQueue(),
    WatchLater(),
    SyncController(),
    ComicSourceManager(),
    appdata.settings,
    HistoryManager(),
  ]);

  int _currentFollowCount() {
    final folder = appdata.settings['followUpdatesFolder'];
    if (folder is! String ||
        !LocalFavoritesManager().isInitialized ||
        !LocalFavoritesManager().folderNames.contains(folder)) {
      return 0;
    }
    return LocalFavoritesManager().countUpdates(folder);
  }

  @override
  void initState() {
    super.initState();
    HistoryManager().addListener(invalidateHistory);
    appdata.settings.addListener(invalidateHistory);
    imageFavorites = PageStorage.maybeOf(context)?.readState(
      context, identifier: 'home.imageFavorites',
    ) as ImageFavoritesComputed?;
    refreshImageFavorites();
    ImageFavoriteManager().addListener(refreshImageFavorites);
  }

  Future<void> refreshImageFavorites() async {
    final request = ++imageRequest;
    try {
      final computed = await ImageFavoriteManager.computeImageFavorites();
      if (mounted && request == imageRequest) {
        PageStorage.maybeOf(context)?.writeState(
          context, computed, identifier: 'home.imageFavorites',
        );
        setState(() => imageFavorites = computed);
      }
    } catch (e, stack) {
      Log.error('Unhandled Exception', e.toString(), stack);
    }
  }

  @override
  void dispose() {
    HistoryManager().removeListener(invalidateHistory);
    appdata.settings.removeListener(invalidateHistory);
    ImageFavoriteManager().removeListener(refreshImageFavorites);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: changes,
      builder: (context, child) => buildHome(context),
    );
  }

  Widget _section(HomeSection section) => switch (section) {
    HomeSection.sync => SyncController().enabled
        ? const SliverToBoxAdapter(child: SyncStatusCard(opensDetails: true))
        : const HomeBackupCard(),
    HomeSection.resume => _ContinueCard(history.recent),
    HomeSection.shortcuts => _HomeBentoGrid(
      followCount: HomeSection.updates.visible(appdata.settings)
          ? (followCount ?? _currentFollowCount())
          : _currentFollowCount(),
      animeCount: animeCount,
      imageCount: imageFavorites?.count,
    ),
    HomeSection.history => _History(history.recent, history.count),
    HomeSection.later => const _WatchLater(),
    HomeSection.calendar => BangumiCalendarWidget(
      key: const PageStorageKey('calendar'),
      onCountChanged: (count) {
        if (mounted && animeCount != count) setState(() => animeCount = count);
      },
    ),
    HomeSection.local => const _Local(),
    HomeSection.updates => FollowUpdatesWidget(
      onCountChanged: (count) {
        if (mounted && followCount != count) setState(() => followCount = count);
      },
    ),
    HomeSection.images => ImageFavorites(computed: imageFavorites),
  };

  Widget buildHome(BuildContext context) {
    final sections = HomeSection.ordered(appdata.settings)
        .where((section) => section.visible(appdata.settings))
        .where((section) => section != HomeSection.calendar || isHomeBangumiCalendarShown)
        .where((section) => section != HomeSection.sync ||
            SyncController().enabled || DataSync().isConfigured)
        .where((section) => section != HomeSection.later || WatchLater().count > 0)
        .where((section) => section != HomeSection.resume || history.recent.isNotEmpty)
        .toList();
    final widget = AppReorderRegion(
      cards: true,
      builder: (drag) => SmoothCustomScrollView(
        key: const PageStorageKey('home'),
        controller: scrollController,
        slivers: [
          const HomeSearchBar(),
          const SliverToBoxAdapter(child:UpdateTaskCard()),
          if (sections.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: AppEmptyView(
                icon: PhosphorIconsRegular.house,
                text: 'All home sections are hidden'.tl,
                action: FilledButton.tonal(
                  onPressed: () => showSubPage(context, setHomeLayoutWidget()),
                  child: Text('Home layout'.tl),
                ),
              ),
            ),
          if (sections.isNotEmpty)
            SliverToBoxAdapter(
              child: AppReorderCards(
                feedback: drag,
                onReorder: (from, to) {
                  HomeSection.reorder(appdata.settings, sections, from, to);
                  appdata.saveData();
                },
                children: [
                  for (final section in sections)
                    ShrinkWrappingViewport(
                      key: ValueKey(section),
                      offset: ViewportOffset.zero(),
                      slivers: [_section(section)],
                    ),
                ],
              ),
            ),
        ],
      ),
    );
    return SafeArea(
      top: true,
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: context.width > changePoint
              ? widget.paddingHorizontal(8)
              : widget,
        ),
      ),
    );
  }
}

class HomeSearchBar extends StatelessWidget {
  const HomeSearchBar({super.key});

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Container(
        height: App.isMobile ? 54 : 48,
        width: double.infinity,
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Material(
          color: context.colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  onTap: () => context.to(() => const SearchPage()),
                  child: Row(
                    children: [
                      const SizedBox(width: 16),
                      Icon(PhosphorIconsRegular.magnifyingGlass,
                          color: context.colorScheme.onSurfaceVariant),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Search'.tl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ts.s16.copyWith(color: context.colorScheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Home layout'.tl,
                icon: const Icon(PhosphorIconsRegular.slidersHorizontal),
                onPressed: () => showSubPage(context, setHomeLayoutWidget()),
              ),
              const SizedBox(width: AppSpacing.xs),
            ],
          ),
        ),
      ),
    );
  }
}

class HomeBackupCard extends StatefulWidget {
  const HomeBackupCard({super.key});

  @override
  State<HomeBackupCard> createState() => _HomeBackupCardState();
}

class _HomeBackupCardState extends State<HomeBackupCard> {
  @override
  void initState() {
    super.initState();
    DataSync().addListener(update);
  }

  void update() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    super.dispose();
    DataSync().removeListener(update);
  }

  Widget lastSuccess(BuildContext context) {
    final time = DataSync().lastSuccess;
    return Text(
      time == null ? 'No successful sync yet'.tl :
          'Last successful sync: @time'.tlParams({
            'time': formatSyncTime(context, time.toLocal()),
          }),
      style: Theme.of(context).textTheme.bodySmall,
    );
  }

  /// Restoring replaces local data with the backup: only on confirmation.
  void restore() {
    showConfirmDialog(
      context: context,
      title: 'Download data'.tl,
      content:
          'Replace the data on this device with the full backup on WebDAV?'.tl,
      onConfirm: () async {
        final result = await DataSync().restore();
        if (!mounted) return;
        context.showMessage(
          message: result.errorMessage ??
              (result.data ? 'Done'.tl : 'No backup operation was completed'.tl),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget child;
    // Manual upload and restore are there whenever an account is set,
    // automatic backup or not.
    if (!DataSync().isConfigured) {
      child = const SliverPadding(padding: EdgeInsets.zero);
    } else if (DataSync().isUploading || DataSync().isDownloading) {
      child = SliverToBoxAdapter(
        child: AppCard(
          child: ListTile(
            leading: const AppIconBox(PhosphorIconsRegular.arrowsClockwise, size: 36),
            title: Text('Syncing Data'.tl),
            subtitle: lastSuccess(context),
            trailing: const CircularProgressIndicator(
              strokeWidth: 2,
            ).fixWidth(18).fixHeight(18),
          ),
        ),
      );
    } else {
      child = SliverToBoxAdapter(
        child: AppCard(
          child: ListTile(
            leading: const AppIconBox(PhosphorIconsRegular.arrowsClockwise, size: 36),
            title: Text('Sync Data'.tl),
            subtitle: lastSuccess(context),
            onTap: () => showBackupHistory(context),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (DataSync().lastError != null)
                  IconButton(
                    tooltip: 'Error'.tl,
                    color: context.colorScheme.error,
                    icon: const Icon(PhosphorIconsRegular.warningCircle),
                    onPressed: () => showInfoDialog(
                      context: context,
                      title: 'Error'.tl,
                      content: DataSync().lastError!,
                    ),
                  ),
                IconButton(
                  tooltip: 'Upload data'.tl,
                  icon: const Icon(PhosphorIconsRegular.cloudArrowUp),
                  onPressed: () async {
                    DataSync().uploadData();
                  },
                ),
                IconButton(
                  tooltip: 'Download data'.tl,
                  icon: const Icon(PhosphorIconsRegular.cloudArrowDown),
                  onPressed: restore,
                ),
              ],
            ),
          ),
        ),
      );
    }
    return SliverAnimatedPaintExtent(
      duration: AppDuration.motion(context, AppDuration.standard),
      child: child,
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard(this.recent);
  final List<History> recent;

  @override
  Widget build(BuildContext context) {
    if (recent.isEmpty) {
      return const SliverToBoxAdapter();
    }
    final history = recent.first;
    final heroID = Object.hash('continue', history.id);
    final cover = comicCoverProvider(history);
    void openDetails({bool autoContinue = false}) {
      context.to(
        () => ComicPage(
          autoContinue: autoContinue,
          id: history.id,
          sourceKey: history.type.sourceKey,
          cover: history.cover,
          coverProvider: comicCoverProvider(history),
          title: history.title,
          heroID: heroID,
        ),
      );
    }

    final total = history.maxPage;
    return SliverToBoxAdapter(
      child: HomeResumeCard(
        title: history.title,
        source: history.type.sourceName ??
            (history.type.sourceKey == 'local'
                ? 'Local'.tl
                : history.type.sourceKey),
        position: '${(history.isVideo ? 'Last Watched' : 'Last Reading').tl}: '
            '${history.description}',
        progress: total != null && total > 0 && history.page > 0
            ? (history.page / total).clamp(0.0, 1.0)
            : null,
        heroID: heroID,
        cover: cover,
        isVideo: history.isVideo,
        onDetails: openDetails,
        onResume: () => openDetails(autoContinue: true),
      ),
    );
  }
}

class HomeResumeCard extends StatelessWidget {
  const HomeResumeCard({
    super.key,
    required this.title,
    required this.source,
    required this.position,
    required this.progress,
    required this.heroID,
    required this.cover,
    required this.isVideo,
    required this.onDetails,
    required this.onResume,
  });

  final String title;
  final String source;
  final String position;
  final double? progress;
  final int heroID;
  final ImageProvider? cover;
  final bool isVideo;
  final VoidCallback onDetails;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final resume = FilledButton.icon(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      ),
      onPressed: onResume,
      icon: Icon(isVideo ? PhosphorIconsFill.play : PhosphorIconsRegular.bookOpen),
      label: Text('Continue'.tl),
    );
    final record = Text(
      position,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: ts.s14.copyWith(color: colors.onSurfaceVariant),
    );
    const coverHeight = 136.0;
    return AppCard(
      onTap: onDetails,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        children: [
          Hero(
            tag: heroID,
            child: Container(
              width: 96,
              height: coverHeight,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: colors.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: cover == null
                  ? const Icon(PhosphorIconsRegular.image)
                  : Image(
                      image: cover!,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stack) =>
                          const Icon(PhosphorIconsRegular.imageBroken),
                    ),
            ),
          ),
          const SizedBox(width: AppSpacing.lg),
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: coverHeight),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        source,
                        style: ts.s12.copyWith(color: colors.primary),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: ts.s18.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: AppSpacing.xs),
                      OverflowBar(
                        alignment: MainAxisAlignment.spaceBetween,
                        spacing: AppSpacing.sm,
                        overflowSpacing: AppSpacing.xs,
                        children: [record, resume],
                      ),
                      if (progress != null) ...[
                        const SizedBox(height: AppSpacing.sm),
                        AppAnimatedProgress(
                          value: progress,
                          borderRadius: BorderRadius.circular(AppRadius.track),
                          backgroundColor: colors.surfaceContainerHighest,
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HomeBentoGrid extends StatelessWidget {
  const _HomeBentoGrid({
    required this.followCount,
    required this.animeCount,
    required this.imageCount,
  });

  final int? followCount;
  final int? animeCount;
  final int? imageCount;

  int get _availableUpdates {
    int c = 0;
    ComicSourceManager().availableUpdates.forEach((key, version) {
      var source = ComicSource.find(key);
      if (source != null && source.isEnabled) {
        if (SourceInstallation.isNewer(source, version)) {
          c++;
        }
      }
    });
    return c;
  }

  @override
  Widget build(BuildContext context) {
    final updates = _availableUpdates;
    final tasks = DownloadQueue().tasks;
    final tiles =
        <
          ({
            IconData icon,
            String label,
            int? count,
            int updates,
            VoidCallback onTap,
          })
        >[
          (
            icon: PhosphorIconsRegular.folder,
            label: 'Local'.tl,
            count: LocalManager().count,
            updates: 0,
            onTap: () => context.to(() => const LocalComicsPage()),
          ),
          (
            icon: PhosphorIconsRegular.puzzlePiece,
            label: 'Comic Source'.tl,
            count: ComicSource.all().length,
            updates: updates,
            onTap: () => context.to(() => const ComicSourcePage()),
          ),
          (
            icon: PhosphorIconsRegular.image,
            label: 'Image Favorites'.tl,
            count: imageCount,
            updates: 0,
            onTap: () => context.to(() => const ImageFavoritesPage()),
          ),
          if (isHomeBangumiCalendarShown)
            (
              icon: PhosphorIconsRegular.calendarBlank,
              label: "Today's anime".tl,
              count: animeCount,
              updates: 0,
              onTap: () => context.to(() => const BangumiCalendarPage()),
            )
          else
            (
              icon: PhosphorIconsRegular.arrowsClockwise,
              label: 'Follow Updates'.tl,
              count: followCount,
              updates: followCount ?? 0,
              onTap: () => context.to(() => const FollowUpdatesPage()),
            ),
        ];
    void openDownloads() {
      showSubPage(context, const DownloadingPage());
    }

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.crossAxisExtent;
          final scaled = MediaQuery.textScalerOf(context).scale(14);
          final columns = width >= (144 + scaled * 2) * 4 ? 4 : 2;
          return SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              mainAxisExtent: 60 + scaled * 2.6,
            ),
            delegate: SliverChildBuilderDelegate((context, index) {
              final tile = tiles[index];
              return HomeShortcut(
                icon: tile.icon,
                label: tile.label,
                count: tile.count,
                updates: tile.updates,
                onTap: tile.onTap,
                onDownloads: index == 0 && tasks.isNotEmpty ? openDownloads : null,
                taskCount: tasks.length,
                paused: tasks.isNotEmpty && !DownloadQueue().hasActiveDownloads,
              );
            }, childCount: tiles.length),
          );
        },
      ),
    );
  }
}

class HomeShortcut extends StatelessWidget {
  const HomeShortcut({
    super.key,
    required this.icon,
    required this.label,
    required this.count,
    required this.updates,
    required this.onTap,
    this.onDownloads,
    this.taskCount = 0,
    this.paused = false,
  });

  final IconData icon;
  final String label;
  final int? count;
  final int updates;
  final VoidCallback onTap;
  final VoidCallback? onDownloads;
  final int taskCount;
  final bool paused;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return AppCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      onTap: onTap,
      onLongPress: onDownloads,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 48,
            child: Row(
              children: [
                Icon(icon, color: colors.primary, size: 22),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (count == null) Text('…',style:ts.s20) else AppAnimatedCounter(
                          count!,
                          style: ts.s20.copyWith(fontWeight: FontWeight.w600),
                        ),
                        if (updates > 0) ...[
                          const SizedBox(width: AppSpacing.sm),
                          Tooltip(
                            message: '@c updates'.tlParams({'c': updates}),
                            child: AppBadge(updates.toString(), highlighted: true),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (onDownloads != null)
                  IconButton(
                    tooltip: '@a Tasks'.tlParams({'a': taskCount}),
                    onPressed: onDownloads,
                    icon: paused || MediaQuery.disableAnimationsOf(context)
                        ? Icon(paused ? PhosphorIconsRegular.pauseCircle : PhosphorIconsRegular.arrowCircleDown)
                        : const _AnimatedDownloadingIcon(),
                  ),
              ],
            ),
          ),
          Flexible(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: ts.s14.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

class _History extends StatelessWidget {
  const _History(this.history, this.count);
  final List<History> history;
  final int count;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: SectionCard(
        icon: PhosphorIconsRegular.clockCounterClockwise,
        title: 'History'.tl,
        collapseKey: 'home_history',
        onTap: () => context.to(() => const HistoryPage()),
        actions: [if (count > 0) AppBadge(count.toString())],
        bodyPadding: EdgeInsets.zero,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (history.isEmpty) AppEmptyView.inline('No history yet'.tl),
            if (history.isNotEmpty)
              SizedBox(
                height: 136,
                child: HorizontalCoverList(
                  child: ListView.builder(
                    key: const PageStorageKey('history'),
                    scrollDirection: Axis.horizontal,
                    itemCount: history.length,
                    itemBuilder: (context, index) {
                      // Per section: a comic can be both in the history and local.
                      final heroID = Object.hash('history', history[index].id);
                      return ComicCoverButton(
                        comic: history[index],
                        heroID: heroID,
                        onTap: () {
                          context.to(
                            () => ComicPage(
                              id: history[index].id,
                              sourceKey: history[index].type.sourceKey,
                              cover: history[index].cover,
                              coverProvider: comicCoverProvider(history[index]),
                              title: history[index].title,
                              heroID: heroID,
                            ),
                          );
                        },
                      ).paddingHorizontal(8).paddingVertical(2);
                    },
                  ),
                ),
              ).paddingHorizontal(8).paddingTop(6).paddingBottom(12),
          ],
        ),
      ),
    );
  }
}

class _WatchLater extends StatefulWidget {
  const _WatchLater();

  @override
  State<_WatchLater> createState() => _WatchLaterState();
}

class _WatchLaterState extends State<_WatchLater> {
  var items = WatchLater().all(limit: 20);

  var count = WatchLater().count;

  void onChange() {
    if (mounted) {
      setState(() {
        items = WatchLater().all(limit: 20);
        count = WatchLater().count;
      });
    }
  }

  @override
  void initState() {
    WatchLater().addListener(onChange);
    super.initState();
  }

  @override
  void dispose() {
    WatchLater().removeListener(onChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const SliverToBoxAdapter();
    }
    return SliverToBoxAdapter(
      child: SectionCard(
        icon: PhosphorIconsRegular.clock,
        title: 'Watch Later'.tl,
        collapseKey: 'home_watch_later',
        onTap: () => context.to(() => const WatchLaterPage()),
        actions: [AppBadge(count.toString())],
        bodyPadding: EdgeInsets.zero,
        body: SizedBox(
          height: 136,
          child: HorizontalCoverList(
            child: ListView.builder(
              key: const PageStorageKey('watch-later'),
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                final heroID = Object.hash('watch_later', item.id);
                return ComicCoverButton(
                  comic: item,
                  heroID: heroID,
                  onTap: () => openWatchLater(item, heroID),
                ).paddingHorizontal(8).paddingVertical(2);
              },
            ),
          ),
        ).paddingHorizontal(8).paddingTop(6).paddingBottom(12),
      ),
    );
  }
}

class _Local extends StatefulWidget {
  const _Local();

  @override
  State<_Local> createState() => _LocalState();
}

class _LocalState extends State<_Local> {
  late List<LocalComic> local;
  late int count;

  void onLocalComicsChange() {
    setState(() {
      local = LocalManager().getRecent();
      count = LocalManager().count;
    });
  }

  @override
  void initState() {
    local = LocalManager().getRecent();
    count = LocalManager().count;
    LocalManager().addListener(onLocalComicsChange);
    super.initState();
  }

  @override
  void dispose() {
    LocalManager().removeListener(onLocalComicsChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: SectionCard(
        icon: PhosphorIconsRegular.folder,
        title: 'Local'.tl,
        collapseKey: 'home_local',
        onTap: () => context.to(() => const LocalComicsPage()),
        actions: [
          if (count > 0) AppBadge(count.toString()),
          if (local.isNotEmpty) const LocalImportButton(compact: true),
        ],
        bodyPadding: EdgeInsets.zero,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (local.isNotEmpty)
              SizedBox(
                height: 136,
                child: HorizontalCoverList(
                  child: ListView.builder(
                    key: const PageStorageKey('local'),
                    scrollDirection: Axis.horizontal,
                    itemCount: local.length,
                    itemBuilder: (context, index) {
                      final heroID = Object.hash('local', local[index].id);
                      return ComicCoverButton(
                        comic: local[index],
                        heroID: heroID,
                        onTap: () {
                          context.to(
                            () => ComicPage(
                              id: local[index].id,
                              sourceKey: local[index].sourceKey,
                              cover: local[index].cover,
                              coverProvider: comicCoverProvider(local[index]),
                              title: local[index].title,
                              heroID: heroID,
                            ),
                          );
                        },
                      ).paddingHorizontal(8).paddingVertical(2);
                    },
                  ),
                ),
              ).paddingHorizontal(8).paddingTop(6).paddingBottom(12),
            if (local.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'No local comics'.tl,
                        style: ts.s14.copyWith(
                          color: context.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const LocalImportButton(compact: true),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AnimatedDownloadingIcon extends StatefulWidget {
  const _AnimatedDownloadingIcon();

  @override
  State<_AnimatedDownloadingIcon> createState() =>
      __AnimatedDownloadingIconState();
}

class __AnimatedDownloadingIconState extends State<_AnimatedDownloadingIcon>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      lowerBound: -1,
      vsync: this,
      duration: AppDuration.downloadCycle,
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: context.colorScheme.primary,
                width: 2,
              ),
            ),
          ),
          clipBehavior: Clip.hardEdge,
          child: Transform.translate(
            offset: Offset(0, 18 * _controller.value),
            child: Icon(
              PhosphorIconsRegular.arrowDown,
              size: 16,
              color: context.colorScheme.primary,
            ),
          ),
        );
      },
    );
  }
}

class ImageFavorites extends StatefulWidget {
  const ImageFavorites({super.key, this.computed});

  final ImageFavoritesComputed? computed;

  @override
  State<ImageFavorites> createState() => _ImageFavoritesState();
}

class _ImageFavoritesState extends State<ImageFavorites> {
  final _chartKey = GlobalKey();
  ImageFavoritesComputed? get imageFavoritesCompute => widget.computed;
  int displayType = 0;

  @override
  Widget build(BuildContext context) {
    bool hasData =
        imageFavoritesCompute != null && !imageFavoritesCompute!.isEmpty;
    return SliverToBoxAdapter(
      child: SectionCard(
        icon: PhosphorIconsRegular.image,
        title: 'Image Favorites'.tl,
        collapseKey: 'home_image_favorites',
        onTap: () => context.to(() => const ImageFavoritesPage()),
        actions: [
          if (hasData) AppBadge(imageFavoritesCompute!.count.toString()),
        ],
        bodyPadding: EdgeInsets.zero,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!hasData) AppEmptyView.inline('No image favorites'.tl),
            if (hasData) const SizedBox(height: 8),
            if (hasData)
              SegmentedButton<int>(
                segments: [
                  ButtonSegment(value: 0, label: Text("Tags".tl)),
                  ButtonSegment(value: 1, label: Text("Authors".tl)),
                  ButtonSegment(value: 2, label: Text("Comics".tl)),
                ],
                selected: {displayType},
                showSelectedIcon: false,
                onSelectionChanged: (selection) => selectType(selection.single),
              ),
            if (hasData) const SizedBox(height: 8),
            if (hasData)
              buildChart(switch (displayType) {
                0 => imageFavoritesCompute!.tags,
                1 => imageFavoritesCompute!.authors,
                2 => imageFavoritesCompute!.comics,
                _ => [],
              }).paddingHorizontal(16).paddingBottom(8),
          ],
        ),
      ),
    );
  }
  void selectType(int type) {
    if (type == displayType) return;
    setState(() => displayType = type);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chart = _chartKey.currentContext;
      if (!mounted || chart == null || displayType != type) return;
      Scrollable.ensureVisible(
        chart,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: AppDuration.motion(context, AppDuration.standard),
        curve: AppCurves.scroll,
      );
    });
  }

  Widget buildChart(List<TextWithCount> data) {
    if (data.isEmpty) {
      return const SizedBox();
    }
    return KeyedSubtree(
      key: _chartKey,
      child: _FavoritesChart(
        key: PageStorageKey('image-favorites-chart-$displayType'),
        data: data,
        enableTranslation: displayType != 2,
      ),
    );
  }
}

class _FavoritesChart extends StatefulWidget {
  const _FavoritesChart({
    super.key,
    required this.data,
    required this.enableTranslation,
  });

  final List<TextWithCount> data;
  final bool enableTranslation;

  @override
  State<_FavoritesChart> createState() => _FavoritesChartState();
}

class _FavoritesChartState extends State<_FavoritesChart>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: AppDuration.layout,
  );
  late final _growth = _controller.drive(CurveTween(curve: AppCurves.panel));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller.duration = AppDuration.scaled(AppDuration.layout);
    if (!AppMotion.chart(context)) {
      _controller.value = 1;
    } else if (_controller.isDismissed) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final maxCount = widget.data
        .map((e) => e.count)
        .reduce((a, b) => a > b ? a : b);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 164),
      child: SingleChildScrollView(
        child: Column(
          children: [
            for (final item in widget.data)
              _ChartLine(
                growth: _growth,
                text: item.text,
                count: item.count,
                maxCount: maxCount,
                enableTranslation: widget.enableTranslation,
                onTap: (text) {
                  context.to(() => ImageFavoritesPage(initialKeyword: text));
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _ChartLine extends StatelessWidget {
  const _ChartLine({
    required this.growth,
    required this.text,
    required this.count,
    required this.maxCount,
    required this.enableTranslation,
    this.onTap,
  });

  final String text;

  final int count;

  final int maxCount;

  final bool enableTranslation;

  final void Function(String text)? onTap;

  final Animation<double> growth;

  @override
  Widget build(BuildContext context) {
    var label = text;
    if (App.locale.countryCode == 'CN' && enableTranslation) {
      label = label.translateTagsToCN;
    }
    if (enableTranslation && label.contains(':')) {
      label = label.split(':').last;
    }
    return Row(
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(AppRadius.xs),
          onTap: () {
            onTap?.call(text);
          },
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)
              .paddingHorizontal(4)
              .toAlign(Alignment.centerLeft)
              .fixWidth(MediaQuery.textScalerOf(context).scale(context.width > 600 ? 120 : 80)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: maxCount > 0 ? count / maxCount : 0,
            child: AnimatedBuilder(
              animation: growth,
              builder: (context, bar) => Transform.scale(
                scaleX: growth.value,
                alignment: Alignment.centerLeft,
                child: bar,
              ),
              child: Container(
                height: 18,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.track),
                  gradient: LinearGradient(
                    colors: [
                      context.colorScheme.primaryContainer,
                      context.colorScheme.primary,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          count.toString(),
          style: ts.s12,
        ).paddingHorizontal(4),
      ],
    ).minimumHeight(MediaQuery.textScalerOf(context).scale(28));
  }
}
