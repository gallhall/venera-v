part of 'components.dart';

typedef AppLayoutRow = ({String title, String? subtitle, IconData icon});

/// Shared ordering and visibility editor. Each caller owns its storage format.
class AppLayoutEditor extends StatefulWidget {
  const AppLayoutEditor({
    super.key,
    required this.title,
    this.sort,
    this.detail,
    this.missingTitle,
    required this.rows,
    required this.order,
    required this.visible,
    required this.apply,
  });

  final String title;
  final Future<List<String>> Function(
    List<String>,
    bool Function(),
    VoidCallback,
  )?
  sort;
  final Widget? Function(BuildContext, String)? detail;
  final String Function(String)? missingTitle;
  final Map<String, AppLayoutRow> rows;
  final List<String> order;
  final Set<String> visible;
  final void Function(List<String>, Set<String>) apply;

  @override
  State<AppLayoutEditor> createState() => _AppLayoutEditorState();
}

class _AppLayoutEditorState extends State<AppLayoutEditor> {
  late List<String> order = List.of(widget.order);
  late Set<String> visible = Set.of(widget.visible);

  void change(VoidCallback action) {
    setState(action);
    widget.apply(order, visible);
  }

  bool sorting = false;
  int manualRevision = 0;

  Future<void> runSort() async {
    if (sorting) return;
    final revision = manualRevision;
    setState(() => sorting = true);
    try {
      final ids = order
          .where((id) => visible.contains(id) && widget.rows.containsKey(id))
          .toList();
      final sorted = await widget.sort!(ids, () => !mounted, () {
        if (mounted) setState(() {});
      });
      if (!mounted || revision != manualRevision) return;
      // Allow changes during a test. Leave hidden and newly enabled rows in place.
      final active = sorted.where(visible.contains).toList();
      if (active.isEmpty) return;
      final targets = active.toSet();
      final iterator = active.iterator;
      change(() {
        for (int i = 0; i < order.length; i++) {
          if (targets.contains(order[i]) && iterator.moveNext()) {
            order[i] = iterator.current;
          }
        }
      });
    } finally {
      if (mounted) setState(() => sorting = false);
    }
  }

  void reset() {
    showConfirmDialog(
      context: context,
      title: 'Restore defaults'.tl,
      content: 'Show all available sections in their original order?'.tl,
      onConfirm: () {
        manualRevision++;
        if (!mounted) return;
        change(() {
          order = widget.rows.keys.toList();
          visible = order.toSet();
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final invalid = order.where((key) => !widget.rows.containsKey(key)).toSet();
    final colors = context.colorScheme;
    return SubPage(
      title: widget.title,
      actions: [
        if (widget.sort != null)
          AppSpeedTestButton(
            busy: sorting,
            onPressed: visible.any(widget.rows.containsKey) ? runSort : null,
            showLabel:
                MediaQuery.sizeOf(context).width >=
                    MediaQuery.textScalerOf(context).scale(400) &&
                MediaQuery.textScalerOf(context).scale(14) <= 17,
          ),
        IconButton(
          tooltip: 'Restore defaults'.tl,
          onPressed: sorting ? null : reset,
          icon: const Icon(PhosphorIconsRegular.arrowCounterClockwise),
        ),
      ],
      body: AppReorderRegion(
        builder: (drag) => ReorderableListView.builder(
          onReorderStart: (index) {
            manualRevision++;
            drag.start(index);
          },
          onReorderEnd: drag.end,
          proxyDecorator: drag.proxy,
          padding: EdgeInsets.only(bottom: context.padding.bottom + 16),
          buildDefaultDragHandles: false,
          header: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Drag the handles to reorder. Changes are saved automatically.'
                      .tl,
                  style: ts.s14.copyWith(color: colors.onSurfaceVariant),
                ),
                if (invalid.isNotEmpty)
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: colors.error),
                    onPressed: () => change(() {
                      order.removeWhere(invalid.contains);
                      visible.removeAll(invalid);
                    }),
                    icon: const Icon(PhosphorIconsRegular.trash),
                    label: Text(
                      'Remove unavailable pages (@count)'.tlParams({
                        'count': invalid.length,
                      }),
                    ),
                  ),
              ],
            ),
          ),
          itemCount: order.length,
          onReorder: (from, to) => change(() {
            manualRevision++;
            final key = order.removeAt(from);
            order.insert(to > from ? to - 1 : to, key);
          }),
          itemBuilder: (context, index) {
            final id = order[index];
            final row = widget.rows[id];
            final enabled = row != null && visible.contains(id);
            final detail = row == null
                ? null
                : widget.detail?.call(context, id);
            void toggle() => change(() {
              if (!visible.remove(id)) visible.add(id);
            });
            return drag.item(
              index,
              Material(
                key: ValueKey(id),
                color: Colors.transparent,
                child: ListTile(
                  contentPadding: const EdgeInsetsDirectional.only(
                    start: 16,
                    end: 4,
                  ),
                  leading: Icon(
                    row?.icon ?? PhosphorIconsRegular.warningCircle,
                    color: enabled ? colors.primary : colors.outline,
                  ),
                  title: Text(
                    row?.title ?? widget.missingTitle?.call(id) ?? id,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle:
                      detail ??
                      (row?.subtitle == null && row != null
                          ? null
                          : Text(
                              row?.subtitle ?? 'Unavailable'.tl,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            )),
                  onTap: row == null ? null : toggle,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (row != null)
                        Switch(value: enabled, onChanged: (_) => toggle())
                      else
                        IconButton(
                          tooltip: 'Delete'.tl,
                          onPressed: () => change(() {
                            order.remove(id);
                            visible.remove(id);
                          }),
                          color: Theme.of(context).colorScheme.error,
                          icon: const Icon(PhosphorIconsRegular.trash),
                        ),
                      AppReorderHandle(index: index),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class AppSpeedTestButton extends StatelessWidget {
  const AppSpeedTestButton({
    super.key,
    required this.busy,
    required this.onPressed,
    this.showLabel = false,
  });

  final bool busy, showLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final label = 'Speed test & sort'.tl;
    final icon = busy
        ? const SizedBox.square(dimension: 18, child: AppLoadingIndicator())
        : const Icon(PhosphorIconsRegular.gauge);
    final action = busy ? null : onPressed;
    return showLabel
        ? TextButton.icon(onPressed: action, icon: icon, label: Text(label))
        : IconButton(tooltip: label, icon: icon, onPressed: action);
  }
}
