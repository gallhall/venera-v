import 'package:venera/foundation/duration_records.dart';

/// The time range the stats page shows.
enum StatsRange { today, week, month, year, all }

/// Totals of one or both media types in a range, computed from 时长记录.
class KindStats {
  const KindStats({
    required this.seconds,
    required this.finished,
    required this.works,
    required this.buckets,
    required this.ranking,
    required this.records,
    required this.days,
    required this.hours,
    required this.weekdays,
    required this.streak,
    required this.longest,
    required this.previous,
    required this.chapters,
    required this.readingSeconds,
  });

  final List<DurationRecord> records;
  final Map<DateTime, int> days;
  final List<int> hours, weekdays;
  final int streak, longest, chapters, readingSeconds;
  final int? previous;

  /// Time spent reading or watching.
  final int seconds;

  /// Chapters read to the end, or episodes watched.
  final int finished;

  /// Different works read or watched.
  final int works;

  /// Seconds per bar of the chart: hours of today, days of the week or
  /// month, months of everything.
  final List<StatsBucket> buckets;

  /// Works in the selected sort order.
  final List<WorkTotal> ranking;
}

class StatsBucket {
  const StatsBucket(this.start, this.seconds);

  /// The start of the hour, day or month.
  final DateTime start;
  final int seconds;
}

/// The time spent on one work. Anime bound to one Bangumi subject count as
/// one work, whatever source they were played from.
class WorkTotal {
  final records = <DurationRecord>[];
  final days = <DateTime>{};
  int seconds = 0;
  int finished = 0;
  DurationWork get work => records.last.work;
  DurationKind get kind => records.last.kind;

  void add(DurationRecord record, DateTime day) {
    records.add(record);
    days.add(day);
    seconds += record.seconds;
    finished += record.finished;
  }
}

enum StatsOrder {
  time,
  days,
  finished;

  int compare(WorkTotal a, WorkTotal b) {
    final result = value(b).compareTo(value(a));
    if (result != 0) return result;
    final time = b.seconds.compareTo(a.seconds);
    return time != 0
        ? time
        : b.records.last.start.compareTo(a.records.last.start);
  }

  int value(WorkTotal work) => switch (this) {
    time => work.seconds,
    days => work.days.length,
    finished => work.finished,
  };
}

DateTime dayOf(DateTime t, [int offset = 0]) =>
    DateTime(t.year, t.month, t.day + offset);

DateTime shiftPeriod(StatsRange range, DateTime anchor, int offset) =>
    switch (range) {
      StatsRange.today => dayOf(anchor, offset),
      StatsRange.week => dayOf(anchor, offset * 7),
      StatsRange.month => DateTime(anchor.year, anchor.month + offset),
      StatsRange.year => DateTime(anchor.year + offset),
      StatsRange.all => anchor,
    };

/// Where [range] starts at [now]; null for everything. A day starts at local
/// midnight, a week on Monday.
DateTime? rangeStart(StatsRange range, DateTime now) {
  var today = DateTime(now.year, now.month, now.day);
  return switch (range) {
    StatsRange.today => today,
    StatsRange.week => DateTime(
      today.year,
      today.month,
      today.day - (today.weekday - DateTime.monday),
    ),
    StatsRange.month => DateTime(now.year, now.month),
    StatsRange.year => DateTime(now.year),
    StatsRange.all => null,
  };
}

