import 'package:flutter/foundation.dart';

import 'bilibili_discussion.dart';

/// Owns the loaded comments and the continuation for a single list or thread.
class BilibiliCommentPaging<T> extends ChangeNotifier {
  BilibiliCommentPaging({
    required Future<BilibiliDiscussionPage> Function(T? cursor) load,
    required T? Function(BilibiliDiscussionPage page) continuation,
  }) : _load = load,
       _continuation = continuation;

  final Future<BilibiliDiscussionPage> Function(T? cursor) _load;
  final T? Function(BilibiliDiscussionPage page) _continuation;
  final _replies = <int, BilibiliReply>{};
  final _seenContinuations = <T>{};
  T? _cursor;
  int _generation = 0;
  int? _reportedCount;
  Object? _error;
  bool _retryRefresh = false;
  bool _loading = false;
  bool _hasMore = true;

  List<BilibiliReply> get replies => _replies.values.toList(growable: false);
  int? get reportedCount => _reportedCount;
  Object? get error => _error;
  bool get loading => _loading;
  bool get hasMore => _hasMore;

  Future<void> loadMore() async {
    if (_loading || !_hasMore || _error != null) return;
    await _request(refresh: false);
  }

  Future<void> refresh() => _request(refresh: true);

  Future<void> retry() async {
    if (_error == null || _loading) return;
    await _request(refresh: _retryRefresh);
  }

  Future<void> _request({required bool refresh}) async {
    final generation = ++_generation;
    final cursor = refresh ? null : _cursor;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final page = await _load(cursor);
      if (_generation != generation) return;
      if (refresh) {
        _replies.clear();
        _seenContinuations.clear();
        _reportedCount = null;
      }
      final before = _replies.length;
      for (final reply in page.replies) {
        _replies.putIfAbsent(reply.id, () => reply);
      }
      final next = _continuation(page);
      _cursor = next;
      _reportedCount = page.reportedCount ?? _reportedCount;
      _hasMore =
          next != null &&
          _replies.length > before &&
          _seenContinuations.add(next);
    } catch (error) {
      if (_generation != generation) return;
      _error = error;
      _retryRefresh = refresh;
    } finally {
      if (_generation == generation) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }
}
