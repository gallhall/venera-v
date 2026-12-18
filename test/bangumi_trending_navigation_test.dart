import 'package:dio/dio.dart';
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
      final refresh = tester.widget<RefreshIndicator>(
        find.byType(RefreshIndicator),
      );
      refresh.onRefresh().then((_) => refreshed = true);
      await tester.pump(const Duration(milliseconds: 10));
      expect(requests, hasLength(2));
      expect(refreshed, isFalse);
      finish();
      await tester.pumpAndSettle();
      expect(refreshed, isTrue);
    });
  }
}
