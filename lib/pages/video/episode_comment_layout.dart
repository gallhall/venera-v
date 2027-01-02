import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/context.dart';
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/pages/comments/comments.dart';

class EpisodeCommentCard extends StatelessWidget {
  const EpisodeCommentCard({
    super.key,
    required this.name,
    required this.content,
    this.avatarUrl,
    this.meta,
    this.actions,
    this.nested = false,
    this.bottomPadding = AppSpacing.md,
  });

  static const _rootAvatarSize = 36.0;
  static const rootContentInset =
      AppSpacing.lg + _rootAvatarSize + AppSpacing.md;

  final String name;
  final String? avatarUrl;
  final Widget content;
  final Widget? meta;
  final Widget? actions;
  final bool nested;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final avatarSize = nested ? 28.0 : _rootAvatarSize;
    final url = avatarUrl;
    return CommentCard(
      padding: EdgeInsetsDirectional.fromSTEB(
        nested ? AppSpacing.md : AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        bottomPadding,
      ),
      avatarSpacing: nested ? AppSpacing.sm : AppSpacing.md,
      contentSpacing: 6,
      avatar: ClipOval(
        child: Container(
          color: context.colorScheme.surfaceContainerHigh,
          width: avatarSize,
          height: avatarSize,
          child: url == null || url.isEmpty
              ? Icon(PhosphorIconsRegular.user, size: nested ? 18 : 24)
              : AnimatedImage(image: CachedImageProvider(url)),
        ),
      ),
      name: name,
      meta: meta,
      content: content,
      actions: actions,
    );
  }
}

/// Put the thread alongside the parent avatar column so it keeps its width.
class EpisodeCommentReplies extends StatelessWidget {
  const EpisodeCommentReplies({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(
      start: AppSpacing.xl,
      bottom: AppSpacing.sm,
    ),
    child: DecoratedBox(
      decoration: BoxDecoration(
        border: BorderDirectional(
          start: BorderSide(color: context.colorScheme.outlineVariant),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}
