import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_view/photo_view.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/rich_comment_content.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/danmaku/bilibili_account.dart';
import 'package:venera/foundation/danmaku/bilibili_danmaku_api.dart';
import 'package:venera/foundation/danmaku/bilibili_discussion.dart';
import 'package:venera/foundation/danmaku/danmaku_match_memory.dart';
import 'package:venera/foundation/danmaku/danmaku_provider.dart';
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/pages/video/bilibili_episode_comments.dart';
import 'package:venera/utils/translations.dart';

const _doge = 'https://images.example/doge.png';
const _picture = 'https://images.example/photo.jpg';

BilibiliReply _root(int id) => BilibiliReply(
  id: id,
  author: 'Reader',
  avatar: null,
  message: 'Comment $id',
  time: null,
  likes: 0,
  replyCount: 0,
);

class _PagedApi extends BilibiliDanmakuApi {
  _PagedApi() : super(dio: Dio());

  final offsets = <String?>[];

  @override
  Future<BilibiliDiscussionPage> discussion(int aid, {String? offset}) async {
    offsets.add(offset);
    return offset == null
        ? BilibiliDiscussionPage(List.generate(20, _root), nextOffset: 'next')
        : BilibiliDiscussionPage([_root(19), _root(20)]);
  }
}

class _DiscussionApi extends BilibiliDanmakuApi {
  _DiscussionApi() : super(dio: Dio());

  final pages = <int>[];

  @override
  Future<BilibiliDiscussionPage> discussion(int aid, {String? offset}) async =>
      const BilibiliDiscussionPage([
        BilibiliReply(
          id: 17,
          author: 'Root writer',
          avatar: null,
          message: 'Root comment',
          time: null,
          likes: 0,
          replyCount: 25,
        ),
      ], reportedCount: 80);

  @override
  Future<BilibiliDiscussionPage> discussionReplies(
    int aid,
    int root, {
    required int page,
  }) async {
    expect((aid, root), (42, 17));
    pages.add(page);
    if (page == 2) return const BilibiliDiscussionPage([]);
    return BilibiliDiscussionPage(
      [
        BilibiliReply(
          id: 19,
          author: 'Reply writer',
          avatar: null,
          message: 'Here [doge] [unknown] (https://example.com/watch), https://example.com/Info_(TV) BV123',
          time: null,
          likes: 0,
          replyCount: 0,
          emotes: const {'[doge]': (url: _doge, large: false)},
          pictures: const [_picture],
          links: {
            'BV123': (
              uri: Uri.parse('https://www.bilibili.com/video/BV123'),
              title: 'Watch on Bilibili',
            ),
          },
        ),
      ],
      nextPage: 2,
      reportedCount: 25,
    );
  }
}

class _NarrowDiscussionApi extends BilibiliDanmakuApi {
  _NarrowDiscussionApi() : super(dio: Dio());

  static const replyText =
      'First impressions of the episode and the music. A longer reply should '
      'remain readable in the narrow episode sidebar.';

  @override
  Future<BilibiliDiscussionPage> discussion(int aid, {String? offset}) async =>
      BilibiliDiscussionPage([
        BilibiliReply(
          id: 1,
          author: 'Parent comment writer',
          avatar: null,
          message: 'A parent comment',
          time: DateTime(2024, 7, 3),
          likes: 123456789,
          replyCount: 1,
        ),
      ]);

  @override
  Future<BilibiliDiscussionPage> discussionReplies(
    int aid,
    int root, {
    required int page,
  }) async =>
      BilibiliDiscussionPage([
        BilibiliReply(
          id: 2,
          author: 'Reply writer',
          avatar: null,
          message: replyText,
          time: DateTime(2024, 7, 4),
          likes: 987654321,
          replyCount: 0,
        ),
      ]);
}

