import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_caches.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/video_cache.dart';
import 'package:venera/network/download.dart';
import 'package:venera/network/download_queue.dart';
import 'package:venera/pages/downloading_page.dart';
import 'settings_page.dart' show updateTask;
import 'package:venera/pages/local_comics_page.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/translations.dart';

/// Every storage area and cache of the app with its size, cleared one by one
/// or managed in place.
class StorageCachePage extends StatefulWidget {
  const StorageCachePage({
    super.key,
    this.caches,
    this.localSize,
    this.videoSize,
  });

  /// Tests supply their own.
  final AppCaches? caches;
  final Future<int> Function()? localSize;
  final Future<int> Function()? videoSize;

  @override
  State<StorageCachePage> createState() => _StorageCachePageState();
}

class _StorageCachePageState extends State<StorageCachePage> {
  late final caches = widget.caches ?? AppCaches();
  final sizes = <AppCache, int>{};
  int? localBytes;
  int? videoBytes;

  /// The caches being cleared.
  final clearing = <AppCache>{};
  int generation = 0;

  @override
  void initState() {
    super.initState();
    measure();
  }

  Future<int> _defaultLocalSize() async {
    var total = 0;
    for (final comic in LocalManager().getComics(LocalSortType.name)) {
      if (comic.isVideo) continue;
      try {
        total += await Directory(comic.baseDir).size;
      } catch (_) {}
    }
    return total;
  }

  Future<int> _defaultVideoSize() async {
    try {
      final tasks = DownloadQueue().tasks
          .whereType<VideoDownloadTask>()
          .toList();
      final locals = LocalManager()
          .getComics(LocalSortType.name)
          .where((c) => c.isVideo)
          .toList();
      final snapshot = await VideoCacheSnapshot.load(tasks, locals);
      return snapshot.diskUsage;
    } catch (_) {
      return 0;
    }
  }

  Future<void> measure() async {
    var run = ++generation;
    Future<void> measureLibrary() async {
      int l = 0, v = 0;
      try {
        l = await (widget.localSize ?? _defaultLocalSize)();
      } catch (_) {}
      try {
        v = await (widget.videoSize ?? _defaultVideoSize)();
      } catch (_) {}
      if (!mounted || run != generation) return;
      setState(() {
        localBytes = l;
        videoBytes = v;
      });
    }

    unawaited(measureLibrary());
    for (var cache in caches.all) {
      int size;
      try {
        size = await cache.size();
      } catch (_) {
        size = 0;
      }
      if (!mounted || run != generation) {
        return;
      }
      setState(() => sizes[cache] = size);
    }
  }

  Future<void> clear(List<AppCache> targets) async {
    setState(() => clearing.addAll(targets));
    try {
      for (var cache in targets) {
        try {
          if (cache == caches.updatePackages && targets.length == 1) {
            if (!await updateTask.clearPackages(caches)) {
              if (mounted) context.showMessage(message: 'Update in progress'.tl);
              return;
            }
          } else {
            await cache.clear();
          }
        } catch (e) {
          if (mounted) {
            context.showMessage(message: e.toString());
          }
        }
      }
    } finally {
      if (mounted) {
        setState(() => clearing.removeAll(targets));
        await measure();
      }
    }
    if (mounted) {
      context.showMessage(message: 'Cache cleared'.tl);
    }
  }

  Future<void> clearAll() async {
    var confirmed = false;
    await showConfirmDialog(
      context: context,
      title: 'Clear all caches'.tl,
      content: 'Downloads, favorites and history are kept.'.tl,
      confirmText: 'Clear'.tl,
      onConfirm: () => confirmed = true,
    );
    if (confirmed && mounted) {
      await clear(caches.all);
    }
  }

  Future<void> _trimPlaybackCache() async {
    await caches.trimPlaybackCache();
    if (mounted) await measure();
  }

  Future<void> editCacheLimit(int limitMb, ValueChanged<int> update) {
    return showInputDialog(
      context: context,
      title: '${'Set Cache Limit'.tl} (GB)',
      hintText: 'Size in GB'.tl,
      initialValue: formatCacheLimitGb(limitMb),
      onConfirm: (value) {
        final size = parseCacheLimitMb(value);
        if (size == null) return 'Invalid input'.tl;
        update(size);
        appdata.saveData();
        if (mounted) setState(() {});
        return null;
      },
    );
  }

