import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/foundation/bangumi/bangumi.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/pages/bangumi/bangumi_panel.dart';
import 'package:venera/utils/translations.dart';

class _ReviewApi extends BangumiApi {
  _ReviewApi(this.current) : super(dio: Dio());

  final BangumiCollection? current;
  final saved = <(int, String?, int?, int?, int?)>[];
  Object? failure;
  Future<void>? pending;
  int pageLoads = 0;

  @override
  Future<BangumiCollection?> collection(String username, int subjectId) async =>
      current;

  @override
  Future<BangumiCommentPage> comments(
    int subjectId, {
    int offset = 0,
    int limit = 20,
  }) async {
    pageLoads++;
    return const BangumiCommentPage(data: [], total: 0, count: 0);
  }

  @override
  Future<void> saveSubjectReview(
    int subjectId,
    String? comment, {
    int? rate,
    int? type,
    int? initialCollectionType,
  }) async {
    if (failure case final error?) throw error;
    if (pending case final request?) await request;
    saved.add((subjectId, comment, rate, type, initialCollectionType));
  }
}

class _ReviewManager extends BangumiManager {
  _ReviewManager(this.api) : super.forTesting();

  @override
  final _ReviewApi api;

  @override
  String get token => 'review-test-token';

  @override
  BangumiUser get user => const BangumiUser(username: 'reader');
}

Future<void> _openEditor(WidgetTester tester, _ReviewApi api) async {
  await tester.pumpWidget(
    MaterialApp(
      home: BangumiCommentsPage(
        binding: const BangumiBinding(
          subjectId: 42,
          type: BangumiSubjectType.anime,
          name: 'Anime',
        ),
        manager: _ReviewManager(api),
        api: api,
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(
    find.widgetWithText(FloatingActionButton, 'Write a short review'.tl),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(AppTranslation.init);

  testWidgets('edits the existing private review and keeps a failed draft', (
    tester,
  ) async {
    final api = _ReviewApi(
      const BangumiCollection(
        type: BangumiCollectionType.done,
        comment: 'My existing review',
        isPrivate: true,
      ),
    );
    await _openEditor(tester, api);
    expect(find.text('My existing review'), findsOneWidget);
    expect(
      find.text('This short review is only visible to you'.tl),
      findsOneWidget,
    );
    expect(find.text('Finished watching'.tl), findsOneWidget);
    final save = find.widgetWithText(FilledButton, 'Save'.tl);
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Revised review');
    await tester.pumpAndSettle();
    api.failure = const BangumiException(503, 'Temporarily unavailable');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Revised review'), findsOneWidget);
    expect(find.text('Temporarily unavailable'), findsOneWidget);
    expect(api.saved, isEmpty);
    api.failure = null;
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(api.saved, [(42, 'Revised review', null, null, null)]);
    expect(api.pageLoads, 2);
    expect(find.byType(TextField), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'first review requires an explicitly selected collection status',
    (tester) async {
      final api = _ReviewApi(null);
      await _openEditor(tester, api);
      final input = find.byType(TextField);
      await tester.enterText(input, 'First review');
      final save = find.widgetWithText(FilledButton, 'Save'.tl);
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Currently watching'.tl).last);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(api.saved, [
        (42, 'First review', null, null, BangumiCollectionType.doing),
      ]);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('tapping outside dismisses the editor without saving', (
    tester,
  ) async {
    final api = _ReviewApi(null);
    await _openEditor(tester, api);
    final input = find.byType(TextField);
    await tester.enterText(input, 'Draft');
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(20, 24));
    await tester.pumpAndSettle();
    expect(input, findsNothing);
    expect(api.saved, isEmpty);
    expect(api.pageLoads, 1);
  });

  testWidgets(
    'updates only the rating and keeps the editor open while saving',
    (tester) async {
      final request = Completer<void>();
      final api = _ReviewApi(
        const BangumiCollection(
          type: BangumiCollectionType.done,
          rate: 6,
          comment: 'Existing short review',
        ),
      )..pending = request.future;
      await _openEditor(tester, api);
      expect(find.byIcon(PhosphorIconsFill.star), findsNWidgets(6));
      await tester.tap(find.byTooltip('8 / 10'));
      await tester.pumpAndSettle();
      expect(find.byIcon(PhosphorIconsFill.star), findsNWidgets(8));
      await tester.tap(find.widgetWithText(FilledButton, 'Save'.tl));
      await tester.pump();
      await tester.tapAt(const Offset(20, 24));
      await tester.pump();
      expect(find.byType(TextField), findsOneWidget);
      request.complete();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(api.saved, [(42, null, 8, null, null)]);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('changes the status without rewriting the rating or review', (
    tester,
  ) async {
    final api = _ReviewApi(
      const BangumiCollection(
        type: BangumiCollectionType.doing,
        rate: 7,
        comment: 'Published short review',
      ),
    );
    await _openEditor(tester, api);
    expect(find.text('Currently watching'.tl), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finished watching'.tl).last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'.tl));
    await tester.pumpAndSettle();
    expect(api.saved, [(42, null, null, BangumiCollectionType.done, null)]);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  });

  testWidgets('deleting a published review sends only an empty comment', (
    tester,
  ) async {
    final api = _ReviewApi(
      const BangumiCollection(
        type: BangumiCollectionType.doing,
        rate: 7,
        comment: 'Published short review',
      ),
    );
    await _openEditor(tester, api);
    await tester.tap(find.byTooltip('4 / 10'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete short review'.tl));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'.tl));
    await tester.pumpAndSettle();
    expect(api.saved, [(42, '', null, null, null)]);
    expect(api.pageLoads, 2);
    expect(find.byType(TextField), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  });
}
