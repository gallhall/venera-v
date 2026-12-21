part of 'components.dart';

class AppTaskCard extends StatelessWidget {
  const AppTaskCard({
    super.key,
    required this.title,
    required this.running,
    this.detail,
    this.progress,
    this.action,
    this.onCancel,
  });
  final String title;
  final String? detail;
  final bool running;
  final double? progress;
  final Widget? action;
  final VoidCallback? onCancel;
  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    color: context.colorScheme.surfaceContainerLow,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      side: BorderSide(color: context.colorScheme.outlineVariant),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              if (onCancel != null)
                IconButton(
                  onPressed: onCancel,
                  tooltip: 'Cancel'.tl,
                  icon: const Icon(PhosphorIconsRegular.x, size: 19),
                ),
            ],
          ),
          if (running)
            Padding(
              padding: const EdgeInsets.only(right: 8, bottom: 6),
              child: AppAnimatedProgress(
                value: progress,
                borderRadius: BorderRadius.circular(AppRadius.track),
              ),
            ),
          if (detail?.isNotEmpty == true)
            Text(detail!, style: Theme.of(context).textTheme.bodySmall),
          if (action != null)
            Align(alignment: AlignmentDirectional.centerEnd, child: action),
        ],
      ),
    ),
  );
}
