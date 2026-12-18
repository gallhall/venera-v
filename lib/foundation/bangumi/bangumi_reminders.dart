import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/bangumi/bangumi.dart';

/// Computes which currently-watching Bangumi subjects air today and have not
/// yet been reminded for today's date.
class BangumiAiringReminder {
  static const _dateKey = 'bangumiRemindedDate';
  static const _idsKey = 'bangumiRemindedIds';

  static String todayIso([DateTime? now]) {
    final d = now ?? DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }

  /// Returns newly due subjects for today and records them in [appdata.implicitData].
  static List<BangumiSubject> takeNewTodayReminders({
    required List<BangumiSubject> todayAiring,
    required Set<int> watchingIds,
    DateTime? now,
    Map<String, dynamic>? storage,
  }) {
    final store = storage ?? appdata.implicitData;
    final date = todayIso(now);
    final previousDate = store[_dateKey];
    final reminded = previousDate == date && store[_idsKey] is List
        ? (store[_idsKey] as List).whereType<int>().toSet()
        : <int>{};
    final due = <BangumiSubject>[
      for (final subject in todayAiring)
        if (watchingIds.contains(subject.id) && reminded.add(subject.id))
          subject,
    ];
    if (due.isNotEmpty) {
      store[_dateKey] = date;
      store[_idsKey] = reminded.toList();
      if (storage == null) {
        try {
          appdata.writeImplicitData();
        } catch (_) {
          // Tests without App.dataPath still exercise reminder selection.
        }
      }
    }
    return due;
  }

  /// Checks Bangumi's calendar and the user's watching list when enabled.
  static Future<List<BangumiSubject>> checkDueToday({DateTime? now}) async {
    if (appdata.settings['bangumiUpdateReminders'] != true ||
        !BangumiManager().isLoggedIn) {
      return const [];
    }
    final d = now ?? DateTime.now();
    final calendar = await BangumiManager().calendar();
    final watching = await BangumiManager().watching();
    if (calendar.length < d.weekday || watching.isEmpty) return const [];
    return takeNewTodayReminders(
      todayAiring: calendar[d.weekday - 1],
      watchingIds: watching,
      now: d,
    );
  }
}
