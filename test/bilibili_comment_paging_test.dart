import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/danmaku/bilibili_comment_paging.dart';
import 'package:venera/foundation/danmaku/bilibili_discussion.dart';

BilibiliReply _reply(int id) => BilibiliReply(
  id: id,
  author: '',
  avatar: null,
  message: '',
  time: null,
  likes: 0,
  replyCount: 0,
);

void main() {
  test('a refresh drops results from the previous request', () async {
    final old = Completer<BilibiliDiscussionPage>();
    final loaders = [
      old.future,
      Future.value(BilibiliDiscussionPage([_reply(2)], nextOffset: 'next')),
    ];
    final paging = BilibiliCommentPaging<String>(
      load: (_) => loaders.removeAt(0),
      continuation: (page) => page.nextOffset,
    );
    addTearDown(paging.dispose);
    final pending = paging.loadMore();
    await paging.loadMore();
    expect(loaders, hasLength(1));
    await paging.refresh();
    old.complete(BilibiliDiscussionPage([_reply(1)]));
    await pending;
    expect(paging.replies.map((reply) => reply.id), [2]);
    expect(paging.hasMore, isTrue);
  });

  test('retries the same page and stops if the cursor repeats', () async {
    final requests = <int?>[];
    final paging = BilibiliCommentPaging<int>(
      load: (page) async {
        requests.add(page);
        if (page == null) {
          return BilibiliDiscussionPage([_reply(1)], nextPage: 2);
        }
        if (requests.length == 2) throw StateError('network');
        return BilibiliDiscussionPage([_reply(1), _reply(2)], nextPage: 2);
      },
      continuation: (page) => page.nextPage,
    );
    addTearDown(paging.dispose);
    await paging.loadMore();
    await paging.loadMore();
    expect(paging.error, isA<StateError>());
    await paging.loadMore();
    await paging.retry();
    await paging.loadMore();
    expect(requests, [null, 2, 2]);
    expect(paging.replies.map((reply) => reply.id), [1, 2]);
    expect(paging.hasMore, isFalse);
  });
}