/// What 时长记录 of [kind] add up to in [range] at [now]. A record belongs
/// to the hour, day or month it started in.
KindStats computeStats(
  Iterable<DurationRecord> records, {
  required DurationKind? kind,
  required StatsRange range,
  required DateTime now,
  DateTime? anchor,
  int? rankingSize = 10,
  StatsOrder order = StatsOrder.time,
}) {
  final from = rangeStart(range, anchor ?? now);
  final end = from == null ? null : shiftPeriod(range, from, 1);
  final before = from == null ? null : shiftPeriod(range, from, -1);
  // Compare an unfinished period with the same elapsed calendar portion.
  var cutoff = from;
  if (before != null && now.isBefore(end!)) {
    final sameTime = DateTime(
      before.year,
      range == StatsRange.year ? now.month : before.month,
      switch (range) {
        StatsRange.today => before.day,
        StatsRange.week => before.day + now.weekday - 1,
        StatsRange.year when now.month == 2 && now.day == 29 => 28,
        _ => now.day,
      },
      now.hour,
      now.minute,
      now.second,
      now.millisecond,
      now.microsecond,
    );
    if (sameTime.isBefore(from!)) cutoff = sameTime;
  }
  var previous = 0;
  final chosen = <DurationRecord>[];
  for (final r in records) {
    if ((kind != null && r.kind != kind) || r.start.isAfter(now)) continue;
    if (from != null && r.start.isBefore(from)) {
      if (!r.start.isBefore(before!) && r.start.isBefore(cutoff!)) {
        previous += r.seconds;
      }
    } else if (end == null || r.start.isBefore(end)) {
      chosen.add(r);
    }
  }
  chosen.sort((a, b) => a.start.compareTo(b.start));
  var seconds = 0, finished = 0, chapters = 0, readingSeconds = 0;
  final works = <(DurationKind, String), WorkTotal>{};
  final days = <DateTime, int>{};
  final hours = List.filled(24, 0);
  final weekdays = List.filled(7, 0);
  var streak = 0, longest = 0;
  for (final r in chosen) {
    seconds += r.seconds;
    finished += r.finished;
    if (r.kind == DurationKind.comic) {
      chapters += r.finished;
      readingSeconds += r.seconds;
    }
    final day = dayOf(r.start);
    if (!days.containsKey(day)) {
      streak = days.containsKey(dayOf(day, -1)) ? streak + 1 : 1;
      if (streak > longest) longest = streak;
    }
    days[day] = (days[day] ?? 0) + r.seconds;
    hours[r.start.hour] += r.seconds;
    weekdays[day.weekday - 1] += r.seconds;
    works.putIfAbsent((r.kind, workKey(r.work)), WorkTotal.new).add(r, day);
  }
  final last = end == null || now.isBefore(end) ? dayOf(now) : dayOf(end, -1);
  if (!days.containsKey(last) &&
      (last != dayOf(now) || !days.containsKey(dayOf(last, -1)))) {
    streak = 0;
  }
  final ranking = works.values.toList()..sort(order.compare);
  return KindStats(
    seconds: seconds,
    finished: finished,
    works: works.length,
    records: chosen,
    days: days,
    hours: hours,
    weekdays: weekdays,
    streak: streak,
    longest: longest,
    chapters: chapters,
    readingSeconds: readingSeconds,
    previous: before == null ? null : previous,
    buckets: _buckets(chosen, range, from ?? now),
    ranking: rankingSize == null ? ranking : ranking.take(rankingSize).toList(),
  );
}

/// One key per work; anime bound to a subject share the subject's.
String workKey(DurationWork work) => work.subjectId != null
    ? 'subject:${work.subjectId}'
    : '${work.type.value}:${work.id}';

List<StatsBucket> _buckets(
  List<DurationRecord> records,
  StatsRange range,
  DateTime now,
) {
  var starts = <DateTime>[];
  DateTime Function(DateTime) bucketOf;
  switch (range) {
    case StatsRange.today:
      var day = rangeStart(range, now)!;
      for (var h = 0; h < 24; h++) {
        starts.add(DateTime(day.year, day.month, day.day, h));
      }
      bucketOf = (t) => DateTime(t.year, t.month, t.day, t.hour);
    case StatsRange.week:
      var monday = rangeStart(range, now)!;
      for (var d = 0; d < 7; d++) {
        starts.add(DateTime(monday.year, monday.month, monday.day + d));
      }
      bucketOf = (t) => DateTime(t.year, t.month, t.day);
    case StatsRange.month:
      var first = rangeStart(range, now)!;
      var days = DateTime(first.year, first.month + 1, 0).day;
      for (var d = 1; d <= days; d++) {
        starts.add(DateTime(first.year, first.month, d));
      }
      bucketOf = (t) => DateTime(t.year, t.month, t.day);
    case StatsRange.year:
      for (var m = 1; m <= 12; m++) {
        starts.add(DateTime(now.year, m));
      }
      bucketOf = (t) => DateTime(t.year, t.month);
    case StatsRange.all:
      var first = records.isEmpty ? now : records.first.start;
      var month = DateTime(first.year, first.month);
      var last = DateTime(now.year, now.month);
      while (!month.isAfter(last)) {
        starts.add(month);
        month = DateTime(month.year, month.month + 1);
      }
      bucketOf = (t) => DateTime(t.year, t.month);
  }
  var sums = {for (var s in starts) s: 0};
  for (var r in records) {
    var b = bucketOf(r.start);
    if (sums.containsKey(b)) sums[b] = sums[b]! + r.seconds;
  }
  return [for (var s in starts) StatsBucket(s, sums[s]!)];
}
