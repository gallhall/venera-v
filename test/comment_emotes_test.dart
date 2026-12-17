import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/rich_comment_content.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/comments/comments.dart';
import 'package:venera/utils/translations.dart';

const url = 'https://example.org/smile.gif';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  test('invalid emotes stay literal and oversized images are bounded', () {
    final comment = Comment.fromJson({
      'userName': 'Reader',
      'content': '[a][b][c][d][e]',
      'emotes': {
        '[a]': 'file:///local',
        '[b]': {'url': url, 'size': 1000},
        '[c]': {'url': url, 'size': -1},
        '[d]': 42,
        '[e]': url,
        '[unused]': url,
        '': url,
      },
    });
    expect(comment.emotes.keys, ['[b]', '[c]', '[e]']);
    expect(comment.emotes.values.map((e) => e.size), [48, 16, 22]);
    expect(CommentEmote.fromMap(null, '[x]'), isEmpty);
  });

  Future<void> seed(WidgetTester tester) async {
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawColor(Colors.blue, ui.BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(40, 40);
      picture.dispose();
      const key = CachedImageProvider(url);
      imageCache.putIfAbsent(
        key,
        () =>
            OneFrameImageStreamCompleter(Future.value(ImageInfo(image: image))),
      );
      addTearDown(() => imageCache.evict(key));
    });
  }

  for (final compact in [true, false]) {
    testWidgets('source codes stay inline, compact=$compact', (tester) async {
      await seed(tester);
      final comment = Comment.fromJson({
        'userName': 'Reader',
        'content': 'A<b>[x+]</b>B[x+][unknown]<img src="$url">',
        'emotes': {
          '[x+]': {'url': url, 'size': 28},
          '[x': url,
        },
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CommentTile(
              comment: comment,
              target: CommentTarget.custom(
                load: (_, _) async => const Res(<Comment>[]),
              ),
              compact: compact,
              showActions: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<CopyableText>(find.byType(CopyableText)).text,
        'A[x+]B[x+][unknown]',
      );
      final inline = find.byWidgetPredicate(
        (w) => w is Image && w.semanticLabel == '[x+]',
      );
      expect(inline, findsNWidgets(2));
      expect(tester.getSize(inline.first), const Size.square(28));
      expect(
        tester.getTopLeft(inline.first).dx,
        lessThan(tester.getTopLeft(inline.last).dx),
      );
      expect(
        find.byType(CommentPicture),
        compact ? findsNothing : findsOneWidget,
      );
    });
  }

  testWidgets('explicit sticker markup and a reused comment row', (
    tester,
  ) async {
    await seed(tester);
    Widget show(String text) => MaterialApp(
      home: Scaffold(body: RichCommentContent(text: text, showImages: false)),
    );
    await tester.pumpWidget(
      show('before<img data-emote="[ok]" src="$url" size="32">after'),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(Image)), const Size.square(32));
    expect(
      tester.widget<CopyableText>(find.byType(CopyableText)).text,
      'before[ok]after',
    );
    await tester.pumpWidget(
      show('changed<img data-emote="[bad]" src="file:///local">'),
    );
    expect(find.byType(Image), findsNothing);
    expect(find.text('changed[bad]'), findsOneWidget);
  });

  testWidgets('failed images show the original emote code', (tester) async {
    const key = CachedImageProvider(url);
    final frame = Completer<ImageInfo>();
    imageCache.putIfAbsent(
      key,
      () => OneFrameImageStreamCompleter(frame.future),
    );
    addTearDown(() => imageCache.evict(key));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RichCommentContent(
            text: '[oops]',
            emotes: CommentEmote.fromMap({'[oops]': url}, '[oops]'),
          ),
        ),
      ),
    );
    frame.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(find.text('[oops]'), findsOneWidget);
  });
}
