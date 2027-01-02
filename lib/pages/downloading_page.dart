import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/foundation/video_cache.dart';
import 'package:venera/network/download.dart';
import 'package:venera/pages/bangumi/anime_cache_page.dart';
import 'package:venera/pages/video/video_cache_widgets.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/translations.dart';
import 'package:venera/network/download_queue.dart';

class DownloadingPage extends StatefulWidget {
  const DownloadingPage({super.key, this.initialSubjectId, this.initialGroupKey,
    this.initialEpisodeId, this.initialChapterId});
  final int? initialSubjectId;
  final String? initialGroupKey;
  final int? initialEpisodeId;
  final String? initialChapterId;

  @override
  State<DownloadingPage> createState() => _DownloadingPageState();
}

class _DownloadingPageState extends State<DownloadingPage> {
  late final VoidCallback stopWatching;
  late final VideoCacheController cache;
  late bool anime;
  final collapsed = <String>{};
  final groupKeys = <String, GlobalKey>{};
  final episodeKeys = <String, GlobalKey>{};
  bool positioned = false;

  List<DownloadTask> get comics => DownloadQueue().serialTasks.toList();
  String? get targetGroup => widget.initialGroupKey ??
      (widget.initialSubjectId == null ? null : 'bangumi:${widget.initialSubjectId}');

  @override
  void initState() {
    super.initState();
    var tasks = DownloadQueue().tasks;
    anime = targetGroup != null || (tasks.any((t) => t is VideoDownloadTask) &&
      !DownloadQueue().serialTasks.any((t) => !t.isPaused));
    stopWatching = DownloadQueue().watchTasks(update, serialOnly: true);
    cache = VideoCacheController()..addListener(update);
  }

  @override
  void dispose() {
    stopWatching();
    cache.removeListener(update);
    cache.dispose();
    super.dispose();
  }

  void update() {
    if (mounted) {
      setState(() {});
    }
  }