  Widget _buildOverviewCard(
    BuildContext context, {
    required int totalCache,
    required bool cacheMeasured,
    required bool busy,
  }) {
    final colors = context.colorScheme;
    final comics = localBytes ?? 0;
    final videos = videoBytes ?? 0;
    final allMeasured = cacheMeasured && localBytes != null && videoBytes != null;
    final grandTotal = comics + videos + totalCache;

    Widget barSegment(int value, Color color) {
      if (value <= 0 || grandTotal <= 0) return const SizedBox.shrink();
      return Expanded(
        flex: ((value / grandTotal) * 1000).round().clamp(1, 1000),
        child: Container(color: color),
      );
    }

    Widget itemChip({
      required Color dot,
      required String title,
      required int? bytes,
      VoidCallback? onTap,
    }) {
      final sizeText = bytes == null
          ? 'Calculating...'.tl
          : bytesToReadableString(bytes);
      final body = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '$title · $sizeText',
              style: ts.s12.copyWith(color: colors.onSurfaceVariant),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            Icon(PhosphorIconsRegular.caretRight, size: 12, color: colors.primary),
          ],
        ],
      );
      if (onTap == null) return body;
      return InkWell(
        borderRadius: BorderRadius.circular(AppRadius.xs),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: body,
        ),
      );
    }

    return AppCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Total storage used'.tl, style: ts.s14),
                    Text(
                      allMeasured
                          ? bytesToReadableString(grandTotal)
                          : 'Calculating...'.tl,
                      style: ts.s18.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: busy ? null : clearAll,
                icon: const Icon(PhosphorIconsRegular.broom, size: 18),
                label: Text('Clear caches'.tl),
              ),
            ],
          ),
          if (grandTotal > 0) ...[
            const SizedBox(height: AppSpacing.sm),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.pill),
              child: SizedBox(
                height: 6,
                child: Row(
                  children: [
                    barSegment(comics, colors.primary),
                    barSegment(videos, colors.secondary),
                    barSegment(totalCache, colors.tertiary),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.xs,
            children: [
              itemChip(
                dot: colors.primary,
                title: 'Local comics'.tl,
                bytes: localBytes,
                onTap: () async {
                  await context.to(() => const LocalComicsPage());
                  if (mounted) unawaited(measure());
                },
              ),
              itemChip(
                dot: colors.secondary,
                title: 'Downloaded anime'.tl,
                bytes: videoBytes,
                onTap: () async {
                  await showSubPage(
                    context,
                    const DownloadingPage(initialGroupKey: 'all'),
                  );
                  if (mounted) unawaited(measure());
                },
              ),
              itemChip(
                dot: colors.tertiary,
                title: 'Total cache'.tl,
                bytes: cacheMeasured ? totalCache : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    var measured = sizes.length == caches.all.length;
    var total = sizes.values.fold<int>(0, (a, b) => a + b);
    var busy = clearing.isNotEmpty;
    final settings = appdata.settings;
    final cacheLimits = {
      caches.imageCache: (
        value: settings['cacheSize'] as int,
        update: (int size) {
          settings['cacheSize'] = size;
          CacheManager().setLimitSize(size);
        },
      ),
      caches.btPlaybackCache: (
        value: settings.btCacheLimitMb,
        update: (int size) {
          settings.btCacheLimitMb = size;
          unawaited(_trimPlaybackCache());
        },
      ),
    };
    return SubPage(
      title: 'Storage and cache'.tl,
      body: ListView(
        padding: EdgeInsets.only(
          bottom: context.padding.bottom + AppSpacing.lg,
        ),
        children: [
          _buildOverviewCard(
            context,
            totalCache: total,
            cacheMeasured: measured,
            busy: busy,
          ),
          for (var cache in caches.all)
            AppCard(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.md,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          cache.name.tl,
                          style: ts.s14.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          cache.description.tl,
                          style: ts.s12.copyWith(
                            color: context.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          sizes[cache] == null
                              ? 'Calculating...'.tl
                              : bytesToReadableString(sizes[cache]!),
                          style: ts.s12,
                        ),
                        if (cacheLimits[cache] case final limit?)
                          TextButton(
                            onPressed: busy
                                ? null
                                : () =>
                                      editCacheLimit(limit.value, limit.update),
                            child: Text(
                              '${'Cache Limit'.tl} · ${formatCacheLimitGb(limit.value)} GB',
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  if (clearing.contains(cache))
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: AppLoadingIndicator(),
                      ),
                    )
                  else
                    TextButton(
                      onPressed: busy ? null : () => clear([cache]),
                      child: Text('Clear'.tl),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
