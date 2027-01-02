import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/comic_source/source_speed.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/search_page.dart';
import 'package:venera/pages/search_result_page.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/translations.dart';

ComicSource source(
  String key, {
  bool searchable = true,
  SourceMediaType mediaType = SourceMediaType.comic,
}) => ComicSource(
  key,
  key,
  null,
  null,
  null,
  FavoriteData(
    key: key,
    title: key,
    multiFolder: false,
    loadComic: null,
    loadNext: null,
  ),
  const [],
  searchable
      ? SearchPageData(null, (q, p, o) async => const Res([]), null)
      : null,
  null,
  null,
  null,
  null,
  null,
  null,
  '',
  '',
  '',
  null,
  null,
  null,
  null,
  null,
  null,
  null,
  null,
  null,
  null,
  null,
  null,
  false,
  false,
  null,
  null,
  mediaType,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await AppTranslation.init();
  });

  test('restoring an older backup ignores retired speed preferences', () {
    final restored = appdata.prepareBackupSettings({
      'settings': {'smartSortSearchSources': true, 'showSearchSourceSpeed': true},
    });
    expect(restored['settings'], isNot(contains('smartSortSearchSources')));
    expect(restored['settings'], isNot(contains('showSearchSourceSpeed')));
  });

  const configured = [
    'comic-b',
    'anime-a',
    'comic-a',
    'disabled-comic',
    'no-search',
  ];

  setUp(() {
    final dir = Directory.systemTemp.createTempSync('venera-search-');
    App.dataPath = dir.path;
    addTearDown(() => dir.delete(recursive: true));
    DataSync.instance = DataSync.forTest(
      upload: () async => const Res(true),
      download: () async => const Res(true),
    );
    appdata.settings['language'] = 'en-US';
    appdata.settings['searchSourceOrder'] = [];
    SourceSpeedRegistry().clear();
    appdata.settings['searchSources'] = [...configured];
    appdata.settings['disabledComicSources'] = ['disabled-comic'];
    final manager = ComicSourceManager();
    final sources = [
      source('comic-a'),
      source('anime-a', mediaType: SourceMediaType.video),
      source('comic-b'),
      source('disabled-comic'),
      source('no-search', searchable: false),
    ];
    sources.forEach(manager.add);
    addTearDown(() {
      for (final source in sources) {
        manager.remove(source.key);
      }
      DataSync.instance?.dispose();
      DataSync.instance = null;
    });
  });

  testWidgets(
    'Hanime1 is selectable alongside comics and respects exclusions',
    (tester) async {
      final manager = ComicSourceManager();
      manager.add(source('hanime1', mediaType: SourceMediaType.video));
      addTearDown(() => manager.remove('hanime1'));
      appdata.settings['searchSources'] = ['hanime1', ...configured];
      await tester.pumpWidget(const MaterialApp(home: SearchPage()));
      expect(find.widgetWithText(ChoiceChip, 'hanime1'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'anime-a'), findsNothing);
      expect(ComicSource.configuredSearchSources().map((s) => s.key), [
        'hanime1',
        'comic-b',
        'comic-a',
      ]);
      await tester.runAsync(() async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SearchResultPage(text: 'fixture', sourceKey: 'hanime1'),
            ),
          ),
        );
        await appdata.saveData(false);
      });
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(PhosphorIconsRegular.slidersHorizontal));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ChoiceChip, 'hanime1'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'comic-b'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'anime-a'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      appdata.settings['disabledComicSources'] = ['hanime1'];
      expect(
        ComicSource.configuredSearchSources().map((s) => s.key),
        isNot(contains('hanime1')),
      );
      appdata.settings['disabledComicSources'] = [];
      appdata.settings['searchSources'] = [...configured];
      expect(
        ComicSource.configuredSearchSources().map((s) => s.key),
        isNot(contains('hanime1')),
      );
    },
  );

  testWidgets('comic search and result settings show only comic sources', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SearchPage()));
    expect(find.widgetWithText(ChoiceChip, 'comic-a'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'comic-b'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'anime-a'), findsNothing);

    await tester.runAsync(() async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SearchResultPage(text: 'fixture', sourceKey: 'comic-a'),
          ),
        ),
      );
      await appdata.saveData(false);
    });
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(PhosphorIconsRegular.slidersHorizontal));
    await tester.pumpAndSettle();

    final chips = tester.widgetList<ChoiceChip>(find.byType(ChoiceChip));
    expect(chips.map((chip) => (chip.label as Text).data), [
      'comic-b',
      'comic-a',
    ]);
    expect(appdata.settings['searchSources'], configured);
    expect(
      ComicSource.configuredSearchSources(
        mediaType: SourceMediaType.video,
      ).map((source) => source.key),
      ['anime-a'],
    );
  });

  testWidgets('editing comic sources preserves the animation selection', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: setSearchSourcesWidget(comicsOnly: true)),
    );
    expect(find.text('anime-a'), findsNothing);

    final comic = find.widgetWithText(ListTile, 'comic-b');
    expect(
      find.descendant(of: comic, matching: find.byType(Switch)),
      findsOneWidget,
    );
    expect(find.byTooltip('Delete'), findsNothing);
    await tester.runAsync(() async {
      await tester.tap(comic);
      await appdata.withDataWriteLock(() async {});
    });
    await tester.pumpAndSettle();

    expect(appdata.settings['searchSources'], [
      'comic-a',
      'anime-a',
      'disabled-comic',
      'no-search',
    ]);
  });

  testWidgets('search speed test shows latency only for the current session', (
    tester,
  ) async {
    await tester.runAsync(() async {
      SourceSpeedRegistry().record('comic-a', elapsedMs: 123, ok: true);
      SourceSpeedRegistry().record('comic-b', elapsedMs: 10, ok: false);
      await appdata.pendingImplicitWrites;
    });
    await tester.pumpWidget(MaterialApp(home: setSearchSourcesWidget()));
    expect(find.text('123 ms'), findsOneWidget);
    expect(find.text('Failed'), findsOneWidget);
    expect(find.text('anime-a'), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home: SearchPage()));
    expect(find.text('Smart sort by speed'), findsNothing);
    expect(find.text('Show speed test results'), findsNothing);
    // Persisted results do not show up when entering search.
    expect(find.text('comic-a'), findsOneWidget);
    expect(find.text('comic-b'), findsOneWidget);
    expect(find.text('comic-a · 123ms'), findsNothing);
    expect(find.text('comic-b · Failed'), findsNothing);

    await tester.runAsync(() async {
      await tester.tap(find.byType(AppSpeedTestButton));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await appdata.pendingImplicitWrites;
    });
    await tester.pumpAndSettle();
    // Measured latencies show inline during this session without reordering.
    final chips = tester
        .widgetList<ChoiceChip>(find.byType(ChoiceChip))
        .toList();
    expect(chips.map((c) => (c.label as Text).data), [
      startsWith('comic-b · '),
      startsWith('comic-a · '),
    ]);
    expect(ComicSource.configuredSearchSources().map((s) => s.key), [
      'comic-b',
      'comic-a',
    ]);

    // Management page keeps showing recorded latencies and uses "Speed test".
    await tester.pumpWidget(MaterialApp(home: setSearchSourcesWidget()));
    expect(find.byType(AppSpeedTestButton), findsOneWidget);
    expect(find.text('Speed test'), findsOneWidget);
    expect(find.text('Speed test & sort'), findsNothing);
    expect(find.byTooltip('Speed test & sort'), findsNothing);

    // Re-entering search clears the displayed session latencies.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const MaterialApp(home: SearchPage()));
    expect(find.text('comic-a'), findsOneWidget);
    expect(find.text('comic-b'), findsOneWidget);
    expect(find.textContaining(' · '), findsNothing);
  });

  testWidgets('network favorites keep hidden positions and use switch rows', (
    tester,
  ) async {
    appdata.settings['favorites'] = ['comic-b', 'comic-a'];
    await tester.pumpWidget(MaterialApp(home: setFavoritesPagesWidget()));
    expect(find.byType(AppLayoutEditor), findsOneWidget);
    expect(find.byTooltip('Speed test'), findsNothing);
    await tester.runAsync(() async {
      await tester.tap(find.text('comic-b'));
      await appdata.withDataWriteLock(() async {});
    });
    await tester.pumpAndSettle();
    expect(appdata.settings['favorites'], ['comic-a']);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(home: setFavoritesPagesWidget()));
    expect(tester.widget<Switch>(find.byType(Switch).first).value, isFalse);
    await tester.runAsync(() async {
      await tester.tap(find.text('comic-b'));
      await appdata.withDataWriteLock(() async {});
    });
    expect(appdata.settings['favorites'], ['comic-b', 'comic-a']);
  });
}