  void position() {
    if (positioned || targetGroup == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || positioned) {
        return;
      }
      VideoCacheEntry? episode;
      for (var entry in cache.snapshot.entries) {
        if (entry.groupKey == targetGroup &&
            ((widget.initialEpisodeId != null && entry.bangumiEpisodeId == widget.initialEpisodeId) ||
             (widget.initialChapterId != null && entry.chapterId == widget.initialChapterId))) {
          episode = entry;
          break;
        }
      }
      var target = (episode == null ? groupKeys[targetGroup] : episodeKeys[episode.key])?.currentContext;
      if (target != null) {
        positioned = true;
        Scrollable.ensureVisible(target, alignment: 0.1);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    position();
    return SubPage(title: 'Downloads'.tl,
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(AppSpacing.md),
          child: SizedBox(
            width: 240 * MediaQuery.textScalerOf(context).scale(14) / 14,
            child: SegmentedButton<bool>(
              expandedInsets: EdgeInsets.zero,
              style: SegmentedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
              ),
              segments: [
                ButtonSegment(value: false, label: Text('Comics'.tl)),
                ButtonSegment(value: true, label: Text('Anime'.tl)),
              ],
              selected: {anime},
              onSelectionChanged: (value) => setState(() => anime = value.single),
            ),
          ),
        ),
        if (DownloadQueue().unrestored.isNotEmpty) buildUnrestored(),
        Expanded(child: anime ? buildCache() : buildComics()),
      ]));
  }

  Widget buildEmpty() => AppEmptyView(
    text: 'No downloads'.tl,
    icon: PhosphorIconsRegular.checkCircle,
  );

  Widget buildComics() {
    final tasks = comics;
    if (tasks.isEmpty) return buildEmpty();
    return ListView(
      key: const PageStorageKey('download-comics'),
      children: [
        buildTop(),
        for (final task in tasks) _DownloadTaskTile(key: ValueKey(task), task: task),
      ],
    );
  }

  /// Downloads kept as they were saved because their source is missing or
  /// failed to load: nothing else shows that they exist.
  Widget buildUnrestored() {
    var titles = DownloadQueue().unrestored;
    var named = titles.whereType<String>().toSet().take(3).join(', ');
    return AppCard(padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(PhosphorIconsRegular.warning, size: 20, color: context.colorScheme.error),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(
            '@count unfinished downloads could not be restored. Their source is missing or failed to load.'
                .tlParams({'count': titles.length}) + (named.isEmpty ? '' : '\n$named'),
            style: ts.s14)),
        ]),
        Align(alignment: Alignment.centerRight, child: Wrap(spacing: AppSpacing.xs, children: [
          TextButton(onPressed: () {
            var restored = DownloadQueue().retryUnrestored();
            context.showMessage(message: restored > 0
                ? '@count downloads restored'.tlParams({'count': restored})
                : 'Still cannot be restored'.tl);
          }, child: Text('Retry'.tl)),
          TextButton(onPressed: () => showConfirmDialog(context: context,
            title: 'Give up these downloads'.tl,
            content: 'They are removed from the list. Files already downloaded are kept.'.tl,
            onConfirm: DownloadQueue().forgetUnrestored), child: Text('Give up'.tl)),
        ])),
      ]));
  }

  Widget buildCache() {
    if (cache.loading) {
      return const AppLoadingView();
    }
    if (cache.error != null) {
      return AppErrorView(message: cache.error.toString(), retry: cache.refresh);
    }
    if (cache.snapshot.groups.isEmpty) {
      return buildEmpty();
    }
    final failed = cache.snapshot.entries.where(
      (entry) => !entry.completed && entry.failure != null && entry.task != null,
    ).toList();
    return SingleChildScrollView(key: const PageStorageKey('download-anime'), child: Column(children: [
      AppCard(padding: const EdgeInsets.all(AppSpacing.lg), child: Wrap(
        spacing: AppSpacing.lg, runSpacing: AppSpacing.sm, children: [
          Text('${'Download speed'.tl}: ${bytesToReadableString(cache.snapshot.speed)}/s', style: ts.s14),
          Text('${'Disk usage'.tl}: ${bytesToReadableString(cache.snapshot.diskUsage)}', style: ts.s14),
          if (failed.isNotEmpty)
            TextButton.icon(
              onPressed: () {
                for (final entry in failed) {
                  entry.task?.retryEpisode(entry.chapterId);
                }
              },
              icon: const Icon(PhosphorIconsRegular.arrowClockwise),
              label: Text('Retry failed (@count)'.tlParams({'count': failed.length})),
            ),
        ])),
      for (var group in cache.snapshot.groups) buildGroup(group),
      SizedBox(height: context.padding.bottom + AppSpacing.lg),
    ]));
  }

  Widget buildGroup(VideoCacheGroup group) {
    var title = group.title ?? 'Other'.tl;
    var closed = collapsed.contains(group.key);
    return AppCard(key: groupKeys.putIfAbsent(group.key, () => GlobalKey()),
      highlighted: group.key == targetGroup, padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(borderRadius: BorderRadius.circular(AppRadius.sm),
            child: SizedBox(width: 48, height: 68, child: group.cover == null
              ? const AppIconBox(PhosphorIconsRegular.filmStrip)
              : Image(image: CachedImageProvider(group.cover!), fit: BoxFit.cover))),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: ts.s14.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: AppSpacing.xs),
            Text('${bytesToReadableString(group.diskUsage)} \u00b7 ${bytesToReadableString(group.speed)}/s',
              style: ts.s12.copyWith(color: context.colorScheme.onSurfaceVariant)),
          ])),
          IconButton(tooltip: 'Anime information'.tl, icon: const Icon(PhosphorIconsRegular.info),
            onPressed: () => openCachedAnimeInformation(context, group)),
          IconButton(tooltip: 'Open'.tl, icon: const Icon(PhosphorIconsRegular.arrowSquareOut),
            onPressed: () => showSubPage(context, AnimeCachePage(subjectId: group.subjectId,
              groupKey: group.key, title: title))),
        ]),
        Wrap(spacing: AppSpacing.xs, children: [
          IconButton(tooltip: (closed ? 'Expand' : 'Collapse').tl,
            icon: Icon(closed ? PhosphorIconsRegular.caretDown : PhosphorIconsRegular.caretUp), onPressed: () => setState(() {
              if (!collapsed.add(group.key)) {
                collapsed.remove(group.key);
              }
            })),
          TextButton.icon(icon: const Icon(PhosphorIconsRegular.pause, size: 18), label: Text('Pause all'.tl),
            onPressed: () {
              for (var entry in group.entries.where((e) => !e.completed)) {
                entry.task?.pauseEpisode(entry.chapterId);
              }
            }),
          TextButton.icon(icon: const Icon(PhosphorIconsRegular.play, size: 18), label: Text('Resume all'.tl),
            onPressed: () {
              for (var entry in group.entries.where((e) => !e.completed)) {
                entry.task?.resumeEpisode(entry.chapterId);
              }
            }),
          TextButton.icon(
            icon: Icon(PhosphorIconsRegular.trash, size: 18, color: context.colorScheme.onSurface), label: Text('Delete all'.tl),
            onPressed: () async {
              var confirmed = false;
              await showConfirmDialog(context: context, title: 'Delete all'.tl,
                content: 'Delete all cached files of this anime?'.tl,
                confirmText: 'Delete'.tl, onConfirm: () => confirmed = true);
              if (!confirmed) {
                return;
              }
              for (var entry in group.entries.where((e) => !e.completed)) {
                entry.task?.pauseEpisode(entry.chapterId);
              }
              for (var entry in group.entries) {
                await deleteCachedEpisode(entry);
              }
              await cache.refresh();
            }),
        ]),
        if (!closed) ...[
          const Divider(),
          for (var entry in group.entries)
            VideoCacheEpisodeRow(key: episodeKeys.putIfAbsent(entry.key, () => GlobalKey()),
              entry: entry, onChanged: cache.refresh),
        ],
      ]));
  }

  Widget buildTop() {
    final queue = DownloadQueue();
    final active = queue.serialActive;
    final failed = comics.where((t) => t.isError && !queue.isQueued(t)).length;
    final waiting = comics.where(queue.isQueued).length;
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          AppIconBox(active ? PhosphorIconsRegular.downloadSimple
              : failed > 0 ? PhosphorIconsRegular.warningCircle : PhosphorIconsRegular.pause),
          const SizedBox(width: AppSpacing.md),
          Expanded(child: Text([
            'Tasks: @count'.tlParams({'count': comics.length}),
            if (waiting > 0) '${'Queued'.tl} $waiting',
            if (active) '${bytesToReadableString(queue.firstInLine?.speed ?? 0)}/s',
          ].join(' · '), style: ts.s14.copyWith(fontWeight: FontWeight.w600))),
        ]),
        const SizedBox(height: AppSpacing.sm),
        Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.xs, children: [
          FilledButton.tonalIcon(
            icon: Icon(active ? PhosphorIconsRegular.pause : PhosphorIconsRegular.play, size: 18),
            label: Text((active ? 'Pause all' : 'Resume all').tl),
            onPressed: active ? queue.pauseSerial : queue.resumeSerial,
          ),
          if (failed > 0)
            TextButton.icon(
              onPressed: queue.retryFailedComics,
              icon: const Icon(PhosphorIconsRegular.arrowClockwise),
              label: Text('Retry failed (@count)'.tlParams({'count': failed})),
            ),
        ]),
      ]),
    );
  }
}

