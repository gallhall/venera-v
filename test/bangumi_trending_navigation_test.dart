import 'package:dio/dio.dart';
import 'package:venera/components/components.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/pages/bangumi/bangumi_calendar_page.dart'
    show BangumiGridCover;
import 'package:venera/foundation/bangumi/bangumi.dart' show BangumiManager;
import 'package:venera/pages/bangumi/bangumi_trending_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);
  for (final pending in [false, true]) {
    testWidgets('return to trending preserves requests (pending=$pending)', (
      tester,
    ) async {
      final requests = <RequestOptions>[];
      final handlers = <RequestInterceptorHandler>[];
      final interceptor = InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);
          handlers.add(handler);
        },
      );
      final interceptors = BangumiManager().api.dio.interceptors;
      interceptors.insert(0, interceptor);
      addTearDown(() => interceptors.remove(interceptor));
      void finish() => handlers.last.resolve(
        Response(
          requestOptions: requests.last,
          statusCode: 200,
          data: {
            'data': List.generate(20, (i) => {'id': i + 1, 'name': 'Anime $i'}),
            'total': 20,
          },
        ),
      );
      final bucket = PageStorageBucket();
      Future<void> show(bool visible) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PageStorage(
                bucket: bucket,
                child: visible ? const BangumiTrendingPage() : const SizedBox(),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 10));
      }

      BangumiTrendingPageState current() => tester
          .state<BangumiTrendingPageState>(find.byType(BangumiTrendingPage));
      await show(true);
      expect(requests, hasLength(1));
      expect(find.byType(SkeletonLine), findsWidgets);
      expect(find.bySubtype<CircularProgressIndicator>(), findsNothing);
      final initialBar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(initialBar.value, isNull);
      final slot = tester.getRect(find.byType(SkeletonReveal).first);
      if (!pending) {
        finish();
        await tester.pumpAndSettle();
        current().scrollController.jumpTo(220);
        await tester.pumpAndSettle();
      }
      await show(false);
      await show(true);
      expect(requests, hasLength(1));
      if (pending) finish();
      await tester.pumpAndSettle();
      expect(find.byType(BangumiGridCover), findsWidgets);
      expect(current().scrollController.offset, pending ? 0 : 220);
      var refreshed = false;
      current().toTop();
      await tester.pumpAndSettle();
      expect(find.byType(SkeletonLine), findsNothing);
      expect(tester.getRect(find.byType(BangumiGridCover).first), slot);
      final refresh = tester.state<RefreshIndicatorState>(
        find.byType(RefreshIndicator),
      );
      refresh.show().then((_) => refreshed = true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.bySubtype<CircularProgressIndicator>(), findsNothing);
      expect(find.byType(AppLoadingView), findsNothing);
      expect(find.byType(BangumiGridCover), findsWidgets);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(requests, hasLength(2));
      expect(refreshed, isFalse);
      finish();
      await tester.pumpAndSettle();
      expect(refreshed, isTrue);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 350));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 10));
      expect(requests, hasLength(3));
      expect(find.bySubtype<CircularProgressIndicator>(), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.byType(BangumiGridCover), findsWidgets);
      finish();
      await tester.pumpAndSettle();
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });
  }

  testWidgets(
    'refresh keeps the grid, rejects stale pages and retries at zero',
    (tester) async {
      final pending = <RequestInterceptorHandler>[];
      final requests = <RequestOptions>[];
      final interceptor = InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);
          pending.add(handler);
        },
      );
      final interceptors = BangumiManager().api.dio.interceptors;
      interceptors.insert(0, interceptor);
      addTearDown(() => interceptors.remove(interceptor));
      void reply(int index, int first) => pending[index].resolve(
        Response(
          requestOptions: requests[index],
          statusCode: 200,
          data: {
            'data': List.generate(
              20,
              (i) => {'id': first + i, 'name': 'Anime ${first + i}'},
            ),
            'total': 40,
          },
        ),
      );
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: BangumiTrendingPage())),
      );
      const tick = Duration(milliseconds: 20);
      await tester.pump(tick);
      final state = tester.state<BangumiTrendingPageState>(
        find.byType(BangumiTrendingPage),
      );
      await state.refresh();
      await tester.pump(tick);
      expect(requests, hasLength(1));
      reply(0, 1);
      await tester.pumpAndSettle();
      state.scrollController.jumpTo(
        state.scrollController.position.maxScrollExtent,
      );
      await tester.pump(tick);
      await tester.pump(tick);
      expect(requests.last.queryParameters['offset'], 20);
      expect(find.byType(SkeletonLine), findsWidgets);
      expect(find.byType(BangumiGridCover), findsWidgets);
      state.refresh();
      state.refresh();
      await tester.pump(tick);
      await tester.pump(const Duration(seconds: 1));
      expect(requests, hasLength(3));
      expect(requests.last.queryParameters['offset'], 0);
      reply(1, 21);
      await tester.pump(tick);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.byType(SkeletonLine), findsNothing);
      pending.last.reject(
        DioException(requestOptions: requests.last, message: 'offline'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Anime 1'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      tester.widget<AppErrorView>(find.byType(AppErrorView)).retry!();
      await tester.pump(tick);
      expect(requests, hasLength(4));
      expect(requests.last.queryParameters['offset'], 0);
      reply(3, 101);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<BangumiGridCover>(find.byType(BangumiGridCover).first)
            .subject
            .id,
        101,
      );
      expect(find.text('Anime 1'), findsNothing);
      expect(find.byType(AppErrorView), findsNothing);

      state.refresh();
      await tester.pump(tick);
      pending.last.reject(
        DioException(requestOptions: requests.last, message: 'offline'),
      );
      await tester.pumpAndSettle();
      state.scrollController.jumpTo(
        state.scrollController.position.maxScrollExtent,
      );
      await tester.pump(tick);
      expect(requests, hasLength(6));
      expect(requests.last.queryParameters['offset'], 20);
      reply(5, 121);
      await tester.pumpAndSettle();
      expect(state.scrollController.position.extentAfter, greaterThan(0));
      state.scrollController.jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.byType(AppErrorView), findsOneWidget);
    },
  );

  testWidgets('initial load hides top progress bar when animations disabled', (
    tester,
  ) async {
    final handlers = <RequestInterceptorHandler>[];
    final interceptor = InterceptorsWrapper(
      onRequest: (options, handler) => handlers.add(handler),
    );
    final interceptors = BangumiManager().api.dio.interceptors;
    interceptors.insert(0, interceptor);
    addTearDown(() => interceptors.remove(interceptor));

    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: MaterialApp(home: Scaffold(body: BangumiTrendingPage())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.byType(SkeletonLine), findsWidgets);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  Future<List<RequestOptions>> showTrending(
    WidgetTester tester,
    TargetPlatform platform,
  ) async {
    final handlers = <RequestInterceptorHandler>[];
    final requests = <RequestOptions>[];
    final interceptor = InterceptorsWrapper(
      onRequest: (options, handler) {
        requests.add(options);
        handlers.add(handler);
      },
    );
    final interceptors = BangumiManager().api.dio.interceptors;
    interceptors.insert(0, interceptor);
    addTearDown(() => interceptors.remove(interceptor));

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: platform),
        home: const Scaffold(body: BangumiTrendingPage()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 10));
    handlers.last.resolve(
      Response(
        requestOptions: requests.last,
        statusCode: 200,
        data: {
          'data': List.generate(20, (i) => {'id': i + 1, 'name': 'Anime $i'}),
          'total': 20,
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    return requests;
  }

  double? progress(WidgetTester tester) => tester
      .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
      .value;

  testWidgets('iOS shows a full bar when bounce will trigger refresh', (
    tester,
  ) async {
    final requests = await showTrending(tester, TargetPlatform.iOS);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(CustomScrollView)),
    );
    // The first move is not yet resisted by bouncing scroll physics.
    await gesture.moveBy(const Offset(0, 110));
    await tester.pump();
    expect(progress(tester), 1.0);
    expect(requests, hasLength(1));
    await gesture.moveBy(const Offset(0, -30));
    await tester.pump();
    expect(progress(tester), 1.0);
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(requests, hasLength(2));
    expect(progress(tester), isNull);
  });

  testWidgets('iOS short pull bounces back without refreshing', (tester) async {
    final requests = await showTrending(tester, TargetPlatform.iOS);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(CustomScrollView)),
    );
    await gesture.moveBy(const Offset(0, 60));
    await tester.pump();
    expect(progress(tester), closeTo(0.6, 0.01));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(requests, hasLength(1));
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('Android pull tracks surplus drag and cancels on reversal', (
    tester,
  ) async {
    final requests = await showTrending(tester, TargetPlatform.android);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(CustomScrollView)),
    );
    await gesture.moveBy(const Offset(0, 200));
    await tester.pump();
    expect(progress(tester), 1.0);
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump();
    expect(progress(tester), 1.0);
    await gesture.moveBy(const Offset(0, -60));
    await tester.pump();
    expect(progress(tester), closeTo(0.8, 0.01));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(requests, hasLength(1));
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('pull progress tracks drag continuously and fades out on cancel', (
    tester,
  ) async {
    final requests = await showTrending(tester, TargetPlatform.android);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(CustomScrollView)),
    );
    // Pull incrementally toward the clamped release distance (600 / 4 = 150).
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    final first = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(first.value, closeTo(0.2, 0.01));
    expect(
      tester.getRect(find.byType(LinearProgressIndicator)).width,
      tester.getRect(find.byType(BangumiTrendingPage)).width,
    );

    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    final second = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(second.value, greaterThan(first.value!));
    expect(second.value, closeTo(0.4, 0.01));
    await gesture.moveBy(const Offset(0, 60));
    await tester.pump();
    expect(tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    ).value, closeTo(0.8, 0.01));

    await gesture.up();
    await tester.pumpAndSettle();
    expect(requests, hasLength(1));
    expect(find.byType(LinearProgressIndicator), findsNothing);

    // Overscrolling past top from mid-list must not show the pull bar because
    // RefreshIndicator(onEdge) ignores gestures that didn't start at offset 0.
    final state = tester.state<BangumiTrendingPageState>(
      find.byType(BangumiTrendingPage),
    );
    state.scrollController.jumpTo(120);
    await tester.pumpAndSettle();
    final midList = await tester.startGesture(
      tester.getCenter(find.byType(CustomScrollView)),
    );
    await midList.moveBy(const Offset(0, 220));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await midList.up();
    await tester.pumpAndSettle();
    expect(requests, hasLength(1));
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });
}
