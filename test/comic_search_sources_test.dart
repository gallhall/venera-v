import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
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
  null,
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
  setUpAll(AppTranslation.init);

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
    await tester.tap(
      find.descendant(of: comic, matching: find.byTooltip('Delete')),
    );
    await tester.pump();
    await tester.runAsync(() async {
      await tester.pumpWidget(const SizedBox());
      await appdata.saveData(false);
    });

    expect(appdata.settings['searchSources'], [
      'comic-a',
      'anime-a',
      'disabled-comic',
      'no-search',
    ]);
  });
}