class _DownloadTaskTile extends StatefulWidget {
  const _DownloadTaskTile({required this.task, super.key});

  final DownloadTask task;

  @override
  State<_DownloadTaskTile> createState() => _DownloadTaskTileState();
}

class _DownloadTaskTileState extends State<_DownloadTaskTile> {
  late DownloadTask task;

  @override
  void initState() {
    task = widget.task;
    task.addListener(update);
    super.initState();
  }

  @override
  void dispose() {
    task.removeListener(update);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _DownloadTaskTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.task != widget.task) {
      task.removeListener(update);
      task = widget.task;
      task.addListener(update);
    }
  }

  void update() {
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final queue = DownloadQueue();
    final waiting = queue.isQueued(task);
    final retrying = queue.hasPendingRetry(task);
    final failed = task.isError && !waiting;
    final canPause = waiting || !task.isPaused;
    final status = waiting ? 'Queued'.tl
        : retrying ? 'Retrying automatically...'.tl
        : failed ? task.message
        : task.isPaused ? 'Paused'.tl : task.message;
    final colors = context.colorScheme;
    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 56,
            height: 78,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.md),
              color: colors.surfaceContainerHigh,
            ),
            clipBehavior: Clip.antiAlias,
            child: task.cover == null
                ? null
                : Image(
                    image: CachedImageProvider(task.cover!),
                    errorBuilder: (_, _, _) => const Icon(PhosphorIconsRegular.imageBroken),
                    filterQuality: FilterQuality.medium,
                    fit: BoxFit.cover,
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  task.title,
                  style: ts.s14.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 8),
                Text(
                  status,
                  style: ts.s12.copyWith(
                    color: failed ? colors.error : colors.onSurfaceVariant,
                  ),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 8),
                AppAnimatedProgress(
                  value: task.progress.clamp(0.0, 1.0),
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(AppRadius.track),
                  color: failed
                      ? colors.error
                      : task.isPaused ? colors.outline : colors.primary,
                  backgroundColor: colors.surfaceContainerHighest,
                ),
                const SizedBox(height: 4),
                Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (task.progress > 0)
                      Text('${(task.progress.clamp(0, 1) * 100).floor()}%',
                        style: ts.s12.copyWith(color: colors.onSurfaceVariant)),
                    if (!identical(queue.firstInLine, task))
                      IconButton(
                        tooltip: 'Move To First'.tl,
                        icon: const Icon(PhosphorIconsRegular.arrowLineUp, size: 20),
                        onPressed: () => queue.moveToFirst(task),
                      ),
                    IconButton(
                      tooltip: (canPause ? 'Pause' : failed ? 'Retry' : 'Resume').tl,
                      icon: Icon(canPause ? PhosphorIconsRegular.pause
                          : failed ? PhosphorIconsRegular.arrowClockwise
                          : PhosphorIconsRegular.play, size: 20),
                      onPressed: () => canPause ? queue.pauseTask(task) : queue.resumeTask(task),
                    ),
                    IconButton(
                      tooltip: 'Cancel download'.tl,
                      icon: const Icon(PhosphorIconsRegular.x, size: 20),
                      onPressed: () => showConfirmDialog(
                        context: context,
                        title: 'Cancel download'.tl,
                        content: task.title,
                        confirmText: 'Confirm'.tl,
                        btnColor: colors.error,
                        onConfirm: () {
                          if (queue.tasks.contains(task)) task.cancel();
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
