part of 'components.dart';

class _PickerPlacement extends SingleChildLayoutDelegate {
  const _PickerPlacement(this.anchor);
  final Rect anchor;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final height = constraints.maxHeight;
    final available = math.max(height - anchor.bottom, anchor.top);
    return BoxConstraints(
      minWidth: 320,
      maxWidth: 380,
      maxHeight: math.min(height - 24, math.max(240, available - 18)),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final below = anchor.bottom + 6;
    final top = below + childSize.height <= size.height - 12
        ? below
        : anchor.top - childSize.height - 6;
    return Offset(
      (anchor.right - childSize.width).clamp(
        12.0,
        size.width - childSize.width - 12,
      ),
      top.clamp(12.0, size.height - childSize.height - 12),
    );
  }

  @override
  bool shouldRelayout(_PickerPlacement oldDelegate) =>
      anchor != oldDelegate.anchor;
}

double _labelWidth(BuildContext context, Iterable<String> labels) {
  final painter = TextPainter(
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  );
  final style = DefaultTextStyle.of(
    context,
  ).style.merge(ts.s14).copyWith(fontWeight: FontWeight.w600);
  var width = 0.0;
  for (final label in labels) {
    painter.text = TextSpan(text: label, style: style);
    painter.layout();
    width = math.max(width, painter.width);
  }
  painter.dispose();
  return width;
}

class _SettingSegments<T> extends StatelessWidget {
  const _SettingSegments({required this.tile});
  final InlineSelectTile<T> tile;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final count = tile.options.length;
    final index = tile.options.keys.toList().indexWhere(
      (key) => key == tile.selected,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(title: tile.title),
        Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: colors.onSurface.withValues(alpha: .06),
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: AnimatedAlign(
                  duration: AppDuration.motion(context, AppDuration.fast),
                  curve: Curves.easeOutCubic,
                  alignment: AlignmentDirectional(
                    2 * index / (count - 1) - 1,
                    0,
                  ),
                  child: FractionallySizedBox(
                    widthFactor: 1 / count,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.brightness == Brightness.dark
                            ? colors.surfaceContainerHighest
                            : colors.surfaceContainerLowest,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        boxShadow: [
                          BoxShadow(
                            color: colors.shadow.withValues(alpha: .09),
                            blurRadius: 5,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final entry in tile.options.entries)
                    Expanded(
                      child: Semantics(
                        selected: tile.selected == entry.key,
                        inMutuallyExclusiveGroup: true,
                        child: TextButton(
                          style: TextButton.styleFrom(
                            // The sliding indicator is the only selection surface.
                            overlayColor: Colors.transparent,
                            splashFactory: NoSplash.splashFactory,
                            foregroundColor: tile.selected == entry.key
                                ? colors.primary
                                : colors.onSurfaceVariant,
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                            ),
                          ),
                          onPressed: () {
                            if (tile.selected != entry.key) {
                              tile.onChanged(entry.key);
                            }
                          },
                          child: Text(
                            entry.value,
                            style: ts.s14.copyWith(
                              fontWeight: tile.selected == entry.key
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
