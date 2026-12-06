import 'package:flutter/material.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/rich_comment_content.dart';
import 'package:venera/foundation/bangumi/bangumi.dart';
import 'package:venera/foundation/context.dart';
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/widget_utils.dart';
import 'package:venera/pages/bangumi/bangumi_comment_verification.dart';
import 'package:venera/pages/bangumi/bangumi_panel.dart';
import 'package:venera/pages/comments/comments.dart';
import 'package:venera/utils/translations.dart';

class EpisodeComments extends StatefulWidget {
  const EpisodeComments({
    super.key,
    required this.episodeId,
    required this.binding,
    required this.onLink,
    this.active = true,
    this.api,
    this.manager,
    this.verify = verifyBangumiComment,
  });

  final int? episodeId;
  final BangumiBinding? binding;
  final VoidCallback onLink;
  final bool active;
  final BangumiApi? api;
  final BangumiManager? manager;
  final Future<String?> Function(BuildContext) verify;

  @override
  State<EpisodeComments> createState() => _EpisodeCommentsState();
}

class _EpisodeCommentsState extends State<EpisodeComments> {
  late final api = widget.api ?? BangumiApi();
  BangumiManager get _manager => widget.manager ?? BangumiManager();
  List<BangumiEpisodeComment> comments = [];
  final expanded = <int>{};
  bool loading = false;
  String? error;
  int request = 0;
  bool _needsLoad = true;
  int _episodeRevision = 0;
  final _draft = TextEditingController();
  final _scrollController = ScrollController(keepScrollOffset: false);
  final _drafts = <int, String>{};
  bool _composing = false;
  bool _sending = false;
  bool _deleting = false;
  bool _needsToken = false;
  String? _sendError;

  @override
  void initState() {
    super.initState();
    if (widget.active) load();
  }

