import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/bangumi_comment_html.dart';
import 'package:venera/components/rich_comment_content.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/bangumi/bangumi.dart' show BangumiManager;
import 'package:venera/foundation/bangumi/bangumi_api.dart';
import 'package:venera/foundation/bangumi/bangumi_models.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/pages/comments/comments.dart';
import 'package:venera/pages/video/episode_comments.dart';
import 'package:venera/utils/translations.dart';

class _CommentApi extends BangumiApi {
  _CommentApi({this.episodeCommentList = const []}) : super(dio: Dio());

  final List<BangumiEpisodeComment> episodeCommentList;
  final sent = <(int, String, String, int?)>[];
  final loaded = <int>[];
  final deleted = <int>[];

  @override
  Future<List<BangumiEpisodeComment>> episodeComments(int episodeId) async {
    loaded.add(episodeId);
    return episodeCommentList
        .where((comment) => !deleted.contains(comment.id))
        .toList();
  }

  @override
  Future<void> postEpisodeComment(int episodeId, {
    required String content,
    required String turnstileToken,
    int? replyTo,
  }) async {
    sent.add((episodeId, content, turnstileToken, replyTo));
  }

  @override
  Future<void> deleteEpisodeComment(int commentId) async {
    deleted.add(commentId);
  }
}

class _CommentManager extends BangumiManager {
  _CommentManager() : super.forTesting();

  @override
  String get token => 'comment-test-token';

  @override
  BangumiUser get user => const BangumiUser(username: 'reader');
}

