part of 'reading_stats_page.dart';

void _openRecord(DurationRecord record) {
  final work = record.work;
  openWork(
    sourceKey: work.type.sourceKey,
    id: work.id,
    title: work.title,
    cover: work.cover,
    animeSubject: record.kind == DurationKind.anime ? work.subjectId : null,
  );
}

class _Cover extends StatelessWidget {
  const _Cover(this.record);
  final DurationRecord record;
  @override
  Widget build(BuildContext context) {
    final work = record.work;
    final provider = comicCoverProvider(
      Comic(
        work.title,
        work.cover,
        work.id,
        null,
        null,
        '',
        work.type.sourceKey,
        null,
        null,
      ),
      preferLocal: true,
    );
    final placeholder = ColoredBox(
      color: context.colorScheme.surfaceContainerHighest,
      child: Icon(
        record.kind == DurationKind.anime
            ? PhosphorIconsRegular.filmSlate
            : PhosphorIconsRegular.bookOpen,
        color: context.colorScheme.onSurfaceVariant,
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: SizedBox(
        width: 40,
        height: 56,
        child: provider == null
            ? placeholder
            : Image(
                image: provider,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}

void _showDay(BuildContext context, KindStats stats, DateTime day) {
  _showRecords(
    context,
    _date(day),
    stats.records.where((r) => dayOf(r.start) == day).toList(),
  );
}

String _completed(DurationKind kind, int count) =>
    (kind == DurationKind.anime ? '@n episodes watched' : '@n chapters read')
        .tlParams({'n': count});

String _progress(DurationRecord r) {
  final number = r.group == null ? '${r.ep}' : '${r.group}-${r.ep}';
  return [
    if (r.ep > 0)
      (r.kind == DurationKind.anime ? 'Episode @n' : 'Reached chapter @n')
          .tlParams({'n': number}),
    if (r.finished > 0) _completed(r.kind, r.finished),
    formatStatsDuration(r.seconds),
  ].join(' · ');
}

Future<void> _showRecords(
  BuildContext context,
  String title,
  List<DurationRecord> records, {
  WorkTotal? work,
  ValueChanged<DurationRecord> onChosen = _openRecord,
}) async {
  final multiDay = dayOf(records.first.start) != dayOf(records.last.start);
  final seconds = records.fold(0, (s, r) => s + r.seconds);
  final chosen = await showSidePanel<DurationRecord>(
    context,
    title: title,
    showCloseButton: true,
    heightFactor: 0.8,
    builder: (context) => ListView.builder(
      padding: const EdgeInsets.only(bottom: 20),
      itemCount: records.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return AppCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (work != null)
                  Row(
                    children: [
                      _Cover(work.records.last),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          work.work.title,
                          style: ts.s16.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                Text(
                  formatStatsDuration(seconds),
                  style: ts.s20.copyWith(
                    color: context.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (work != null) ...[
                  Text(
                    [
                      '@n days'.tlParams({'n': work.days.length}),
                      _completed(work.kind, work.finished),
                    ].join(' · '),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, work.records.last),
                    child: Text('Open'.tl),
                  ),
                ],
              ],
            ),
          );
        }
        final r = records[records.length - i];
        return ListTile(
          onTap: () => Navigator.pop(context, r),
          leading: work == null ? _Cover(r) : null,
          title: Text(
            work == null
                ? r.work.title
                : '${_date(r.start)}  ${_clock(r.start)}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            [
              if (work == null && multiDay) _date(r.start),
              if (work == null) _clock(r.start),
              _progress(r),
            ].join(' · '),
          ),
        );
      },
    ),
  );
  if (chosen != null && context.mounted) onChosen(chosen);
}

class _Ranking extends StatelessWidget {
  const _Ranking({
    required this.stats,
    required this.kind,
    required this.order,
    required this.onOrder,
  });
  final KindStats stats;
  final DurationKind? kind;
  final StatsOrder order;
  final ValueChanged<StatsOrder> onOrder;

  @override
  Widget build(BuildContext context) {
    final list = stats.ranking;
    final colors = context.colorScheme;
    final max = order.value(list.first);
    Widget tile(
      BuildContext context,
      int index, {
      ValueChanged<DurationRecord> onChosen = _openRecord,
    }) {
      final item = list[index];
      final value = order.value(item);
      return AppListTile(
        onTap: () => _showRecords(
          context,
          'Work statistics'.tl,
          item.records,
          work: item,
          onChosen: onChosen,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              SizedBox(
                width: 28,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${index + 1}',
                    style: ts.s16.copyWith(
                      color: index < 3
                          ? colors.primary
                          : colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              _Cover(item.records.last),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.work.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: ts.s14.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 5),
                    AppAnimatedProgress(chart:true,
                      value: max == 0 ? 0 : value / max,
                      borderRadius: BorderRadius.circular(AppRadius.track),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      [
                        formatStatsDuration(item.seconds),
                        '@n days'.tlParams({'n': item.days.length}),
                        _completed(item.kind, item.finished),
                      ].join(' · '),
                      style: ts.s12.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SectionCard(
      icon: PhosphorIconsRegular.trophy,
      title: 'Work ranking'.tl,
      bodyPadding: const EdgeInsets.symmetric(vertical: 8),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              spacing: 6,
              children: [
                for (final sort in StatsOrder.values)
                  AppChoiceChip(
                    label: switch (sort) {
                      StatsOrder.time => 'Duration'.tl,
                      StatsOrder.days => 'Active days'.tl,
                      StatsOrder.finished => switch (kind) {
                        null => 'Chapters / episodes'.tl,
                        DurationKind.comic => 'Chapters Read'.tl,
                        DurationKind.anime => 'Episodes Watched'.tl,
                      },
                    },
                    selected: order == sort,
                    onSelected: (_) => onOrder(sort),
                  ),
              ],
            ),
          ),
          for (var i = 0; i < list.length && i < 10; i++) tile(context, i),
          if (list.length > 10)
            TextButton(
              onPressed: () async {
                final chosen = await showSidePanel<DurationRecord>(
                  context,
                  title: 'Work ranking'.tl,
                  showCloseButton: true,
                  heightFactor: 0.85,
                  builder: (panel) => ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) => tile(
                      panel,
                      i,
                      onChosen: (record) => Navigator.pop(panel, record),
                    ),
                  ),
                );
                if (chosen != null && context.mounted) _openRecord(chosen);
              },
              child: Text('Full ranking (@n)'.tlParams({'n': list.length})),
            ),
        ],
      ),
    );
  }
}
