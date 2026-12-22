import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_source/source_speed.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/aggregated_search_page.dart';
import 'package:venera/utils/translations.dart';

class _Source implements ComicSource {
  static const challenge = 'CloudflareException: https://example.org/s/test';
  int requests = 0;
  @override
  String get key => 'verification_test';
  @override
  String get name => key;
  @override
  bool get isEnabled => true;
  @override
  bool get supportsGeneralSearch => true;
  @override
  SearchPageData get searchPageData => SearchPageData(null, (_, _, _) async {
    requests++;
    return Res<List<Comic>>.error(requests == 1 ? challenge : 'offline');
  }, null);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);
  testWidgets(
    'aggregate search keeps the verification URL and retries the source',
    (tester) async {
      final source = _Source();
      final original = appdata.settings['searchSources'];
      ComicSourceManager().add(source);
      appdata.settings['searchSources'] = [source.key];
      addTearDown(() {
        ComicSourceManager().remove(source.key);
        appdata.settings['searchSources'] = original;
        SourceSpeedRegistry().clear();
      });
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: AggregatedSearchPage(keyword: '')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Verify'.tl), findsOneWidget);
      final view = tester.widget<AppErrorView>(find.byType(AppErrorView));
      expect(view.message, _Source.challenge);
      view.retry!();
      await tester.pumpAndSettle();
      expect(source.requests, 2);
      expect(find.text('Retry'.tl), findsOneWidget);
      expect(find.text('Verify'.tl), findsNothing);
    },
  );
}