void main() {
  setUpAll(AppTranslation.init);

  testWidgets('episode comments fetch only when their tab is visible', (
    tester,
  ) async {
    final api = _CommentApi();
    Future<void> showEpisode(int id, {required bool active}) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: EpisodeComments(
            episodeId: id,
            binding: const BangumiBinding(
              subjectId: 1,
              type: BangumiSubjectType.anime,
              name: 'Anime',
            ),
            onLink: () {},
            api: api,
            active: active,
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    await showEpisode(101, active: false);
    expect(api.loaded, isEmpty);
    await showEpisode(101, active: true);
    expect(api.loaded, [101]);
    await showEpisode(101, active: false);
    await showEpisode(101, active: true);
    expect(api.loaded, [101]);
    await showEpisode(102, active: false);
    await showEpisode(103, active: false);
    expect(api.loaded, [101]);
    await showEpisode(103, active: true);
    expect(api.loaded, [101, 103]);
  });

  testWidgets('opening and closing the composer keeps the comment scroll position',
      (tester) async {
    final api = _CommentApi(episodeCommentList: [
      for (var number = 1; number <= 24; number++)
        BangumiEpisodeComment(
          id: number,
          user: const BangumiUser(username: 'Reader'),
          content: 'Comment $number',
        ),
    ]);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: EpisodeComments(
          episodeId: 101,
          binding: const BangumiBinding(
            subjectId: 1,
            type: BangumiSubjectType.anime,
            name: 'Anime',
          ),
          onLink: () {},
          api: api,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final commentScroll = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Scrollable),
    );
    ScrollPosition position() =>
        tester.state<ScrollableState>(commentScroll.first).position;
    for (var atBottom in [false, true]) {
      final scroll = position();
      scroll.jumpTo(atBottom ? scroll.maxScrollExtent : 280);
      await tester.pumpAndSettle();
      final before = position().pixels;
      expect(before, greaterThan(0));
      if (atBottom) expect(position().extentAfter, 0);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(position().pixels, before, reason: 'opening must keep the offset');
      await tester.tap(find.byTooltip('Close'.tl));
      await tester.pumpAndSettle();
      expect(position().pixels, before, reason: 'closing must keep the offset');
    }
  });

  testWidgets('native composer keeps each episode draft and refreshes after send',
      (tester) async {
    final oldToken = appdata.settings['bangumiToken'];
    addTearDown(() => appdata.settings['bangumiToken'] = oldToken);
    appdata.settings['bangumiToken'] = 'test-token';
    final api = _CommentApi();
    var verification = Completer<String?>();
    Future<void> showEpisode(int id) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: EpisodeComments(
            episodeId: id,
            binding: const BangumiBinding(
              subjectId: 1,
              type: BangumiSubjectType.anime,
              name: 'Anime',
            ),
            onLink: () {},
            api: api,
            verify: (_) => verification.future,
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    await showEpisode(101);
    final writeButton = find.widgetWithText(
      FloatingActionButton,
      'Write a comment'.tl,
    );
    expect(writeButton, findsOneWidget);
    await tester.tap(writeButton);
    await tester.pumpAndSettle();
    expect(writeButton, findsNothing);
    await tester.enterText(find.byType(TextField), 'First episode draft');
    await tester.tap(find.byTooltip('Send'.tl));
    await tester.pump();

    await showEpisode(102);
    verification.complete('late verification');
    await tester.pumpAndSettle();
    expect(api.sent, isEmpty);
    expect(find.byType(TextField), findsNothing);

    verification = Completer<String?>();
    await showEpisode(101);
    expect(find.text('First episode draft'), findsOneWidget);
    await tester.tap(find.byTooltip('Send'.tl));
    await tester.pump();
    verification.complete('valid verification');
    await tester.pumpAndSettle();
    expect(api.sent, [(101, 'First episode draft', 'valid verification', null)]);
    expect(api.loaded, [101, 102, 101, 101]);
    expect(find.byType(TextField), findsNothing);
    expect(writeButton, findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  });

  testWidgets('replies to a comment and keeps the thread open after sending', (
    tester,
  ) async {
    final api = _CommentApi(episodeCommentList: const [
      BangumiEpisodeComment(
        id: 11,
        user: BangumiUser(username: 'alice', nickname: 'Alice'),
        content: 'Original comment',
        replies: [
          BangumiEpisodeComment(
            id: 12,
            user: BangumiUser(username: 'bob', nickname: 'Bob'),
            content: 'Existing reply',
          ),
        ],
      ),
    ]);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: EpisodeComments(
          episodeId: 101,
          binding: const BangumiBinding(
            subjectId: 1,
            type: BangumiSubjectType.anime,
            name: 'Anime',
          ),
          onLink: () {},
          api: api,
          manager: _CommentManager(),
          verify: (_) async => 'verified',
        ),
      ),
    ));
    await tester.pumpAndSettle();
    Finder replyButton(String name) => find.descendant(
      of: find.byWidgetPredicate(
        (widget) => widget is CommentCard && widget.name == name,
      ),
      matching: find.widgetWithText(TextButton, 'Reply'.tl),
    );
    final field = find.byType(TextField);
    final writeButton = find.byType(FloatingActionButton);

    await tester.tap(writeButton);
    await tester.pumpAndSettle();
    await tester.enterText(field, 'Independent top-level draft');
    await tester.tap(replyButton('Alice'));
    await tester.pumpAndSettle();
    expect(find.text('Replying to @name'.tlParams({'name': 'Alice'})),
        findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    await tester.enterText(field, 'Reply to Alice');
    await tester.tap(find.byTooltip('Close'.tl));
    await tester.pumpAndSettle();
    await tester.tap(replyButton('Alice'));
    await tester.pumpAndSettle();
    expect(find.text('Reply to Alice'), findsOneWidget);
    await tester.tap(find.byTooltip('Send'.tl));
    await tester.pumpAndSettle();

    expect(api.sent, [(101, 'Reply to Alice', 'verified', 11)]);
    expect(api.loaded, [101, 101]);
    expect(find.text('Existing reply'), findsOneWidget);
    expect(field, findsNothing);

    await tester.tap(replyButton('Bob'));
    await tester.pumpAndSettle();
    expect(find.text('Replying to @name'.tlParams({'name': 'Bob'})),
        findsOneWidget);
    await tester.enterText(field, 'Thanks!');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'.tl));
    await tester.pumpAndSettle();
    expect(api.sent.last, (101, '@Bob Thanks!', 'verified', 11));
    expect(find.text('Existing reply'), findsOneWidget);

    await tester.tap(writeButton);
    await tester.pumpAndSettle();
    expect(find.text('Independent top-level draft'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  });

  testWidgets('reply actions precede expansion and keep a narrow thread readable', (
    tester,
  ) async {
    final longReply = List.filled(4, '这是一段用来检查窄栏正文宽度的楼中楼回复。').join();
    final api = _CommentApi(episodeCommentList: [
      BangumiEpisodeComment(
        id: 11,
        content: 'A comment with a reply',
        user: const BangumiUser(username: 'alice'),
        replies: [
          BangumiEpisodeComment(
            id: 12,
            user: const BangumiUser(username: 'reader'),
            content: longReply,
          ),
        ],
      ),
    ]);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: 320,
            child: MediaQuery.withClampedTextScaling(
              minScaleFactor: 1.25,
              maxScaleFactor: 1.25,
              child: EpisodeComments(
                episodeId: 101,
                binding: const BangumiBinding(
                  subjectId: 1,
                  type: BangumiSubjectType.anime,
                  name: 'Anime',
                ),
                onLink: () {},
                api: api,
                manager: _CommentManager(),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    void expectReplyBefore(Finder reply, Finder disclosure) {
      final first = tester.getTopLeft(reply);
      final second = tester.getTopLeft(disclosure);
      expect(
        first.dy < second.dy || (first.dy == second.dy && first.dx < second.dx),
        isTrue,
      );
    }

    final expand = find.widgetWithText(TextButton, 'Show 1 reply'.tl);
    final reply = find.widgetWithText(TextButton, 'Reply'.tl);
    expectReplyBefore(reply, expand);
    await tester.tap(expand);
    await tester.pumpAndSettle();

    final body = find.byWidgetPredicate(
      (widget) => widget is RichCommentContent && widget.text == longReply,
    );
    expect(tester.getSize(body).width, greaterThanOrEqualTo(230));
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Delete comment'.tl), findsOneWidget);
    expectReplyBefore(
      reply.first,
      find.widgetWithText(TextButton, 'Hide replies'.tl),
    );
  });

  testWidgets('only the author can delete their comment after confirmation', (
    tester,
  ) async {
    final api = _CommentApi(episodeCommentList: const [
      BangumiEpisodeComment(
        id: 11,
        user: BangumiUser(username: 'other', nickname: 'Reader'),
        content: 'Another user’s comment',
      ),
      BangumiEpisodeComment(
        id: 12,
        user: BangumiUser(username: 'reader', nickname: 'Reader'),
        content: 'My episode comment',
      ),
    ]);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: EpisodeComments(
          episodeId: 101,
          binding: const BangumiBinding(
            subjectId: 1,
            type: BangumiSubjectType.anime,
            name: 'Anime',
          ),
          onLink: () {},
          api: api,
          manager: _CommentManager(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final button = find.byTooltip('Delete comment'.tl);
    expect(button, findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'.tl));
    await tester.pumpAndSettle();
    expect(api.deleted, isEmpty);
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'.tl));
    await tester.pumpAndSettle();
    expect(api.deleted, [12]);
    expect(api.loaded, [101, 101]);
    expect(button, findsNothing);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  });

  const sample = '''[
    {"id": 30, "content": "Later", "createdAt": 1700000300, "state": 0},
    {
      "id": 10, "content": "[b]Great episode[/b] (bgm38)",
      "createdAt": 1700000000, "state": 0,
      "user": {
        "id": 42, "username": "alice", "nickname": "Alice",
        "avatar": {"small": "//example.com/s.jpg",
                   "medium": "//example.com/m.jpg",
                   "large": "//example.com/l.jpg"}
      },
      "replies": [
        {"id": 12, "content": "Second reply", "createdAt": 1700000200},
        {"id": 11, "content": "First reply", "createdAt": 1700000100,
         "user": {"id": 43, "username": "bob", "nickname": "Bob"},
         "replies": []}
      ]
    }
  ]''';

  test('parses bare episode comments and replies in floor order', () {
    var comments = BangumiEpisodeComment.listFromJson(jsonDecode(sample));
    expect(comments.map((c) => c.id), [10, 30]);
    var first = comments.first;
    expect(first.content, '[b]Great episode[/b] (bgm38)');
    expect(first.state, 0);
    expect(first.time, DateTime.fromMillisecondsSinceEpoch(
      1700000000000, isUtc: true));
    expect(first.user.username, 'alice');
    expect(first.user.displayName, 'Alice');
    expect(first.user.avatar, 'https://example.com/l.jpg');
    expect(first.replies.map((c) => c.id), [11, 12]);
    expect(first.replies.first.user.displayName, 'Bob');
    expect(first.replies.first.content, 'First reply');
    expect(first.replies.first.replies, isEmpty);
    expect(comments.last.replies, isEmpty);
  });

  test('accepts a data envelope and malformed optional fields', () {
    var comments = BangumiEpisodeComment.listFromJson({
      'data': [
        null,
        'invalid',
        {},
        {'id': 2, 'floor': 1, 'createdAt': 'invalid', 'content': null,
         'state': 2, 'user': {'id': 99, 'nickname': 'Guest',
           'avatar': {'small': '//example.com/s.jpg'}},
         'replies': [null, {'id': 3, 'content': 'Reply'}]},
        {'id': 1, 'floor': 2, 'createdAt': 1e20, 'user': false,
         'content': 'Post', 'replies': {}},
      ],
    });
    expect(comments.map((c) => c.id), [2, 1]);
    expect(comments.first.time, isNull);
    expect(comments.last.time, isNull);
    expect(comments.first.content, isEmpty);
    expect(comments.first.state, 2);
    expect(comments.first.user.username, '99');
    expect(comments.first.user.displayName, 'Guest');
    expect(comments.first.user.avatar, 'https://example.com/s.jpg');
    expect(comments.first.replies.single.id, 3);
    expect(comments.last.replies, isEmpty);
    expect(BangumiEpisodeComment.listFromJson(null), isEmpty);
    expect(BangumiEpisodeComment.listFromJson({'data': null}), isEmpty);
  });

  test('drops deleted posts that have no content and no replies', () {
    var comments = BangumiEpisodeComment.listFromJson([
      {'id': 1, 'content': 'Kept', 'replies': [
        {'id': 2, 'content': '', 'state': 6},
        {'id': 3, 'content': 'Reply'},
      ]},
      {'id': 4, 'content': '', 'state': 6},
    ]);
    expect(comments.map((c) => c.id), [1]);
    expect(comments.single.replies.map((c) => c.id), [3]);
  });

  test('adapts Bangumi formatting, images and stickers for rich content', () {
    var html = bangumiCommentHtml(
      '[b]Bold[/b] [i]Italic[/i] [url=https://bgm.tv]Bangumi[/url] '
      '[img]//example.com/image.jpg[/img] (bgm38) (bgm200) (bgm520)');
    expect(html, contains('<b>Bold</b>'));
    expect(html, contains('<i>Italic</i>'));
    expect(html, contains('<a href="https://bgm.tv">Bangumi</a>'));
    expect(html, contains('<img src="https://example.com/image.jpg">'));
    expect(html, contains('/smiles/tv/15.gif'));
    expect(html, contains('/smiles/tv_vs/bgm_200.png'));
    expect(html, contains('/smiles/tv_500/bgm_520.png'));
    expect(bangumiCommentHtml('[url=javascript:alert(1)]Link[/url]'), 'Link');
    expect(bangumiCommentHtml('<b>Literal</b>'), '&lt;b&gt;Literal&lt;/b&gt;');
  });

  test('quotes, masks and code are kept as tags; colour and size are dropped',
      () {
    expect(
        bangumiCommentHtml('[quote][b]Alice[/b] said: first[/quote]Reply'),
        '<quote><b>Alice</b> said: first</quote>\nReply');
    // No second line break where there is one already.
    expect(bangumiCommentHtml('[quote]q[/quote]\nReply'),
        '<quote>q</quote>\nReply');
    expect(bangumiCommentHtml('Seen it [mask]the butler did it[/mask]'),
        'Seen it <mask>the butler did it</mask>');
    expect(bangumiCommentHtml('[code]a[0][/code]'), '<code>a[0]</code>');
    expect(
        bangumiCommentHtml('[color=grey][size=10][From an app] '
            '[url=https://bgm.tv/group/topic/1][color=grey]get[/color][/url]'
            '[/size][/color]'),
        '[From an app] <a href="https://bgm.tv/group/topic/1">get</a>');
    expect(bangumiCommentHtml('[center]Mid[/center] [user=alice]Alice[/user]'),
        'Mid @Alice');
    // Not a tag of Bangumi's: left as it was written.
    expect(bangumiCommentHtml('[spoiler] array[1]'), '[spoiler] array[1]');
  });

  test('stickers of the named sets are pictures too', () {
    // Shown as written before: "(musume_30)" in the middle of a comment.
    var html = bangumiCommentHtml('Gamblers (musume_30)(blake_16) (musume_100)');
    expect(html, contains(
        '<img src="https://bgm.tv/img/smiles/musume/musume_30.gif">'));
    expect(html, contains(
        '<img src="https://bgm.tv/img/smiles/blake/blake_16.gif">'));
    expect(html, contains('/smiles/musume/musume_100.gif'));
    expect(html, isNot(contains('(musume')));
    // Not a sticker: left as it was written.
    expect(bangumiCommentHtml('(musume_x) (other_30)'), '(musume_x) (other_30)');
  });

  group('rich content of a Bangumi comment', () {
    Widget frame(String text, {bool showImages = true}) => MaterialApp(
          home: Scaffold(
            body: RichCommentContent(
                text: text, bangumi: true, showImages: showImages),
          ),
        );

    String shown(WidgetTester tester) => tester
        .widget<RichText>(find.byType(RichText).first)
        .text
        .toPlainText();

    TextSpan part(WidgetTester tester, String text) {
      TextSpan? found;
      tester.widget<RichText>(find.byType(RichText).first).text
          .visitChildren((span) {
        if (span is TextSpan && span.text == text) {
          found = span;
          return false;
        }
        return true;
      });
      return found!;
    }

    testWidgets('shows no raw tags, and is not selectable text', (tester) async {
      await tester.pumpWidget(frame(
          '[quote][b]Alice[/b] said: first[/quote]'
          '[color=red]Reply[/color] with [s]a strike[/s] <3'));
      expect(shown(tester), 'Alice said: first\nReply with a strike <3');
      // In a list a second quick flick is a double tap to selectable
      // text: it selected a word instead of scrolling.
      expect(find.byType(SelectableText), findsNothing);
      expect(part(tester, 'Alice').style!.fontStyle, FontStyle.italic);
      expect(part(tester, '\nReply with ').style?.fontStyle,
          isNot(FontStyle.italic));
    });

    // Without the pictures themselves: loading them leaves timers behind
    // in a test.
    testWidgets('a picture splits the text, and leaves no empty lines '
        'around it', (tester) async {
      await tester.pumpWidget(frame(
          '[img]https://example.com/a.png[/img]\nWin?\n'
          '[img]https://example.com/b.png[/img]\n'
          '[img=20,20]https://example.com/c.png[/img]\nCute too\n',
          showImages: false));
      var column = tester.widget<Column>(find.descendant(
          of: find.byType(RichCommentContent), matching: find.byType(Column)));
      var parts = column.children.where((w) => w is! SizedBox).toList();
      expect(parts.map((w) => w.runtimeType), [Text, Text]);
      expect((parts[0] as Text).textSpan!.toPlainText(), 'Win?');
      expect((parts[1] as Text).textSpan!.toPlainText(), 'Cute too');
    });

    testWidgets('a link in a mask is hidden too, and a tap reveals it',
        (tester) async {
      await tester.pumpWidget(frame(
          '[mask][url=https://example.com/a]named[/url] '
          'https://example.com/bare[/mask]'));
      for (var text in ['named', ' https://example.com/bare']) {
        var style = part(tester, text).style!;
        expect(style.color, style.backgroundColor, reason: text);
      }
      // The tap reveals; it does not follow the link.
      (part(tester, 'named').recognizer as TapGestureRecognizer).onTap!();
      await tester.pump();
      var named = part(tester, 'named').style!;
      expect(named.color, isNot(named.backgroundColor));
      // Revealed, the links are links again.
      expect(part(tester, 'named').recognizer, isNotNull);
      expect(part(tester, 'https://example.com/bare').recognizer, isNotNull);
    });

    testWidgets('masked text is hidden until it is tapped', (tester) async {
      await tester.pumpWidget(frame('Seen it [mask]the butler[/mask] end'));
      var hidden = part(tester, 'the butler').style!;
      expect(hidden.color, hidden.backgroundColor);
      expect(part(tester, 'Seen it ').style?.backgroundColor, isNull);

      (part(tester, 'the butler').recognizer as TapGestureRecognizer).onTap!();
      await tester.pump();
      var revealed = part(tester, 'the butler').style!;
      expect(revealed.color, isNot(revealed.backgroundColor));
      expect(shown(tester), 'Seen it the butler end');
    });
  });
}
