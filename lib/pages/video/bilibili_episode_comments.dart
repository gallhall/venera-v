import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/rich_comment_content.dart';
import 'package:venera/foundation/context.dart';
import 'package:venera/foundation/widget_utils.dart';
import 'package:venera/foundation/danmaku/bilibili_comment_paging.dart';
import 'package:venera/foundation/danmaku/bilibili_danmaku_api.dart';
import 'package:venera/foundation/danmaku/bilibili_discussion.dart';
import 'package:venera/foundation/danmaku/danmaku_provider.dart';
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/pages/bilibili/bilibili_account_widgets.dart';
import 'package:venera/pages/video/episode_comment_layout.dart';
import 'package:venera/utils/translations.dart';

class BilibiliEpisodeComments extends StatefulWidget {
  const BilibiliEpisodeComments({
    super.key,
    required this.lookup,
    required this.target,
    required this.active,
    this.matchedAid,
  });

  final BilibiliEpisodeLookup lookup;
  final DanmakuTarget? target;
  final bool active;
  final int? matchedAid;

  @override
  State<BilibiliEpisodeComments> createState() =>
      _BilibiliEpisodeCommentsState();
}

class _BilibiliEpisodeCommentsState extends State<BilibiliEpisodeComments> {
  late Future<int?>? _aid = widget.active ? _resolve() : null;

  Future<int?> _resolve() async {
    if (widget.matchedAid case final aid?) return aid;
    final target = widget.target;
    return target == null ? null : widget.lookup.discussionAid(target);
  }

  @override
  void initState() {
    super.initState();
    widget.lookup.api.account.addListener(_accountChanged);
  }

  void _accountChanged() {
    setState(() {
      _aid = widget.active ? _resolve() : null;
    });
  }