void main() {
  setUpAll(AppTranslation.init);

  testWidgets(
    'main comments automatically load the next page near the bottom',
    (tester) async {
      final api = _PagedApi();
      final lookup = BilibiliEpisodeLookup(BilibiliDanmakuProvider(api), DanmakuMatchMemory({}));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BilibiliEpisodeComments(
              lookup: lookup,
              target: null,
              active: true,
              matchedAid: 42,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(api.offsets, [null]);
      expect(find.text('Load more'.tl), findsNothing);
      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(api.offsets, [null, 'next']);
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(find.text('Comment 20'), findsOneWidget);
      expect(find.text('Comment 19'), findsOneWidget);
      expect(api.offsets, [null, 'next']);
    },
  );

  testWidgets(
    'comment scrollbar keeps one fixed thumb while rows are measured',
    (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CommentScrollArea(
              controller: scroll,
              child: ListView.builder(
                controller: scroll,
                itemCount: 36,
                itemBuilder: (context, index) =>
                    SizedBox(height: index < 10 ? 46 : 160),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final thumb = find.byWidgetPredicate(
        (widget) =>
            widget is SizedBox && widget.width == 8 && widget.height == 36,
      );
      expect(thumb, findsOneWidget);
      expect(find.byType(Scrollbar), findsNothing);
      final size = tester.getSize(thumb);
      scroll.jumpTo(350);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      expect(tester.getSize(thumb), size);
      final originalThumb = tester.getRect(thumb);
      final grabOffset = originalThumb.height / 4;
      final grab = Offset(
        originalThumb.center.dx,
        originalThumb.top + grabOffset,
      );
      final drag = await tester.startGesture(
        grab,
        kind: ui.PointerDeviceKind.mouse,
      );
      for (final dy in [40.0, 130.0, 235.0, 160.0]) {
        final pointer = grab.translate(0, dy);
        await drag.moveTo(pointer);
        await tester.pump();
        expect(tester.getRect(thumb).top + grabOffset, closeTo(pointer.dy, 1));
      }
      expect(scroll.offset, greaterThan(350));
      await drag.up();
      await tester.pumpAndSettle();
      expect(tester.getRect(thumb).top + grabOffset, closeTo(grab.dy + 160, 2));
    },
    skip: !App.isDesktop,
  );

  testWidgets('Bilibili replies keep their width in a narrow sidebar', (
    tester,
  ) async {
    final lookup = BilibiliEpisodeLookup(
      BilibiliDanmakuProvider(_NarrowDiscussionApi()),
      DanmakuMatchMemory({}),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: 320,
              child: MediaQuery.withClampedTextScaling(
                minScaleFactor: 1.4,
                maxScaleFactor: 1.4,
                child: BilibiliEpisodeComments(
                  lookup: lookup,
                  target: null,
                  active: true,
                  matchedAid: 42,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show 1 reply'.tl));
    await tester.pumpAndSettle();

    final replyBody = find.text(
      _NarrowDiscussionApi.replyText,
      findRichText: true,
    );
    expect(tester.getSize(replyBody).width, greaterThanOrEqualTo(230));
    final parentName = tester.getTopLeft(find.text('Parent comment writer'));
    final replyName = tester.getTopLeft(find.text('Reply writer'));
    expect(replyName.dx - parentName.dx, inInclusiveRange(0, 16));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'opens Bilibili replies inline and previews pictures over the list',
    (tester) async {
      await tester.runAsync(() async {
        for (final url in [_doge, _picture]) {
          final recorder = ui.PictureRecorder();
          ui.Canvas(recorder).drawColor(Colors.blue, ui.BlendMode.src);
          final picture = recorder.endRecording();
          final image = await picture.toImage(100, 100);
          picture.dispose();
          final key = CachedImageProvider(url);
          PaintingBinding.instance.imageCache.putIfAbsent(
            key,
            () => OneFrameImageStreamCompleter(
              Future.value(ImageInfo(image: image)),
            ),
          );
          addTearDown(() => PaintingBinding.instance.imageCache.evict(key));
        }
      });
      final api = _DiscussionApi();
      final lookup = BilibiliEpisodeLookup(BilibiliDanmakuProvider(api), DanmakuMatchMemory({}));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BilibiliEpisodeComments(
              lookup: lookup,
              target: null,
              active: true,
              matchedAid: 42,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final expand = find.text('Show @n replies'.tlParams({'n': 25}));
      expect(api.pages, isEmpty);
      expect(
        find.text('Bilibili only returned some comments for guests'.tl),
        findsOneWidget,
      );
      await tester.tap(expand);
      await tester.pumpAndSettle();
      expect(find.text('Root comment'), findsOneWidget);
      expect(find.text('Reply writer'), findsOneWidget);
      expect(
        find.textContaining('[unknown]', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Image && widget.semanticLabel == '[doge]',
        ),
        findsOneWidget,
      );
      expect(api.pages, [1]);
      final labels = <String?>[];
      for (final richText in tester.widgetList<RichText>(
        find.byType(RichText),
      )) {
        richText.text.visitChildren((span) {
          if (span is TextSpan && span.recognizer is TapGestureRecognizer) {
            labels.add(span.text);
          }
          return true;
        });
      }
      expect(labels, ['https://example.com/watch', 'https://example.com/Info_(TV)', 'Watch on Bilibili']);

      await tester.tap(find.text('Hide replies'.tl));
      await tester.pumpAndSettle();
      expect(find.text('Reply writer'), findsNothing);
      await tester.tap(expand);
      await tester.pumpAndSettle();
      expect(find.text('Reply writer'), findsOneWidget);
      expect(api.pages, [1]);

      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      final originalOffset = scroll.pixels;
      await tester.tap(find.byType(CommentPicture));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.byType(PhotoView), findsOneWidget);
      expect(find.text('Root comment'), findsOneWidget);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(scroll.pixels, originalOffset);

      await tester.tap(find.text('Load more'.tl));
      await tester.pumpAndSettle();
      expect(api.pages, [1, 2]);
      expect(
        find.text('Bilibili only returned some replies for guests'.tl),
        findsOneWidget,
      );
      await api.account.signIn(const BilibiliSession('mock', null));
      await tester.pumpAndSettle();
      expect(find.text('Sign out of Bilibili'.tl), findsNothing);
      expect(find.text('Sign in to Bilibili'.tl), findsNothing);
      expect(
        find.text('Bilibili only returned some comments'.tl),
        findsOneWidget,
      );
      expect(find.text('Reply writer'), findsNothing);
      await api.account.signOut();
      await tester.pumpAndSettle();
      expect(find.text('Sign in to Bilibili'.tl), findsOneWidget);
    },
  );
}
