part of 'reading_stats_page.dart';

class _Calendar extends StatefulWidget {
  const _Calendar({
    required this.stats,
    required this.range,
    required this.anchor,
  });
  final KindStats stats;
  final StatsRange range;
  final DateTime anchor;

  @override
  State<_Calendar> createState() => _CalendarState();
}

class _CalendarState extends State<_Calendar> {
  int? year;
  @override
  void didUpdateWidget(_Calendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stats != widget.stats) year = null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final days = widget.stats.days;
    final all = widget.range == StatsRange.all;
    final annual = all || widget.range == StatsRange.year;
    final shown = year ?? (all ? days.keys.last.year : widget.anchor.year);
    final years = days.keys.map((e) => e.year).toSet().toList();
    final peak = days.values.reduce((a, b) => a > b ? a : b);
    Color shade(int level) => Color.lerp(
      colors.surfaceContainerHighest,
      colors.primary,
      [0.0, 0.22, 0.46, 0.72, 1.0][level],
    )!;
    Widget cell(DateTime day, {bool tiny = false}) {
      final seconds = days[day];
      final level = seconds == null
          ? 0
          : peak == 0
          ? 1
          : (seconds * 4 / peak).ceil().clamp(1, 4);
      final active = seconds != null;
      final bg = shade(level);
      final label = active
          ? '${_date(day)} · ${formatStatsDuration(seconds)}'
          : _date(day);
      void open() => _showDay(context, widget.stats, day);
      if (tiny) {
        final square = DecoratedBox(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(AppRadius.xs),
          ),
          child: const SizedBox.expand(),
        );
        return Tooltip(
          message: label,
          child: active
              ? MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(onTap: open, child: square),
                )
              : square,
        );
      }
      return Tooltip(
        message: label,
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: active ? open : null,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${day.day}',
                  style: ts.s14.copyWith(
                    color: !active
                        ? colors.onSurfaceVariant
                        : bg.computeLuminance() > 0.179
                        ? Colors.black
                        : Colors.white,
                    fontWeight: active ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget month(DateTime first, {bool week = false}) {
      final offset = week ? 0 : first.weekday - 1;
      final length = week ? 7 : DateTime(first.year, first.month + 1, 0).day;
      return Column(
        children: [
          Row(
            children: [
              for (final d in _weekdays)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(d.tl, style: ts.s12),
                    ),
                  ),
                ),
            ],
          ),
          for (var row = 0; row < length + offset; row += 7)
            Row(
              children: [
                for (var i = row; i < row + 7; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: SizedBox(
                        height: MediaQuery.textScalerOf(context).scale(38),
                        child: i < offset || i >= length + offset
                            ? null
                            : cell(dayOf(first, i - offset)),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      );
    }

    Widget yearGrid() {
      final jan = DateTime(shown);
      final start = dayOf(jan, 1 - jan.weekday);
      final weeks = <DateTime>[];
      for (var d = start; d.year <= shown; d = dayOf(d, 7)) {
        weeks.add(d);
      }
      // Break at week boundaries so even narrow screens need no horizontal drag.
      return LayoutBuilder(
        builder: (context, box) {
          final rows = (weeks.length * 19 / box.maxWidth).ceil().clamp(1, 6);
          final columns = (weeks.length / rows).ceil();
          final side = (box.maxWidth / columns).clamp(1.0, 26.0);
          return Column(
            children: [
              for (var row = 0; row < weeks.length; row += columns)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      for (final monday in weeks.skip(row).take(columns))
                        SizedBox(
                          width: side,
                          child: Column(
                            children: [
                              SizedBox(
                                height: 22,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    dayOf(monday, 6).day <= 7 &&
                                            dayOf(monday, 6).year == shown
                                        ? '${dayOf(monday, 6).month}'
                                        : '',
                                    style: ts.s12,
                                  ),
                                ),
                              ),
                              for (var i = 0; i < 7; i++)
                                SizedBox(
                                  height: side,
                                  child: Padding(
                                    padding: const EdgeInsets.all(1),
                                    child: dayOf(monday, i).year == shown
                                        ? cell(dayOf(monday, i), tiny: true)
                                        : null,
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      );
    }

    return SectionCard(
      icon: PhosphorIconsRegular.calendarDots,
      title: 'Activity calendar'.tl,
      body: Column(
        children: [
          if (all)
            Wrap(
              spacing: 6,
              children: [
                for (final y in years)
                  AppChoiceChip(
                    label: '$y',
                    selected: y == shown,
                    onSelected: (_) => setState(() => year = y),
                  ),
              ],
            ),
          if (annual)
            AppAnimatedSwitcher(
              child: KeyedSubtree(key: ValueKey(shown), child: yearGrid()),
            )
          else
            month(widget.anchor, week: widget.range == StatsRange.week),
          const SizedBox(height: 10),
          Wrap(
            spacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('0', style: ts.s12),
              for (var i = 0; i <= 4; i++)
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: shade(i),
                    borderRadius: BorderRadius.circular(AppRadius.xs),
                  ),
                ),
              Text(formatStatsDuration(peak), style: ts.s12),
            ],
          ),
        ],
      ),
    );
  }
}

class _Trend extends StatelessWidget {
  const _Trend({required this.stats, required this.range});
  final KindStats stats;
  final StatsRange range;
  @override
  Widget build(BuildContext context) {
    final items = stats.buckets;
    return SectionCard(
      icon: PhosphorIconsRegular.chartLineUp,
      title: 'Time trend'.tl,
      actions: [
        if (range == StatsRange.today)
          IconButton(
            tooltip: 'Details'.tl,
            icon: const Icon(PhosphorIconsRegular.listBullets),
            onPressed: () => _showDay(context, stats, stats.days.keys.single),
          ),
      ],
      body: _Bars(
        values: [for (final b in items) b.seconds],
        labels: [
          for (final b in items)
            switch (range) {
              StatsRange.today => '${_two(b.start.hour)}:00',
              StatsRange.week => _weekdays[b.start.weekday - 1].tl,
              StatsRange.month => '${b.start.day}',
              StatsRange.year => '${b.start.month}',
              StatsRange.all => '${b.start.year}.${_two(b.start.month)}',
            },
        ],
        onTap: (i) {
          final start = items[i].start;
          if (range == StatsRange.year || range == StatsRange.all) {
            _showRecords(
              context,
              '${start.year}.${_two(start.month)}',
              stats.records
                  .where(
                    (r) =>
                        r.start.year == start.year &&
                        r.start.month == start.month,
                  )
                  .toList(),
            );
          } else if (range == StatsRange.today) {
            _showRecords(
              context,
              '${_two(start.hour)}:00',
              stats.records.where((r) => r.start.hour == start.hour).toList(),
            );
          } else {
            _showDay(context, stats, start);
          }
        },
      ),
    );
  }
}

class _Habits extends StatelessWidget {
  const _Habits({required this.stats, required this.range});
  final KindStats stats;
  final StatsRange range;
  @override
  Widget build(BuildContext context) {
    final best = stats.days.entries.reduce(
      (a, b) => a.value >= b.value ? a : b,
    );
    return SectionCard(
      icon: PhosphorIconsRegular.clock,
      title: 'Activity patterns'.tl,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('By Hour'.tl, style: ts.s16),
          _Bars(
            values: stats.hours,
            labels: [for (var h = 0; h < 24; h++) '${_two(h)}:00'],
          ),
          if (range != StatsRange.week) ...[
            const SizedBox(height: 20),
            Text('By weekday'.tl, style: ts.s16),
            _Bars(values: stats.weekdays, labels: _weekdays.tl),
          ],
          const SizedBox(height: 12),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
            ),
            leading: Icon(
              PhosphorIconsRegular.medal,
              color: context.colorScheme.primary,
            ),
            title: Text('Busiest day'.tl),
            subtitle: Text(
              '${_date(best.key)} · ${formatStatsDuration(best.value)}',
            ),
            onTap: () => _showDay(context, stats, best.key),
          ),
          Text(
            'Time is grouped by session start.'.tl,
            style: ts.s12.copyWith(color: context.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _Bars extends StatelessWidget {
  const _Bars({required this.values, required this.labels, this.onTap});
  final List<int> values;
  final List<String> labels;
  final ValueChanged<int>? onTap;
  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final peak = values.reduce((a, b) => a > b ? a : b);
    final height = onTap == null ? 88.0 : 124.0;
    String caption(int i) => '${labels[i]} · ${formatStatsDuration(values[i])}';
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth / values.length;
        final step =
            (MediaQuery.textScalerOf(
                      context,
                    ).scale(labels.first.length * 7 + 10) /
                    width)
                .ceil()
                .clamp(1, values.length);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Peak: @value'.tlParams({'value': caption(values.indexOf(peak))}),
              style: ts.s12.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            AppChartAnimation(
              key: ValueKey(Object.hashAll(values)),
              builder: (context, growth) => Row(
                children: [
                  for (final (i, v) in values.indexed)
                    Expanded(
                      child: Tooltip(
                        message: caption(i),
                        child: InkWell(
                          onTap: onTap == null || v == 0
                              ? null
                              : () => onTap!(i),
                          child: SizedBox(
                            height: height,
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Container(
                                width: (width * 0.72).clamp(0, 40),
                                height: v == 0
                                    ? 2
                                    : (v / peak * height).clamp(3, height) *
                                          growth,
                                decoration: BoxDecoration(
                                  color: v == 0
                                      ? colors.surfaceContainerHighest
                                      : v == peak
                                      ? colors.primary
                                      : colors.primary.withValues(alpha: 0.55),
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(AppRadius.track),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 5),
            Row(
              children: [
                for (var i = 0; i < values.length; i += step)
                  Expanded(
                    flex: (values.length - i).clamp(1, step),
                    child: Text(
                      values.length - i < step ? '' : labels[i],
                      textAlign: step == 1 ? TextAlign.center : TextAlign.start,
                      maxLines: 1,
                      softWrap: false,
                      style: ts.s12.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}
