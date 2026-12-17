part of 'components.dart';

/// Colours for chrome drawn directly over video frames or comic pages, which
/// can be any colour: a dark scrim with light content, independent of theme.
abstract final class MediaOverlayColors {
  static const scrim = Color(0x99000000);
  static const scrimLight = Color(0x59000000);
  static const content = Colors.white;
  static const contentMuted = Colors.white70;
  static const track = Colors.white24;
  static const shade = Color(0x8A000000);
  static const dim = Color(0x66000000);
  static const warning = Colors.redAccent;

  static Color background(BuildContext context, {bool light = false}) {
    if (MediaQuery.highContrastOf(context)) return Colors.black;
    return light ? scrimLight : scrim;
  }
}

/// The one pill for text/icon hints and small buttons over media.
class MediaPill extends StatelessWidget {
  const MediaPill({
    super.key,
    this.icon,
    this.label,
    this.child,
    this.onTap,
    this.tooltip,
  }) : assert(child == null || (icon == null && label == null));

  final IconData? icon;
  final String? label;
  final Widget? child;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.pill);
    final body = ConstrainedBox(
      constraints: BoxConstraints(minHeight: onTap == null ? 36 : 40),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: DefaultTextStyle.merge(
          style: ts.s14.copyWith(color: MediaOverlayColors.content),
          child: IconTheme(
            data: const IconThemeData(
              size: 20,
              color: MediaOverlayColors.content,
            ),
            child:
                child ??
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null)
                      Icon(icon, size: 20, color: MediaOverlayColors.content),
                    if (icon != null && label != null)
                      const SizedBox(width: AppSpacing.sm),
                    if (label != null)
                      Flexible(
                        child: Text(
                          label!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ts.s14.copyWith(
                            color: MediaOverlayColors.content,
                          ),
                        ),
                      ),
                  ],
                ),
          ),
        ),
      ),
    );
    if (onTap == null) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: MediaOverlayColors.background(context),
          borderRadius: radius,
        ),
        child: body,
      );
    }
    Widget button = Semantics(
      button: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Material(
          color: MediaOverlayColors.background(context),
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: onTap, borderRadius: radius, child: body),
        ),
      ),
    );
    if (tooltip != null) {
      button = Tooltip(message: tooltip!, child: button);
    }
    return button;
  }
}

/// Reserve room for the page number before truncating the chapter title.
class ReaderInfoRow extends StatelessWidget {
  const ReaderInfoRow({super.key, this.chapter, this.pages, this.status});

  final String? chapter;
  final String? pages;
  final Widget? status;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: pages == null
          ? MainAxisAlignment.end
          : MainAxisAlignment.spaceBetween,
      children: [
        if (pages != null)
          Flexible(
            flex: 3,
            child: MediaPill(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final number = Text(
                    pages!,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  );
                  final fontSize = MediaQuery.textScalerOf(context).scale(14);
                  if (chapter?.isNotEmpty != true ||
                      constraints.maxWidth <
                          fontSize * pages!.length + AppSpacing.sm) {
                    return FittedBox(fit: BoxFit.scaleDown, child: number);
                  }
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 220),
                          child: Text(
                            chapter!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      number,
                    ],
                  );
                },
              ),
            ),
          ),
        if (status != null) ...[
          if (pages != null) const SizedBox(width: AppSpacing.sm),
          Flexible(
            flex: 2,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: MediaPill(child: status),
            ),
          ),
        ],
      ],
    );
  }
}

/// Round button drawn directly over media.
class MediaRoundButton extends StatelessWidget {
  const MediaRoundButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.size = 56,
    this.iconSize = 24,
    this.light = false,
  });

  final IconData icon;
  final double size;
  final double iconSize;
  final VoidCallback? onPressed;
  final String tooltip;
  final bool light;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon),
      style: IconButton.styleFrom(
        fixedSize: Size.square(size),
        iconSize: iconSize,
        foregroundColor: MediaOverlayColors.content,
        disabledForegroundColor: MediaOverlayColors.content,
        backgroundColor: MediaOverlayColors.background(context, light: light),
        disabledBackgroundColor: MediaOverlayColors.background(
          context,
          light: light,
        ),
        shape: const CircleBorder(),
      ),
    );
  }
}

ButtonStyle _mediaActionStyle({bool primary = false}) => FilledButton.styleFrom(
  backgroundColor: primary ? Colors.white : Colors.white.withValues(alpha: .16),
  foregroundColor: primary ? Colors.black : Colors.white,
  shape: const StadiumBorder(),
  minimumSize: const Size(64, 38),
  padding: const EdgeInsets.symmetric(horizontal: 16),
);

