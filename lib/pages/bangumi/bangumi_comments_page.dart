part of 'bangumi_panel.dart';

class BangumiCommentsPage extends StatefulWidget {
  const BangumiCommentsPage({
    super.key,
    required this.binding,
    this.api,
    this.manager,
  });

  final BangumiBinding binding;
  final BangumiApi? api;
  final BangumiManager? manager;

  @override
  State<BangumiCommentsPage> createState() => _BangumiCommentsPageState();
}

class _BangumiCommentsPageState extends State<BangumiCommentsPage> {
  final comments = <BangumiComment>[];
  final controller = ScrollController();
  late final api = widget.api ?? BangumiApi();

  bool isLoading = false;
  bool hasMore = true;
  int offset = 0;
  int _request = 0;
  String? error;

  @override
  void initState() {
    super.initState();
    controller.addListener(onScroll);
    load();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void onScroll() {
    if (controller.hasClients &&
        controller.position.extentAfter < 300 &&
        error == null) {
      load();
    }
  }

  Future<void> load({bool refresh = false}) async {
    if (!refresh && (isLoading || !hasMore)) {
      return;
    }
    final request = ++_request;
    setState(() {
      isLoading = true;
      error = null;
      if (refresh) {
        comments.clear();
        offset = 0;
        hasMore = true;
      }
    });
    if (refresh && controller.hasClients) controller.jumpTo(0);
    try {
      var page = await api.comments(widget.binding.subjectId, offset: offset);
      if (!mounted || request != _request) {
        return;
      }
      setState(() {
        comments.addAll(page.data);
        offset += page.count;
        hasMore = page.count > 0 && offset < page.total;
      });
    } catch (e, s) {
      Log.error('Bangumi', e.toString(), s);
      if (mounted && request == _request) {
        setState(() => error = e.toString());
      }
    } finally {
      if (mounted && request == _request) {
        setState(() => isLoading = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            onScroll();
          }
        });
      }
    }
  }

  Future<void> _writeReview() async {
    final manager = widget.manager ?? BangumiManager();
    if (!manager.isLoggedIn) {
      if (!await showBangumiLoginDialog(context) || !mounted) return;
    }
    final token = manager.token;
    final user = manager.user;
    if (token == null || user == null) return;
    final saved = await showFormSheet<bool>(
      context,
      builder: (context) => _BangumiShortReviewEditor(
        binding: widget.binding,
        manager: manager,
        token: token,
        username: user.username,
      ),
    );
    if (saved != true || !mounted) return;
    context.showMessage(message: 'Saved'.tl);
    await load(refresh: true);
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    if (comments.isEmpty && isLoading) {
      body = const AppLoadingView();
    } else if (comments.isEmpty && error != null) {
      body = AppErrorView(message: error!, retry: load, withAppbar: false);
    } else if (comments.isEmpty && !hasMore) {
      body = AppEmptyView(text: "No comments yet".tl);
    } else {
      body = CommentScrollArea(
        controller: controller,
        child: ListView.builder(
        controller: controller,
        padding: EdgeInsets.only(bottom: context.padding.bottom + 88),
        itemCount: comments.length + 1,
        itemBuilder: (context, index) {
          if (index < comments.length) {
            return buildComment(comments[index]);
          }
          if (error != null) {
            return AppErrorView.inline(message: error!, retry: load);
          }
          return isLoading
              ? const AppLoadingView().paddingAll(16)
              : const SizedBox();
        },
        ),
      );
    }
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: _writeReview,
        icon: const Icon(PhosphorIconsRegular.pencilSimple),
        label: Text('Write a short review'.tl),
      ),
      body: SafeArea(top: false, bottom: false, child: Column(
        children: [
          Appbar(title: Text('Subject short reviews'.tl)),
          Expanded(child: AppContentWidth(maxWidth: 800, child: body)),
        ],
      )),
    );
  }

  Widget buildComment(BangumiComment comment) {
    var time = comment.time?.toLocal();
    String pad(int value) => value.toString().padLeft(2, '0');
    return CommentCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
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
              ? const Icon(PhosphorIconsRegular.user)
              : AnimatedImage(image: CachedImageProvider(comment.user.avatar)),
        ),
      ),
      name: comment.user.displayName,
      meta: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (comment.rate > 0)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  PhosphorIconsFill.star,
                  size: 16,
                  color: context.colorScheme.primary,
                ),
                Text('${comment.rate} / 10', style: ts.s12),
              ],
            ),
          if (BangumiCollectionType.values.contains(comment.type))
            Text(
              _statusName(comment.type, widget.binding.isBook),
              style: ts.s12.copyWith(
                color: context.colorScheme.onSurfaceVariant,
              ),
            ),
          if (time != null)
            Text(
              '${time.year}-${pad(time.month)}-${pad(time.day)} '
              '${pad(time.hour)}:${pad(time.minute)}',
              style: ts.s12.copyWith(
                color: context.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
      content: CopyableText(
        text: comment.comment,
        child: Text(comment.comment, style: ts.s14),
      ),
    );
  }
}
