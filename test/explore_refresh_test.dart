import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/explore_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  testWidgets(
    'multipart rebuilds reuse requests and late failures are ignored',
    (tester) async {
      final calls = <Completer<Res<List<ExplorePagePart>>>>[];
      final controller = ScrollController();
      addTearDown(controller.dispose);
      late VoidCallback refresh;
      final data = ExplorePageData(
        'Test',
        ExplorePageType.singlePageWithMultiPart,
        null,
        null,
        () {
          final call = Completer<Res<List<ExplorePagePart>>>();
          calls.add(call);
          return call.future;
        },
        null,
      );
      Widget page() => MaterialApp(
        home: Scaffold(
          body: MultiPartExplorePage(
            key: const PageStorageKey('multipart'),
            data: data,
            controller: controller,
            comicSourceKey: 'test',
            refreshHandlerCallback: (callback) => refresh = callback,
          ),
        ),
      );
      await tester.pumpWidget(page());
      await tester.pumpWidget(page());
      expect(calls, hasLength(1));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      refresh();
      await tester.pump();
      calls.last.complete(const Res([]));
      await tester.pumpAndSettle();
      calls.first.complete(const Res.error('stale'));
      await tester.pumpAndSettle();
      expect(find.byType(AppErrorView), findsNothing);
      expect(find.byType(SmoothCustomScrollView), findsOneWidget);
      refresh();
      await tester.pump();
      calls.last.completeError(Exception('offline'));
      await tester.pumpAndSettle();
      tester.widget<AppErrorView>(find.byType(AppErrorView)).retry!();
      await tester.pump();
      expect(calls, hasLength(4));
      calls.last.complete(const Res([]));
      await tester.pumpAndSettle();
      expect(find.byType(AppErrorView), findsNothing);
    },
  );

  testWidgets('discovery pagination uses a linear indicator', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CustomScrollView(slivers: [SliverListFooter.linear()]),
        ),
      ),
    );
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  for (final mode in ['continuous', 'paging']) {
    testWidgets(
      'stored list refresh and retry isolate scroll offsets ($mode)',
      (tester) async {
        final old = appdata.settings['comicListDisplayMode'];
        addTearDown(() => appdata.settings['comicListDisplayMode'] = old);
        appdata.settings['comicListDisplayMode'] = mode;
        late VoidCallback refresh;
        late Completer<Res<List<Comic>>> request;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ComicList(
                key: const PageStorageKey('comic_list'),
                enablePageStorage: true,
                refreshHandlerCallback: (callback) => refresh = callback,
                loadPage: (_) {
                  request = Completer<Res<List<Comic>>>();
                  return request.future;
                },
              ),
            ),
          ),
        );
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        request.complete(const Res([]));
        await tester.pumpAndSettle();
        expect(find.byType(AppEmptyView), findsOneWidget);
        refresh();
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        request.complete(const Res.error('offline'));
        await tester.pumpAndSettle();
        tester.widget<AppErrorView>(find.byType(AppErrorView)).retry!();
        await tester.pump();
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        request.complete(const Res([]));
        await tester.pumpAndSettle();
        expect(find.byType(AppEmptyView), findsOneWidget);
      },
    );
  }
}