/// Outgoing actions must stop accepting taps as soon as playback changes.
class MediaLoadingTransition extends StatelessWidget {
  const MediaLoadingTransition({super.key, required this.child});
  final Widget? child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: AppDuration.motion(context, AppDuration.overlay),
    layoutBuilder: (current, previous) => Stack(
      fit: StackFit.expand,
      children: [
        for (final old in previous) IgnorePointer(child: old),
        if (current != null) current,
      ],
    ),
    child: child,
  );
}

class MediaLoadingView extends StatelessWidget {
  const MediaLoadingView({super.key, this.label, this.onSearch, this.onNext});
  final String? label;
  final VoidCallback? onSearch;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final spinner = SizedBox.square(
      dimension: 26,
      child: CircularProgressIndicator(
        value: MediaQuery.disableAnimationsOf(context) ? .7 : null,
        strokeWidth: 2.5,
        strokeCap: StrokeCap.round,
        color: MediaOverlayColors.content,
        backgroundColor: Colors.white12,
      ),
    );
    if (label == null) {
      return IgnorePointer(child: Center(child: spinner));
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        const IgnorePointer(child: ColoredBox(color: MediaOverlayColors.dim)),
        Center(
          child: SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                spinner,
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    label!,
                    textAlign: TextAlign.center,
                    style: ts.s16.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (onSearch != null || onNext != null) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    children: [
                      if (onSearch != null)
                        FilledButton.icon(
                          style: _mediaActionStyle(),
                          onPressed: onSearch,
                          icon: const Icon(
                            PhosphorIconsRegular.arrowClockwise,
                            size: 17,
                          ),
                          label: Text('Search again'.tl),
                        ),
                      if (onNext != null)
                        FilledButton(
                          style: _mediaActionStyle(),
                          onPressed: onNext,
                          child: Text('Next source'.tl),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class MediaErrorView extends StatelessWidget {
  const MediaErrorView({
    super.key,
    required this.message,
    this.cause,
    this.title,
    this.retry,
    this.secondaryLabel,
    this.onSecondary,
    this.onBack,
    this.backTooltip,
  }) : assert(onSecondary == null || secondaryLabel != null);

  final String message;
  final Object? cause;
  final String? title;
  final VoidCallback? retry;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final VoidCallback? onBack;
  final String? backTooltip;

  @override
  Widget build(BuildContext context) {
    final error = friendlyError(message, cause: cause);
    return Material(
      color: Colors.black,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 300;
          return Stack(
            children: [
              Center(
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: 56,
                    vertical: compact ? AppSpacing.sm : AppSpacing.lg,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!compact) ...[
                        const Icon(
                          PhosphorIconsRegular.warningCircle,
                          size: 34,
                          color: MediaOverlayColors.contentMuted,
                        ),
                        const SizedBox(height: 12),
                      ],
                      Text(
                        title ?? error.title,
                        textAlign: TextAlign.center,
                        style: ts.s16.copyWith(
                          fontWeight: FontWeight.w600,
                          color: MediaOverlayColors.content,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        error.summary,
                        maxLines: compact ? 2 : 3,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: ts.s14.copyWith(
                          color: MediaOverlayColors.contentMuted,
                        ),
                      ),
                      SizedBox(height: compact ? AppSpacing.sm : AppSpacing.lg),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        alignment: WrapAlignment.center,
                        children: [
                          if (retry != null)
                            FilledButton.icon(
                              style: _mediaActionStyle(primary: true),
                              onPressed: retry,
                              icon: const Icon(
                                PhosphorIconsRegular.arrowClockwise,
                                size: 18,
                              ),
                              label: Text('Retry'.tl),
                            ),
                          if (onSecondary != null)
                            FilledButton(
                              onPressed: onSecondary,
                              style: _mediaActionStyle(),
                              child: Text(secondaryLabel!),
                            ),
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: MediaOverlayColors.contentMuted,
                            ),
                            onPressed: () => showErrorDetails(context, message),
                            child: Text('Details'.tl),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (onBack != null)
                Positioned.fill(
                  child: SafeArea(
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        child: IconButton(
                          tooltip: backTooltip ?? 'Back'.tl,
                          color: MediaOverlayColors.content,
                          icon: const Icon(PhosphorIconsRegular.arrowLeft),
                          onPressed: onBack,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
