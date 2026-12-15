part of 'components.dart';

class BlurEffect extends StatelessWidget {
  final Widget child;

  final double blur;

  final BorderRadius? borderRadius;

  const BlurEffect({
    required this.child,
    this.borderRadius,
    this.blur = 15,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final opaque = MediaQuery.highContrastOf(context);
    if (blur <= 0 || opaque) {
      final content = opaque
          ? ColoredBox(color: context.colorScheme.surface, child: child)
          : child;
      return borderRadius == null
          ? content
          : ClipRRect(borderRadius: borderRadius!, child: content);
    }
    return ClipRRect(
      borderRadius: borderRadius ?? BorderRadius.zero,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: blur,
          sigmaY: blur,
          tileMode: TileMode.mirror,
        ),
        child: child,
      ),
    );
  }
}
