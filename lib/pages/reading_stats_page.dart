import 'dart:async';
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart' show Comic;
import 'package:venera/foundation/duration_records.dart';
import 'package:venera/foundation/reading_stats.dart';
import 'package:venera/pages/open_work.dart';
import 'package:venera/utils/translations.dart';

part 'reading_stats_charts.dart';
part 'reading_stats_works.dart';

String _two(int n) => n.toString().padLeft(2, '0');
String _date(DateTime t) => '${t.year}.${_two(t.month)}.${_two(t.day)}';
String _clock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

class ReadingStatsPage extends StatefulWidget {
  const ReadingStatsPage({super.key});

  @override
  State<ReadingStatsPage> createState() => _ReadingStatsPageState();
}

class _ReadingStatsPageState extends State<ReadingStatsPage>
    with WidgetsBindingObserver
    implements SessionParticipant {
  @override
  SessionMap get updateLocation => {
    'kind': 'stats',
    'date': selected?.toIso8601String(),
    'order': order.name,
  };
  Timer? _midnight;

  void _scheduleRefresh() {
    _midnight?.cancel();
    final time = DateTime.now();
    _midnight = Timer(dayOf(time, 1).difference(time), () {
      if (!mounted) return;
      reload();
      _scheduleRefresh();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      reload();
      _scheduleRefresh();
    }
  }

  static const _kindKey = 'readingStatsKind';
  static const _rangeKey = 'readingStatsRange';

  DurationKind? kind = DurationKind.values
      .where((value) => value.name == appdata.implicitData[_kindKey])
      .firstOrNull;
  StatsRange range = StatsRange.values.firstWhere(
    (value) => value.name == appdata.implicitData[_rangeKey],
    orElse: () => StatsRange.month,
  );
  StatsOrder order = StatsOrder.time;
  DateTime? selected;
  late DateTime now;
  late DateTime anchor;
  late KindStats stats;
  late bool hasRecords;

  @override
  void initState() {
    super.initState();
    final saved = RestoredLocation.of(context);
    selected = DateTime.tryParse(saved['date'] ?? '');
    order =
        StatsOrder.values.where((e) => e.name == saved['order']).firstOrNull ??
        order;
    WidgetsBinding.instance.addObserver(this);
    _scheduleRefresh();
    load();
    DurationRecords().addListener(reload);
  }

  @override
  void dispose() {
    _midnight?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    DurationRecords().removeListener(reload);
    super.dispose();
  }

  void reload() => setState(load);

  void load() {
    now = DateTime.now();
    anchor = rangeStart(range, selected ?? now) ?? now;
    final store = DurationRecords();
    hasRecords = store.kinds().isNotEmpty;
    stats = computeStats(
      store.period(range, anchor),
      kind: kind,
      range: range,
      anchor: anchor,
      now: now,
      order: order,
      rankingSize: null,
    );
  }

  void clear() {
    showConfirmDialog(
      context: context,
      title: 'Clear Statistics'.tl,
      content:
          'All reading and watching time records will be deleted. History is kept.'
              .tl,
      confirmText: 'Clear'.tl,
      btnColor: context.colorScheme.error,
      onConfirm: () {
        DurationRecords().clear();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final recording = appdata.settings['readingStatisticsEnabled'] != false;
    return Scaffold(
      body: AppContentWidth(
        child: SmoothCustomScrollView(
          slivers: [
            SliverAppbar(
              title: Text('Statistics'.tl),
              actions: [
                IconButton(
                  tooltip: 'Clear Statistics'.tl,
                  icon: const Icon(PhosphorIconsRegular.trashSimple),
                  onPressed: !hasRecords ? null : clear,
                ),
              ],
            ),
            SliverToBoxAdapter(
              child: AppSwitchTile(
                title: Text('Record reading and watching'.tl),
                value: recording,
                onChanged: (value) {
                  setState(() {
                    appdata.settings['readingStatisticsEnabled'] = value;
                  });
                  appdata.saveData(false);
                },
              ),
            ),
            const SliverPadding(padding: EdgeInsets.only(top: AppSpacing.sm)),
            SliverToBoxAdapter(child: buildFilters()),
            if (stats.works == 0)
              SliverFillRemaining(
                hasScrollBody: false,
                child: AppEmptyView(
                  icon: PhosphorIconsRegular.chartLineUp,
                  text: !hasRecords
                      ? (recording
                            ? 'No records yet. Time spent reading and watching is recorded from now on.'
                                  .tl
                            : 'Statistics recording is off.'.tl)
                      : 'Nothing in this period'.tl,
                ),
              )
            else
              SliverToBoxAdapter(child: dashboard(context)),
            const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
          ],
        ),
      ),
    );
  }

  Widget buildFilters() {
    Widget chip(String text, bool checked, VoidCallback change) =>
        AppChoiceChip(
          label: text.tl,
          selected: checked,
          onSelected: (_) {
            change();
            // Keep the filters local. A new visit starts at the current date.
            appdata.implicitData[_kindKey] = kind?.name ?? 'overview';
            appdata.implicitData[_rangeKey] = range.name;
            if (App.isInitialized) appdata.writeImplicitData();
            reload();
          },
        );
    final next = shiftPeriod(range, anchor, 1);
    final label = switch (range) {
      StatsRange.today => _date(anchor),
      StatsRange.week => '${_date(anchor)} – ${_date(dayOf(anchor, 6))}',
      StatsRange.month => '${anchor.year}.${_two(anchor.month)}',
      StatsRange.year => '${anchor.year}',
      StatsRange.all => '',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 24,
            children: [
              AppFilterGroup(
                children: [
                  chip('Overview', kind == null, () => kind = null),
                  chip(
                    'Comics',
                    kind == DurationKind.comic,
                    () => kind = DurationKind.comic,
                  ),
                  chip(
                    'Anime series',
                    kind == DurationKind.anime,
                    () => kind = DurationKind.anime,
                  ),
                ],
              ),
              AppFilterGroup(
                children: [
                  for (final r in StatsRange.values)
                    chip(
                      ['Day', 'Week', 'Month', 'Year', 'All Time'][r.index],
                      range == r,
                      () {
                        range = r;
                        selected = null;
                      },
                    ),
                ],
              ),
            ],
          ),
          if (range != StatsRange.all)
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Previous period'.tl,
                      icon: const Icon(PhosphorIconsRegular.caretLeft),
                      onPressed: () {
                        selected = shiftPeriod(range, anchor, -1);
                        reload();
                      },
                    ),
                    Expanded(
                      child: Text(
                        label,
                        style: ts.s16.copyWith(fontWeight: FontWeight.w600),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    if (!next.isAfter(now))
                      TextButton(
                        onPressed: () {
                          selected = null;
                          reload();
                        },
                        child: Text('Today'.tl),
                      ),
                    IconButton(
                      tooltip: 'Next period'.tl,
                      icon: const Icon(PhosphorIconsRegular.caretRight),
                      onPressed: next.isAfter(now)
                          ? null
                          : () {
                              selected = next;
                              reload();
                            },
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget dashboard(BuildContext context) {
    final primary = [
      if (range != StatsRange.today)
        _Calendar(stats: stats, range: range, anchor: anchor),
      _Trend(stats: stats, range: range),
      if (range != StatsRange.today) _Habits(stats: stats, range: range),
    ];
    final ranking = _Ranking(
      stats: stats,
      kind: kind,
      order: order,
      onOrder: (value) {
        setState(() {
          order = value;
          stats.ranking.sort(order.compare);
        });
      },
    );
    return LayoutBuilder(
      builder: (context, box) {
        final wide =
            box.maxWidth >= MediaQuery.textScalerOf(context).scale(840);
        return Column(
          children: [
            _Summary(stats: stats, kind: kind, range: range),
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 6, child: Column(children: primary)),
                  Expanded(flex: 5, child: ranking),
                ],
              )
            else ...[
              ...primary,
              ranking,
            ],
          ],
        );
      },
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.stats,
    required this.kind,
    required this.range,
  });
  final KindStats stats;
  final DurationKind? kind;
  final StatsRange range;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final previous = stats.previous;
    final figures = [
      ('Works', '${stats.works}'),
      if (kind != DurationKind.anime) ('Chapters Read', '${stats.chapters}'),
      if (kind != DurationKind.comic)
        ('Episodes Watched', '${stats.finished - stats.chapters}'),
      if (range != StatsRange.today) ...[
        if (kind == null) ...[
          ('Reading Time', formatStatsDuration(stats.readingSeconds)),
          (
            'Watching Time',
            formatStatsDuration(stats.seconds - stats.readingSeconds),
          ),
        ],
        ('Active days', '${stats.days.length}'),
        (
          'Per active day',
          formatStatsDuration(stats.seconds ~/ stats.days.length),
        ),
        ('Current streak', '@n days'.tlParams({'n': stats.streak})),
        ('Longest streak', '@n days'.tlParams({'n': stats.longest})),
      ],
    ];
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(switch (kind) {
            null => 'Total time'.tl,
            DurationKind.comic => 'Reading Time'.tl,
            DurationKind.anime => 'Watching Time'.tl,
          }, style: ts.s14.copyWith(color: colors.onSurfaceVariant)),
          Wrap(
            spacing: 16,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: AppAnimatedCounter(
                  stats.seconds,
                  format: formatStatsDuration,
                  chart: true,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.primary,
                  ),
                ),
              ),
              if (previous != null)
                Text(
                  '@period · @time'.tlParams({
                    'period': [
                      'Previous day',
                      'Previous week',
                      'Previous month',
                      'Previous year',
                    ][range.index].tl,
                    'time': previous == 0
                        ? formatStatsDuration(0)
                        : '${formatStatsDuration(previous)}  ${stats.seconds >= previous ? "+" : ""}${((stats.seconds - previous) * 100 / previous).toStringAsFixed(1)}%',
                  }),
                  style: ts.s12.copyWith(color: colors.onSurfaceVariant),
                ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, box) {
              final capacity =
                  (box.maxWidth / MediaQuery.textScalerOf(context).scale(84))
                      .floor();
              final count = capacity >= figures.length
                  ? figures.length
                  : capacity >= 3
                  ? 3
                  : capacity.clamp(1, 2);
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final (label, value) in figures)
                    SizedBox(
                      width: (box.maxWidth + 12) / count - 12.1,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            label.tl,
                            style: ts.s12.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              value,
                              style: ts.s16.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// 1 h 5 min, 12 min, < 1 min.
String formatStatsDuration(int seconds) {
  if (seconds == 0) return '@m min'.tlParams({'m': 0});
  var minutes = seconds ~/ 60;
  if (minutes == 0) return '< 1 min'.tl;
  var h = minutes ~/ 60;
  var m = minutes % 60;
  if (h == 0) return '@m min'.tlParams({'m': m});
  if (m == 0) return '@h h'.tlParams({'h': h});
  return '@h h @m min'.tlParams({'h': h, 'm': m});
}
