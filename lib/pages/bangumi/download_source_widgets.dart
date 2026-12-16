import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/bangumi/bangumi.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/utils/translations.dart';

class DownloadModeMenu extends StatelessWidget {
  const DownloadModeMenu({
    super.key,
    required this.online,
    required this.onChanged,
  });

  final bool online;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final labels = {false: 'BT resources'.tl, true: 'Online'.tl};
    const radius = BorderRadius.all(Radius.circular(AppRadius.md));
    final menuWidth = (88 + MediaQuery.textScalerOf(context).scale(80)).clamp(
      144.0,
      280.0,
    );
    return MenuAnchor(
      consumeOutsideTap: true,
      alignmentOffset: Offset(-menuWidth, AppSpacing.xs),
      style: MenuStyle(
        alignment: AlignmentDirectional.bottomEnd,
        elevation: const WidgetStatePropertyAll(0),
        backgroundColor: WidgetStatePropertyAll(colors.surfaceContainer),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(color: colors.outlineVariant),
          ),
        ),
      ),
      menuChildren: [
        for (final item in labels.entries)
          SizedBox(
            width: menuWidth,
            child: Semantics(
              selected: item.key == online,
              child: MenuItemButton(
                autofocus: item.key == online,
                onPressed: () {
                  if (item.key != online) onChanged?.call(item.key);
                },
                trailingIcon: item.key == online
                    ? Icon(PhosphorIconsRegular.check, size: 20, color: colors.primary)
                    : const SizedBox(width: 20),
                child: Text(item.value),
              ),
            ),
          ),
      ],
      builder: (context, controller, child) {
        final open = controller.isOpen;
        return Semantics(
          expanded: open,
          label: 'Data sources'.tl,
          child: FilledButton.tonal(
            style: FilledButton.styleFrom(
              elevation: 0,
              shadowColor: Colors.transparent,
              backgroundColor: colors.surfaceContainerHigh,
              foregroundColor: colors.onSurface,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              minimumSize: const Size(0, 36),
              tapTargetSize: MaterialTapTargetSize.padded,
              shape: const RoundedRectangleBorder(borderRadius: radius),
            ),
            onPressed: onChanged == null
                ? null
                : () {
                    if (open) {
                      controller.close();
                    } else {
                      controller.open();
                    }
                  },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.32,
                  ),
                  child: Text(
                    labels[online]!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                AnimatedRotation(
                  turns: open ? 0.5 : 0,
                  duration: AppDuration.motion(context, AppDuration.fast),
                  curve: AppCurves.expand,
                  child: const Icon(PhosphorIconsRegular.caretDown, size: 18),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class OnlineDownloadResults extends StatelessWidget {
  const OnlineDownloadResults({
    super.key,
    required this.candidates,
    required this.playbackSource,
    required this.detailErrors,
    required this.errors,
    required this.onPick,
    required this.settled,
  });

  final List<Comic> candidates;
  final BangumiSourceChoice? playbackSource;
  final Map<BangumiSourceChoice, String> detailErrors;
  final List<({String source, String message, VoidCallback onRetry})> errors;
  final ValueChanged<Comic> onPick;
  final bool settled;

  @override
  Widget build(BuildContext context) {
    final available = <Widget>[];
    final failed = <Widget>[];
    for (final candidate in candidates) {
      final key = (sourceKey: candidate.sourceKey, id: candidate.id);
      final source = ComicSource.find(key.sourceKey)?.name ?? key.sourceKey;
      final error = detailErrors[key];
      if (error != null) {
        failed.add(
          DownloadSourceError(
            source: source,
            message: '${candidate.title}\n$error',
            onRetry: () => onPick(candidate),
          ),
        );
        continue;
      }
      final playing = key == playbackSource;
      final card = AppCard(
        key: ValueKey(key),
        highlighted: playing,
        onTap: () => onPick(candidate),
        child: ListTile(
          title: Text(
            candidate.title,
            style: ts.s14.copyWith(fontWeight: FontWeight.w600),
          ),
          subtitle: Wrap(
            spacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(source),
              if (playing) AppBadge('Playing'.tl, highlighted: true),
            ],
          ),
          trailing: const Icon(PhosphorIconsRegular.caretRight, size: 20),
        ),
      );
      if (playing) {
        available.insert(0, card);
      } else {
        available.add(card);
      }
    }
    return ListView(
      children: [
        ...available,
        ...failed,
        for (final error in errors)
          DownloadSourceError(
            source: error.source,
            message: error.message,
            onRetry: error.onRetry,
          ),
        if (settled && candidates.isEmpty && errors.isEmpty)
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Text('No resources found'.tl, style: ts.s14),
          ),
      ],
    );
  }
}

class DownloadSourceError extends StatelessWidget {
  const DownloadSourceError({
    super.key,
    required this.source,
    required this.message,
    required this.onRetry,
  });

  final String source;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final prefix = '$source: ';
    return ListTile(
      contentPadding: const EdgeInsetsDirectional.only(
        start: AppSpacing.gutter + AppSpacing.lg,
        end: AppSpacing.xl,
      ),
      title: Text(source, style: ts.s14),
      subtitle: Text(
        message.startsWith(prefix) ? message.substring(prefix.length) : message,
        style: ts.s12.copyWith(color: context.colorScheme.onSurfaceVariant),
      ),
      trailing: IconButton(
        icon: const Icon(PhosphorIconsRegular.arrowClockwise),
        tooltip: 'Retry'.tl,
        onPressed: onRetry,
      ),
    );
  }
}
