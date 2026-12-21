part of 'components.dart';

/// Mirrors the user's cover density without starting a ticker for every tile.
class ComicGridPlaceholder extends StatelessWidget {
  const ComicGridPlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    final grid = SliverGridDelegateWithComics(
      textScaler: MediaQuery.textScalerOf(context),
    );
    final color = context.colorScheme.surfaceContainerHighest;
    final cover = DecoratedBox(
      decoration: BoxDecoration(
        color: context.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
    );
    Widget line(double width) => FractionallySizedBox(
      widthFactor: width,
      child: Container(
        height: AppSpacing.sm,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(AppRadius.xs),
        ),
      ),
    );
    final tile = grid.useBriefMode
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 6, child: cover),
                Expanded(child: Center(child: line(0.76))),
              ],
            ),
          )
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Flexible(child: AspectRatio(aspectRatio: 0.68, child: cover)),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  flex: 2,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [line(0.9), line(0.45), line(0.7)],
                  ),
                ),
              ],
            ),
          );
    return Semantics(
      label: 'Loading'.tl,
      excludeSemantics: true,
      child: IgnorePointer(
        child: Stack(
          children: [
            CustomScrollView(
              // The enclosing list stores a page map, not a scroll offset.
              key: const PageStorageKey('loading-grid'),
              primary: false,
              physics: const NeverScrollableScrollPhysics(),
              slivers: [
                SliverLayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.crossAxisExtent <= 0) {
                      return const SliverToBoxAdapter();
                    }
                    final layout = grid.getLayout(constraints);
                    final last = layout.getMaxChildIndexForScrollOffset(
                      constraints.viewportMainAxisExtent,
                    );
                    return SliverGrid.builder(
                      gridDelegate: grid,
                      itemCount: last + 1,
                      itemBuilder: (_, _) => AppImageTransition(child:tile),
                    );
                  },
                ),
              ],
            ),
            if (!MediaQuery.disableAnimationsOf(context))
              const LinearProgressIndicator(minHeight: 2),
          ],
        ),
      ),
    );
  }
}

class AppLoadingView extends StatelessWidget {
  const AppLoadingView({super.key, this.size = 32});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SizedBox(
        width: size,
        height: size,
        child: MediaQuery.disableAnimationsOf(context)
            ? Icon(
                PhosphorIconsRegular.hourglassHigh,
                size: size,
                color: context.colorScheme.primary,
                semanticLabel: 'Loading'.tl,
              )
            : CircularProgressIndicator(
                semanticsLabel: 'Loading'.tl,
                strokeWidth: size <= 24 ? 2 : 3,
                strokeCap: StrokeCap.round,
              ),
      ),
    );
  }
}

class AppErrorView extends StatelessWidget {
  const AppErrorView({
    super.key,
    required this.message,
    this.cause,
    this.retry,
    this.retryText,
    this.action,
    this.withAppbar = false,
  }) : _inline = false;

  const AppErrorView.inline({
    super.key,
    required this.message,
    this.cause,
    this.retry,
    this.retryText,
    this.action,
  }) : _inline = true,
       withAppbar = false;