  @override
  void didUpdateWidget(covariant EpisodeComments oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.episodeId != widget.episodeId ||
        oldWidget.binding?.subjectId != widget.binding?.subjectId) {
      if (_draft.text.isNotEmpty && oldWidget.episodeId != null) {
        final id = oldWidget.episodeId!;
        _drafts[id] = _draft.text;
      } else {
        _drafts.remove(oldWidget.episodeId);
      }
      _episodeRevision++;
      _draft.text = _drafts[widget.episodeId] ?? '';
      _composing = _draft.text.isNotEmpty;
      _sending = false;
      _needsToken = false;
      _sendError = null;
      request++;
      _needsLoad = true;
    }
    if (widget.active && _needsLoad) {
      load();
    }
  }

  @override
  void dispose() {
    _draft.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final id = widget.episodeId;
    final text = _draft.text.trim();
    if (id == null || _sending || text.isEmpty) return;
    final revision = _episodeRevision;
    bool isCurrent() => mounted && _episodeRevision == revision;
    final manager = _manager;
    setState(() {
      _sending = true;
      _sendError = null;
    });
    try {
      if (manager.token == null || _needsToken) {
        if (!await showBangumiLoginDialog(context, forEpisodeComments: true) ||
            !isCurrent()) {
          return;
        }
        _needsToken = false;
      }
      final accountToken = manager.token;
      if (accountToken == null) return;
      final verification = await widget.verify(context);
      if (!isCurrent() || verification == null) return;
      if (manager.token != accountToken) {
        setState(() => _sendError = 'Bangumi account changed. Please try again.'.tl);
        return;
      }
      await (widget.api ?? manager.api).postEpisodeComment(
        id,
        content: text,
        turnstileToken: verification,
      );
      if (!isCurrent()) {
        if (mounted && widget.episodeId != id && _drafts[id]?.trim() == text) {
          _drafts.remove(id);
        }
        return;
      }
      _drafts.remove(id);
      _draft.clear();
      setState(() => _composing = false);
      context.showMessage(message: 'Comment posted'.tl);
      await load();
    } on BangumiException catch (e) {
      if (!isCurrent()) return;
      setState(() {
        _needsToken = e.statusCode == 401 || e.code == 'MISSING_SCOPE';
        _sendError = e.code == 'MISSING_SCOPE'
            ? 'This Bangumi token needs the Post and reply permission'.tl
            : e.message;
      });
    } catch (_) {
      if (isCurrent()) {
        setState(() => _sendError = 'Could not send the comment'.tl);
      }
    } finally {
      if (isCurrent()) setState(() => _sending = false);
    }
  }

  bool _canDelete(BangumiEpisodeComment comment) {
    final username = _manager.user?.username;
    return _manager.token != null &&
        username != null &&
        comment.user.username == username &&
        comment.content.trim().isNotEmpty;
  }

  void _confirmDelete(BangumiEpisodeComment comment) {
    final accountToken = _manager.token;
    final revision = _episodeRevision;
    showConfirmDialog(
      context: context,
      title: 'Delete comment'.tl,
      content: 'Delete this published episode comment?'.tl,
      confirmText: 'Delete',
      onConfirm: () {
        if (!mounted || revision != _episodeRevision) return;
        if (accountToken != _manager.token || !_canDelete(comment)) {
          context.showMessage(
            message: 'Bangumi account changed. Please try again.'.tl,
          );
          return;
        }
        _deleteComment(comment.id);
      },
    );
  }

  Future<void> _deleteComment(int commentId) async {
    if (_deleting) return;
    final episodeId = widget.episodeId;
    setState(() => _deleting = true);
    try {
      await (widget.api ?? _manager.api).deleteEpisodeComment(commentId);
      if (!mounted) return;
      context.showMessage(message: 'Comment deleted'.tl);
      if (episodeId == widget.episodeId) await load(keepList: true);
    } on BangumiException catch (error) {
      if (!mounted) return;
      context.showMessage(
        message: error.code == 'MISSING_SCOPE'
            ? 'This Bangumi token needs the Post and reply permission'.tl
            : error.message,
      );
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Future<void> load({bool keepList = false}) async {
    if (!widget.active) {
      _needsLoad = true;
      return;
    }
    _needsLoad = false;
    var token = ++request;
    var id = widget.episodeId;
    setState(() {
      if (!keepList) {
        comments = [];
        expanded.clear();
      }
      error = null;
      loading = id != null && comments.isEmpty;
    });
    if (id == null) {
      return;
    }
    try {
      var result = await api.episodeComments(id);
      if (!mounted || token != request) {
        return;
      }
      setState(() {
        comments = result;
        loading = false;
      });
    } catch (e, s) {
      Log.error('Bangumi', e.toString(), s);
      if (mounted && token == request) {
        setState(() {
          error = e.toString();
          loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _manager,
    builder: (context, _) => _buildPanel(context),
  );

  Widget _buildPanel(BuildContext context) {
    Widget body;
    final canWrite = widget.episodeId != null;
    final showWriteButton = canWrite && !_composing;
    var binding = widget.binding;
    if (binding == null) {
      body = AppEmptyView(
        text: 'Not linked to Bangumi'.tl,
        action: FilledButton(
          onPressed: widget.onLink,
          child: Text('Link to Bangumi'.tl),
        ),
      );
    } else if (loading) {
      body = const AppLoadingView();
    } else if (error != null) {
      body = AppErrorView(message: error!, retry: load, withAppbar: false);
    } else if (comments.isEmpty) {
      body = AppEmptyView(
        text: 'No comments for this episode'.tl,
        action: TextButton(
          onPressed: () => showSubPage(
            context, BangumiCommentsPage(binding: binding)),
          child: Text('View subject short reviews'.tl),
        ),
      );
    } else {
      body = CommentScrollArea(
        controller: _scrollController,
        child: ListView.builder(
        key: ValueKey(widget.episodeId),
        controller: _scrollController,
        padding: EdgeInsets.only(
          // The input row takes up part of the floating button's clearance.
          // Only remove as much padding as the row adds below the list.
          bottom: canWrite
              ? 88.0 - (_composing ? kMinInteractiveDimension : 0)
              : AppSpacing.lg,
        ),
        itemCount: comments.length,
        itemBuilder: (context, index) => buildComment(comments[index]),
        ),
      );
    }
    // Keep the list in the same subtree when the input row opens or closes.
    body = Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          padding: EdgeInsets.only(
            bottom: showWriteButton && comments.isEmpty ? 80 : 0,
          ),
          child: body,
        ),
        if (showWriteButton)
          Positioned(
            right: AppSpacing.lg,
            bottom: AppSpacing.lg,
            child: FloatingActionButton.extended(
              heroTag: null,
              onPressed: () => setState(() => _composing = true),
              icon: const Icon(Icons.edit_outlined),
              label: Text('Write a comment'.tl),
            ),
          ),
      ],
    );
    return SafeArea(
      top: false,
      child: Column(
        children: [
          Expanded(child: body),
          if (canWrite && _composing)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_sendError case final message?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: Text(message,
                        style: TextStyle(color: context.colorScheme.error)),
                    ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      IconButton(
                        onPressed: _sending ? null : () => setState(() => _composing = false),
                        tooltip: 'Close'.tl,
                        icon: const Icon(Icons.close),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _draft,
                          enabled: !_sending,
                          autofocus: true,
                          minLines: 1,
                          maxLines: 4,
                          decoration: InputDecoration(
                            hintText: 'Comment'.tl,
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _draft,
                        builder: (context, value, child) => IconButton.filled(
                          onPressed: _sending || value.text.trim().isEmpty ? null : _send,
                          tooltip: 'Send'.tl,
                          icon: _sending
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.send_outlined),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget buildComment(BangumiEpisodeComment comment, {bool reply = false}) {
    var time = comment.time?.toLocal();
    String pad(int value) => value.toString().padLeft(2, '0');
    var isExpanded = expanded.contains(comment.id);
    return CommentCard(
      key: ValueKey(comment.id),
      padding: EdgeInsets.symmetric(
        horizontal: reply ? AppSpacing.sm : AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      avatarSpacing: AppSpacing.md,
      contentSpacing: 6,
      avatar: ClipOval(
        child: Container(
          color: context.colorScheme.surfaceContainerHigh,
          width: 36,
          height: 36,
          child: comment.user.avatar.isEmpty
              ? const Icon(Icons.person_outlined)
              : AnimatedImage(image: CachedImageProvider(comment.user.avatar)),
        ),
      ),
      name: comment.user.displayName,
      trailing: _canDelete(comment)
          ? IconButton(
              tooltip: 'Delete comment'.tl,
              onPressed: _deleting ? null : () => _confirmDelete(comment),
              icon: const Icon(Icons.delete_outline),
            )
          : null,
      meta: Text(
        [
          'Bangumi',
          if (time != null)
            '${time.year}-${pad(time.month)}-${pad(time.day)} '
                '${pad(time.hour)}:${pad(time.minute)}',
        ].join(' · '),
        style: ts.s12.copyWith(color: context.colorScheme.onSurfaceVariant),
      ),
      content: DefaultTextStyle.merge(
        style: ts.s14,
        child: RichCommentContent(
          key: ValueKey(comment.content),
          text: comment.content,
          bangumi: true,
        ),
      ),
      actions: comment.replies.isEmpty ? null : Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton(
            onPressed: () => setState(() {
              if (isExpanded) {
                expanded.remove(comment.id);
              } else {
                expanded.add(comment.id);
              }
            }),
            child: Text(isExpanded
                ? 'Hide replies'.tl
                : comment.replies.length == 1
                    ? 'Show 1 reply'.tl
                    : 'Show @n replies'
                        .tlParams({'n': comment.replies.length})),
          ),
          if (isExpanded)
            for (var item in comment.replies) buildComment(item, reply: true),
        ],
      ),
    );
  }
}
