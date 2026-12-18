import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_source/source_speed.dart';
import 'package:venera/utils/translations.dart';

export 'package:venera/foundation/comic_source/source_speed.dart'
    show SourceCheck, checkSourceSearch;

class SourceHealthPage extends StatefulWidget {
  const SourceHealthPage({super.key});

  @override
  State<SourceHealthPage> createState() => _SourceHealthPageState();
}

class _SourceHealthPageState extends State<SourceHealthPage> {
  final query = TextEditingController(text: 'a');
  final results = <ComicSource, SourceCheck>{};
  final active = <ComicSource>{};
  bool running = false;
  bool stopping = false;

  bool _hasSearch(ComicSource source) =>
      source.searchPageData?.loadPage != null ||
      source.searchPageData?.loadNext != null;

  bool _hasExplore(ComicSource source) => source.explorePages.any(
    (p) =>
        p.loadPage != null ||
        p.loadNext != null ||
        p.loadMultiPart != null ||
        p.loadMixed != null,
  );

  bool supported(ComicSource source) =>
      source.isEnabled && (_hasSearch(source) || _hasExplore(source));

  Future<void> run(List<ComicSource> sources, {bool retry = false}) async {
    final word = query.text.trim();
    if (running || word.isEmpty) return;
    if (!retry) results.clear();
    final queue = [
      for (final source in sources)
        if (supported(source) && ComicSource.all().contains(source)) source,
    ];
    if (queue.isEmpty) return;
    setState(() {
      running = true;
      stopping = false;
      for (final s in queue) {
        results.remove(s);
      }
    });
    final iterator = queue.iterator;
    Future<void> worker() async {
      while (mounted && !stopping && iterator.moveNext()) {
        final source = iterator.current;
        if (!supported(source) || !ComicSource.all().contains(source)) continue;
        setState(() => active.add(source));
        final SourceCheck result;
        if (_hasSearch(source)) {
          result = await checkSourceSearch(source.searchPageData!, word);
          SourceSpeedRegistry().record(
            source.key,
            elapsedMs: result.elapsed,
            ok: result.error == null,
          );
        } else {
          final page = source.explorePages.firstWhere(
            (p) =>
                p.loadPage != null ||
                p.loadNext != null ||
                p.loadMultiPart != null ||
                p.loadMixed != null,
          );
          result = await checkExploreFallback(page);
        }
        if (!mounted) return;
        setState(() {
          active.remove(source);
          results[source] = result;
        });
      }
    }

    await Future.wait(List.generate(3.clamp(1, queue.length), (_) => worker()));
    if (mounted) {
      setState(() {
        active.clear();
        running = false;
        stopping = false;
      });
    }
  }

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sources = ComicSource.all().toList();
    final colors = Theme.of(context).colorScheme;
    final okResults = results.values.where((r) => r.error == null).toList();
    final failedCount = results.values.where((r) => r.error != null).length;
    final avgMs = okResults.isEmpty
        ? null
        : (okResults.fold<int>(0, (s, r) => s + r.elapsed) / okResults.length)
              .round();
    return SubPage(
      title: 'Source health check'.tl,
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Checks each enabled source and measures its response time.'.tl,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: query,
            enabled: !running,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => run(sources),
            onChanged: (_) => setState(results.clear),
            decoration: InputDecoration(
              labelText: 'Search'.tl,
              border: AppRadius.inputBorder,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: running
                    ? stopping
                          ? null
                          : () => setState(() => stopping = true)
                    : query.text.trim().isEmpty || !sources.any(supported)
                    ? null
                    : () => run(sources),
                child: Text(
                  (running
                          ? stopping
                                ? 'Stopping after this source'
                                : 'Stop'
                          : 'Start check')
                      .tl,
                ),
              ),
              if (!running && failedCount > 0)
                TextButton(
                  onPressed: () => run(
                    sources.where((s) => results[s]?.error != null).toList(),
                    retry: true,
                  ),
                  child: Text(
                    'Retry failed (@count)'.tlParams({'count': failedCount}),
                  ),
                ),
            ],
          ),
          if (results.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              [
                'Available @ok'.tlParams({'ok': okResults.length}),
                'Failed @failed'.tlParams({'failed': failedCount}),
                if (avgMs != null) 'Average @ms ms'.tlParams({'ms': avgMs}),
              ].join(' · '),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          const Divider(),
          for (final source in sources)
            Builder(
              builder: (context) {
                final result = results[source];
                final checking = active.contains(source);
                final status = !source.isEnabled
                    ? 'Disabled'.tl
                    : !supported(source)
                    ? 'Unavailable'.tl
                    : checking
                    ? 'Checking'.tl
                    : result == null
                    ? 'Not checked'.tl
                    : result.error ??
                          '@count results'.tlParams({'count': result.count!});
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: checking
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          result == null
                              ? PhosphorIconsRegular.minusCircle
                              : result.error == null
                              ? PhosphorIconsRegular.checkCircle
                              : PhosphorIconsRegular.warningCircle,
                          color: result == null
                              ? colors.outline
                              : result.error == null
                              ? colors.primary
                              : colors.error,
                        ),
                  title: Text(source.name),
                  subtitle: Text(status),
                  trailing: result == null
                      ? null
                      : Text('${result.elapsed} ms'),
                );
              },
            ),
        ],
      ),
    );
  }
}