  final String message;
  final Object? cause;
  final VoidCallback? retry;
  final String? retryText;
  final Widget? action;
  final bool withAppbar;
  final bool _inline;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final error = friendlyError(message, cause: cause);
    final cloudflare =
        CloudflareException.fromString(message) ??
        (cause is CloudflareException ? cause as CloudflareException : null);
    final verify =
        error.kind == FriendlyErrorKind.cloudflare && cloudflare != null;
    final VoidCallback? onRetry;
    if (retry == null) {
      onRetry = null;
    } else if (cloudflare != null &&
        error.kind == FriendlyErrorKind.cloudflare) {
      onRetry = () => passCloudflare(cloudflare, retry!);
    } else {
      onRetry = retry;
    }
    final label = verify ? 'Verify'.tl : retryText ?? 'Retry'.tl;
    final details = TextButton(
      onPressed: () => showErrorDetails(context, message),
      child: Text('Details'.tl),
    );
    if (_inline) {
      const compact = ButtonStyle(
        padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
        minimumSize: WidgetStatePropertyAll(Size(0, 20)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      );
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stacked =
                action != null ||
                retryText != null ||
                constraints.maxWidth <
                    MediaQuery.textScalerOf(context).scale(14) * 30;
            final summary = Text(
              [
                error.title,
                if (error.detail?.isNotEmpty == true) error.detail!,
              ].join(' · '),
              maxLines: stacked ? null : 1,
              overflow: stacked ? null : TextOverflow.ellipsis,
              style: ts.s14.copyWith(color: colors.onSurfaceVariant),
            );
            final buttons = Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (action != null) action!,
                if (onRetry != null)
                  TextButton(
                    onPressed: onRetry,
                    style: stacked ? null : compact,
                    child: Text(label),
                  ),
                TextButton(
                  onPressed: () => showErrorDetails(context, message),
                  style: stacked ? null : compact,
                  child: Text('Details'.tl),
                ),
              ],
            );
            return Row(
              crossAxisAlignment: stacked
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              children: [
                Icon(PhosphorIconsRegular.warningCircle, size: 18, color: colors.error),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: stacked
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [summary, buttons],
                        )
                      : summary,
                ),
                if (!stacked) buttons,
              ],
            );
          },
        ),
      );
    }
    Widget body = Center(
      child: SingleChildScrollView(
        key: const PageStorageKey('error-view'),
        primary: false,
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _StateIcon(PhosphorIconsRegular.warningCircle, error: true),
              const SizedBox(height: AppSpacing.lg),
              Text(
                error.title,
                textAlign: TextAlign.center,
                style: ts.s16.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colors.onSurface,
                ),
              ),
              if (error.detail?.isNotEmpty == true) ...[
                const SizedBox(height: 8),
                Text(
                  error.detail!,
                  textAlign: TextAlign.center,
                  style: ts.s14.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  details,
                  if (action != null) action!,
                  if (onRetry != null)
                    FilledButton.icon(
                      onPressed: onRetry,
                      icon: Icon(
                        verify ? PhosphorIconsRegular.shieldCheck : PhosphorIconsRegular.arrowClockwise,
                      ),
                      label: Text(label),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (withAppbar) {
      body = Column(
        children: [
          const Appbar(title: Text('')),
          Expanded(child: body),
        ],
      );
    }
    return Material(child: body);
  }
}

Future<void> showErrorDetails(BuildContext context, String message) async {
  await showOptionsSheet<String>(
    context,
    title: 'Error details'.tl,
    forceBottomSheet: true,
    options: const {},
    content: Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.4,
            ),
            child: SingleChildScrollView(child: SelectableText(message)),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: message));
                  if (context.mounted) {
                    context.showMessage(kind: ToastKind.success, message: 'Copied'.tl);
                  }
                },
                child: Text('Copy'.tl),
              ),
              TextButton(
                onPressed: () => saveFile(
                  data: utf8.encode(Log().toString()),
                  filename: 'log.txt',
                ),
                child: Text('Export logs'.tl),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _StateIcon extends StatelessWidget {
  const _StateIcon(this.icon, {this.error = false});

  final IconData icon;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final color = error ? colors.error : colors.primary;
    return ExcludeSemantics(
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color.withValues(alpha: .09),
        ),
        child: Icon(icon, size: 30, color: color),
      ),
    );
  }
}

class AppEmptyView extends StatelessWidget {
  const AppEmptyView({
    super.key,
    required this.text,
    this.icon = PhosphorIconsRegular.tray,
    this.action,
  }) : _inline = false;

  const AppEmptyView.inline(this.text, {super.key})
    : icon = PhosphorIconsRegular.tray,
      action = null,
      _inline = true;

  final String text;
  final IconData icon;
  final Widget? action;
  final bool _inline;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final style = ts.s14.copyWith(color: colors.onSurfaceVariant);
    if (_inline) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 18, color: colors.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: style)),
          ],
        ),
      );
    }
    return Center(
      child: SingleChildScrollView(
        key: const PageStorageKey('empty-view'),
        primary: false,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _StateIcon(icon),
            const SizedBox(height: AppSpacing.md),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                text,
                style: ts.s16.copyWith(color: colors.onSurfaceVariant, height: 1.45),
                textAlign: TextAlign.center,
              ),
            ),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

class ListFooter extends StatelessWidget {
  const ListFooter.loading({super.key})
    : message = null,
      cause = null,
      retry = null;

  const ListFooter.error({
    super.key,
    required String this.message,
    this.cause,
    required VoidCallback this.retry,
  });

  final String? message;
  final Object? cause;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) {
    if (message != null) {
      return AppErrorView.inline(message: message!, cause: cause, retry: retry);
    }
    return const SizedBox(height: 56, child: AppLoadingView(size: 24));
  }
}

class SliverListFooter extends StatelessWidget {
  const SliverListFooter.linear({super.key})
    : footer = const _LinearLoadingFooter();

  const SliverListFooter.loading({super.key})
    : footer = const ListFooter.loading();

  SliverListFooter.error({
    super.key,
    required String message,
    Object? cause,
    required VoidCallback retry,
  }) : footer = ListFooter.error(message: message, cause: cause, retry: retry);

  final Widget footer;

  @override
  Widget build(BuildContext context) {
    // Keep the footer lazy so offscreen loading indicators do not animate.
    return SliverList.list(children: [const SizedBox(), footer]);
  }
}

class _LinearLoadingFooter extends StatelessWidget {
  const _LinearLoadingFooter();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: Center(
        child: MediaQuery.disableAnimationsOf(context)
            ? Text('Loading'.tl)
            : LinearProgressIndicator(minHeight: 2, semanticsLabel: 'Loading'.tl),
      ),
    );
  }
}
