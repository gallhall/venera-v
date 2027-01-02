import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/duration_records.dart';
import 'package:venera/foundation/reading_stats.dart';
import 'package:venera/pages/reading_stats_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);
  try {
    sqlite3.version;
  } catch (_) {
    test('dashboard requires SQLite', () {}, skip: 'sqlite3 is not on PATH');
    return;
  }
  for (final (width, scale) in [(320.0, 1.5), (390.0, 1.0), (1200.0, 1.0)]) {
    testWidgets('calendar, work details and full ranking at $width', (
      tester,
    ) async {
      final db = sqlite3.openInMemory();
      addTearDown(db.dispose);
      DurationRecords().open(db, ':memory:');
      final now = DateTime.now();
      for (var i = 0; i < 12; i++) {
        DurationRecordTable.insert(
          db,
          DurationRecord(
            work: DurationWork(
              id: '$i',
              type: const ComicType(42),
              title: 'Title $i',
              cover: '',
            ),
            kind: i.isEven ? DurationKind.comic : DurationKind.anime,
            start: dayOf(now),
            seconds: 1200 - i,
            ep: i + 1,
            finished: i,
          ),
        );
      }
      await tester.binding.setSurfaceSize(Size(width, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: width == 390 ? ThemeData.dark() : ThemeData.light(),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: const ReadingStatsPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      final calendar = find.text('Activity calendar'.tl);
      final ranking = find.text('Work ranking'.tl);
      expect(
        tester.getTopLeft(calendar).dy == tester.getTopLeft(ranking).dy,
        width >= 840,
      );
      await tap(
        find.byTooltip(RegExp(r'^[0-9]{4}\.[0-9]{2}\.[0-9]{2} ·')).first,
      );
      expect(find.text('Title 11'), findsOneWidget);
      await tap(find.byTooltip('Close'.tl));
      await tap(find.text('Title 0'));
      expect(find.text('Work statistics'.tl), findsOneWidget);
      final summary = find.ancestor(
        of: find.text('Open'.tl),
        matching: find.byType(AppCard),
      );
      expect(
        find.descendant(
          of: summary,
          matching: find.byIcon(PhosphorIconsRegular.bookOpen),
        ),
        findsOneWidget,
      );
      await tap(find.byTooltip('Close'.tl));
      await tap(find.text('Chapters / episodes'.tl));
      expect(find.text('Title 11'), findsOneWidget);
      await tap(find.text('Full ranking (@n)'.tlParams({'n': 12})));
      expect(find.text('Work ranking'.tl), findsNWidgets(2));
      await tap(find.text('Title 11').last);
      await tap(find.byTooltip('Close'.tl).last);
      expect(ranking, findsNWidgets(2));
      await tap(find.text('Title 11').last);
      await tap(width == 390 ? find.byType(ListTile).last : find.text('Open'.tl));
      expect(find.text('Work statistics'.tl), findsNothing);
      expect(ranking, findsOneWidget);
      await tester.dragFrom(Offset(width / 2, 100), const Offset(0, 5000));
      await tester.pumpAndSettle();
      for (final label in ['Year', 'All Time', 'Day', 'Week', 'Month']) {
        await tap(find.text(label.tl).first);
      }
      await tap(find.byTooltip('Previous period'.tl));
      expect(find.text('Nothing in this period'.tl), findsOneWidget);
      await tap(find.byTooltip('Next period'.tl));
      expect(calendar, findsOneWidget);
    });
  }
}