  @override
  void didUpdateWidget(covariant BilibiliEpisodeComments oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.lookup, oldWidget.lookup)) {
      oldWidget.lookup.api.account.removeListener(_accountChanged);
      widget.lookup.api.account.addListener(_accountChanged);
    }
    if (!identical(widget.lookup, oldWidget.lookup) ||
        widget.target?.episodeKey != oldWidget.target?.episodeKey ||
        widget.matchedAid != oldWidget.matchedAid) {
      _aid = widget.active ? _resolve() : null;
    } else if (widget.active && _aid == null) {
      _aid = _resolve();
    }
  }

  @override
  void dispose() {
    widget.lookup.api.account.removeListener(_accountChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_aid == null) return const SizedBox.shrink();
    final api = widget.lookup.api;
    final body = FutureBuilder<int?>(
      future: _aid,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const AppLoadingView();
        }
        if (snapshot.hasError) {
          return AppErrorView(
            message: 'Could not load Bilibili comments'.tl,
            retry: () => setState(() {
              _aid = _resolve();
            }),
            withAppbar: false,
          );
        }
        final aid = snapshot.data;
        if (aid == null) {
          return AppEmptyView(text: 'No matching episode on Bilibili'.tl);
        }
        return _BilibiliRepliesList(
          key: ValueKey((widget.target?.episodeKey, aid)),
          api: api,
          aid: aid,
          active: widget.active,
        );
      },
    );
    final account = api.account;
    return FutureBuilder<void>(
      future: account.ready,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const AppLoadingView();
        }
        return ListenableBuilder(
          listenable: account,
          builder: (context, _) => Column(
            children: [
              if (account.session == null)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: BilibiliAccountButton(account: account),
                ),
              Expanded(
                child: KeyedSubtree(
                  key: ValueKey(account.revision),
                  child: body,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

String _loadError(Object error) => error is BilibiliSessionExpired
    ? 'Bilibili sign-in expired. Sign out in Settings > App and scan again.'.tl
    : 'Could not load Bilibili comments'.tl;

class _BilibiliRepliesList extends StatefulWidget {
  const _BilibiliRepliesList({
    super.key,
    required this.api,
    required this.aid,
    required this.active,
  });

  final BilibiliDanmakuApi api;
  final int aid;
  final bool active;

  @override
  State<_BilibiliRepliesList> createState() => _BilibiliRepliesListState();
}

class _BilibiliRepliesListState extends State<_BilibiliRepliesList> {
  final _scrollController = ScrollController(keepScrollOffset: false);
  late final _paging = BilibiliCommentPaging<String>(
    load: (offset) => widget.api.discussion(widget.aid, offset: offset),
    continuation: (page) => page.nextOffset,
  );
  bool _bottomCheckScheduled = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_checkBottom);
    _paging.addListener(_checkBottom);
    _paging.loadMore();
  }

  @override
  void didUpdateWidget(covariant _BilibiliRepliesList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _checkBottom();
  }

  void _checkBottom() {
    if (!widget.active ||
        _bottomCheckScheduled ||
        _paging.loading ||
        !_paging.hasMore ||
        _paging.error != null) {
      return;
    }
    _bottomCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _bottomCheckScheduled = false;
      if (!mounted || !widget.active || !_scrollController.hasClients) return;
      final scroll = _scrollController.position;
      if (scroll.hasContentDimensions && scroll.extentAfter < 160) {
        _paging.loadMore();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _paging.dispose();
    super.dispose();
  }

  Widget _comment(BilibiliReply reply, {bool nested = false}) {
    final localizations = MaterialLocalizations.of(context);
    final time = reply.time?.toLocal();
    final metaColor = context.colorScheme.onSurfaceVariant;
    final hasReplies = !nested && reply.replyCount > 0;
    return Column(
      key: ValueKey(reply.id),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EpisodeCommentCard(
          nested: nested,
          name: reply.author,
          avatarUrl: reply.avatar,
          bottomPadding: hasReplies ? AppSpacing.xs : AppSpacing.md,
          meta: DefaultTextStyle.merge(
            style: ts.s12.copyWith(color: metaColor),
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (time != null) Text(localizations.formatShortDate(time)),
                if (reply.likes > 0)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(PhosphorIconsRegular.thumbsUp, size: 13, color: metaColor),
                      const SizedBox(width: AppSpacing.xs),
                      Text(localizations.formatDecimal(reply.likes)),
                    ],
                  ),
              ],
            ),
          ),
          content: DefaultTextStyle.merge(
            style: ts.s14,
            child: _BilibiliReplyContent(reply: reply),
          ),
        ),
        if (hasReplies)
          _BilibiliReplyThread(
            count: reply.replyCount,
            load: (page) =>
                widget.api.discussionReplies(widget.aid, reply.id, page: page),
            openOnBilibili: _openOnBilibili,
            signedIn: widget.api.account.session != null,
            buildReply: (reply) => _comment(reply, nested: true),
          ),
      ],
    );
  }

  void _openOnBilibili() {
    launchUrlString(
      'https://www.bilibili.com/video/av${widget.aid}',
      mode: LaunchMode.externalApplication,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _paging,
    builder: (context, _) => _buildList(context),
  );

  Widget _buildList(BuildContext context) {
    final error = _paging.error;
    final replies = _paging.replies;
    if (replies.isEmpty && _paging.loading) {
      return const AppLoadingView();
    }
    if (replies.isEmpty && error != null) {
      return AppErrorView(
        message: _loadError(error),
        retry: _paging.retry,
        withAppbar: false,
      );
    }
    final limited = (_paging.reportedCount ?? 0) > replies.length;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) _checkBottom();
        return false;
      },
      child: CommentScrollArea(
        controller: _scrollController,
        child: RefreshIndicator(
          onRefresh: _paging.refresh,
          child: ListView.builder(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: AppSpacing.lg),
            itemCount: replies.length + 1,
            itemBuilder: (context, index) {
              if (index < replies.length) return _comment(replies[index]);
              if (_paging.loading) {
                return const Center(child: CircularProgressIndicator());
              }
              if (error != null) {
                return AppErrorView.inline(
                  message: _loadError(error),
                  retry: _paging.retry,
                );
              }
              if (_paging.hasMore) return const SizedBox.shrink();
              return Column(
                children: [
                  if (limited)
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Text(
                        (widget.api.account.session == null
                                ? 'Bilibili only returned some comments for guests'
                                : 'Bilibili only returned some comments')
                            .tl,
                        textAlign: TextAlign.center,
                      ),
                    )
                  else if (replies.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Text('No comments yet'.tl),
                    ),
                  TextButton(
                    onPressed: _openOnBilibili,
                    child: Text('Open comments on Bilibili'.tl),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _BilibiliReplyThread extends StatefulWidget {
  const _BilibiliReplyThread({
    required this.count,
    required this.load,
    required this.openOnBilibili,
    required this.signedIn,
    required this.buildReply,
  });

  final int count;
  final Future<BilibiliDiscussionPage> Function(int page) load;
  final VoidCallback openOnBilibili;
  final bool signedIn;
  final Widget Function(BilibiliReply reply) buildReply;

  @override
  State<_BilibiliReplyThread> createState() => _BilibiliReplyThreadState();
}

class _BilibiliReplyThreadState extends State<_BilibiliReplyThread>
    with AutomaticKeepAliveClientMixin {
  late final _paging = BilibiliCommentPaging<int>(
    load: (page) => widget.load(page ?? 1),
    continuation: (page) => page.nextPage,
  );
  bool _expanded = false;

  @override
  bool get wantKeepAlive => _expanded || _paging.replies.isNotEmpty;

  @override
  void dispose() {
    _paging.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() => _expanded = !_expanded);
    updateKeepAlive();
    if (_expanded && _paging.replies.isEmpty) _paging.loadMore();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: _paging,
      builder: (context, _) => _buildThread(),
    );
  }

  Widget _buildThread() {
    final replies = _paging.replies;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(
            start: EpisodeCommentCard.rootContentInset,
            end: AppSpacing.lg,
          ),
          child: TextButton(
            onPressed: _toggle,
            child: Text(
              _expanded
                  ? 'Hide replies'.tl
                  : widget.count == 1
                  ? 'Show 1 reply'.tl
                  : 'Show @n replies'.tlParams({'n': widget.count}),
            ),
          ),
        ),
        if (_expanded)
          EpisodeCommentReplies(
            children: [
              for (final reply in replies) widget.buildReply(reply),
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: AppSpacing.md,
                  end: AppSpacing.lg,
                ),
                child: _buildThreadFooter(replies.length),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildThreadFooter(int loadedCount) {
    if (_paging.loading) {
      return const Padding(
        padding: EdgeInsets.all(AppSpacing.md),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: CircularProgressIndicator(),
        ),
      );
    }
    if (_paging.error case final error?) {
      return AppErrorView.inline(
        message: _loadError(error),
        retry: _paging.retry,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_paging.hasMore)
          TextButton(onPressed: _paging.loadMore, child: Text('Load more'.tl))
        else if (loadedCount < widget.count) ...[
          Text(
            (widget.signedIn
                    ? 'Bilibili only returned some replies'
                    : 'Bilibili only returned some replies for guests')
                .tl,
          ),
          TextButton(
            onPressed: widget.openOnBilibili,
            child: Text('Open comments on Bilibili'.tl),
          ),
        ],
      ],
    );
  }
}

class _BilibiliReplyContent extends StatefulWidget {
  const _BilibiliReplyContent({required this.reply});

  final BilibiliReply reply;

  @override
  State<_BilibiliReplyContent> createState() => _BilibiliReplyContentState();
}

class _BilibiliReplyContentState extends State<_BilibiliReplyContent> {
  final _recognizers = <Uri, TapGestureRecognizer>{};
  static const _emoteCode = r'\[[^\[\]\r\n]+\]';
  static const _webLink = r"""https?://[^\s<>"'\[\]，。！？；：、（）【】《》“”‘’]+""";
  static final _trailingPunctuation = RegExp(r'[.,;:!?]+$');

  static String _trimWebLink(String token) {
    var missingOpeners = 0;
    for (final char in token.codeUnits) {
      if (char == 0x28) missingOpeners--;
      if (char == 0x29) missingOpeners++;
    }
    var url = token.replaceFirst(_trailingPunctuation, '');
    while (missingOpeners > 0 && url.endsWith(')')) {
      url = url
          .substring(0, url.length - 1)
          .replaceFirst(_trailingPunctuation, '');
      missingOpeners--;
    }
    return url;
  }

  @override
  void didUpdateWidget(covariant _BilibiliReplyContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reply != widget.reply) _disposeLinks();
  }

  @override
  void dispose() {
    _disposeLinks();
    super.dispose();
  }

  void _disposeLinks() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  Future<void> _openLink(Uri url) async {
    try {
      if (await launchUrlString(
        url.toString(),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {}
    if (mounted) context.showMessage(message: 'Could not open link'.tl);
  }

  @override
  Widget build(BuildContext context) {
    final reply = widget.reply;
    final labels = reply.links.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    final tokens = RegExp(
      [...labels.map(RegExp.escape), _webLink, _emoteCode].join('|'),
    );
    final children = <InlineSpan>[];
    var end = 0;
    for (final match in tokens.allMatches(reply.message)) {
      final code = match[0]!;
      final link = reply.links[code];
      final raw = _trimWebLink(code);
      final uri = link?.uri ?? BilibiliReply.webUri(raw);
      final emote = reply.emotes[code];
      if (uri == null && emote == null) continue;
      if (match.start > end) {
        children.add(TextSpan(text: reply.message.substring(end, match.start)));
      }
      if (uri != null) {
        final title = link?.title;
        final label = link == null ? raw : code;
        children.add(
          TextSpan(
            text: title != null && title.isNotEmpty ? title : label,
            style: TextStyle(
              color: context.colorScheme.primary,
              decoration: TextDecoration.underline,
            ),
            recognizer: _recognizers.putIfAbsent(
              uri,
              () => TapGestureRecognizer()..onTap = () => _openLink(uri),
            ),
          ),
        );
        end = match.start + label.length;
        continue;
      }
      if (emote == null) continue;
      final size = emote.large ? 30.0 : 20.0;
      children.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Image(
            image: CachedImageProvider(emote.url),
            width: size,
            height: size,
            semanticLabel: code,
            errorBuilder: (context, error, stackTrace) => Text(code),
          ),
        ),
      );
      end = match.end;
    }
    if (end < reply.message.length) {
      children.add(TextSpan(text: reply.message.substring(end)));
    }
    return CopyableText(
      text: reply.message,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (children.isNotEmpty) Text.rich(TextSpan(children: children)),
          if (reply.pictures.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final url in reply.pictures) CommentPicture(url: url),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
