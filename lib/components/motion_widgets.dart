part of 'components.dart';

/// Decorative feedback only. Keep taps, tooltips and semantics on the child.
class AppPressable extends StatefulWidget {
  const AppPressable({super.key, required this.child, this.hoverLift = false});
  final Widget child;
  final bool hoverLift;
  @override
  State<AppPressable> createState() => _AppPressableState();
}

class _AppPressableState extends State<AppPressable> {
  bool hover = false;
  PointerDownEvent? down;
  void release(PointerEvent e) {
    if (mounted && down?.pointer == e.pointer) setState(() => down = null);
  }

  @override
  Widget build(BuildContext context) {
    final duration = AppDuration.motion(context, AppDuration.dismiss);
    final active = down != null && AppMotion.press;
    final lift = widget.hoverLift && hover && AppMotion.hover;

    return MouseRegion(
      onEnter: widget.hoverLift ? (_) => setState(() => hover = true) : null,
      onExit: widget.hoverLift ? (_) => setState(() => hover = false) : null,
      child: Listener(
        onPointerDown: (e) {
          if (AppMotion.press && down == null && e.buttons == kPrimaryButton) {
            setState(() => down = e);
          }
        },
        onPointerMove: (e) {
          if (down != null &&
              (e.position - down!.position).distance > kTouchSlop) {
            release(e);
          }
        },
        onPointerCancel: release,
        onPointerUp: release,
        child: AnimatedScale(
          duration: duration,
          curve: AppCurves.panel,
          scale: duration == Duration.zero
              ? 1.0
              : active
              ? (down!.kind == PointerDeviceKind.mouse ? 0.99 : 0.98)
              : lift
              ? 1.012
              : 1,
          child: widget.child,
        ),
      ),
    );
  }
}

class AppAnimatedVisibility extends StatelessWidget {
  const AppAnimatedVisibility({
    super.key,
    required this.visible,
    required this.child,
    this.duration = AppDuration.standard,
  });
  final bool visible;
  final Widget child;
  final Duration duration;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !visible,
    child: ExcludeFocus(
      excluding: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: AppDuration.fade(context, duration),
        curve: AppCurves.fade,
        child: child,
      ),
    ),
  );
}

class AppAnimatedSwitcher extends StatelessWidget {
  const AppAnimatedSwitcher({
    super.key,
    required this.child,
    this.expand = false,
    this.slide = false,
    this.alignment = Alignment.center,
  });
  final Widget? child;
  final bool expand, slide;
  final Alignment alignment;
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: AppDuration.fade(
      context,
      slide ? AppDuration.fast : AppDuration.overlay,
    ),
    reverseDuration: AppDuration.fade(
      context,
      slide ? AppDuration.dismiss : AppDuration.overlay,
    ),
    switchInCurve: slide ? AppCurves.panel : AppCurves.fade,
    switchOutCurve: AppCurves.fade,
    layoutBuilder: (current, previous) => Stack(
      alignment: alignment,
      fit: expand ? StackFit.expand : StackFit.loose,
      children: [
        for (final old in previous)
          IgnorePointer(
            child: ExcludeFocus(child: ExcludeSemantics(child: old)),
          ),
        if (current != null) current,
      ],
    ),
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation,
      child: slide && !MediaQuery.disableAnimationsOf(context)
          ? SlideTransition(
              position: Tween(
                begin: const Offset(0, .25),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            )
          : child,
    ),
    child: child,
  );
}

class AppAnimatedOverlayBar extends StatelessWidget {
  const AppAnimatedOverlayBar({
    super.key,
    required this.visible,
    required this.child,
    this.bottom = false,
    this.height,
  });
  final bool visible, bottom;
  final double? height;
  final Widget child;
  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    top: bottom ? null : 0,
    bottom: bottom ? 0 : null,
    height: height,
    child: IgnorePointer(
      ignoring: !visible,
      child: ExcludeFocus(
        excluding: !visible,
        child: AnimatedSlide(
          duration: AppDuration.motion(context, AppDuration.overlay),
          curve: AppCurves.panel,
          offset: visible ? Offset.zero : Offset(0, bottom ? 1 : -1),
          child: child,
        ),
      ),
    ),
  );
}

class AppAnimatedProgress extends StatelessWidget {
  const AppAnimatedProgress({
    super.key,
    this.value,
    this.borderRadius,
    this.color,
    this.backgroundColor,
    this.minHeight,
    this.chart = false,
  });
  final double? value, minHeight;
  final BorderRadiusGeometry? borderRadius;
  final Color? color, backgroundColor;
  final bool chart;
  @override
  Widget build(BuildContext context) {
    final target = value?.clamp(0.0, 1.0);
    final reduced = MediaQuery.disableAnimationsOf(context);
    Widget bar(double? v) => LinearProgressIndicator(
      value: v,
      color: color,
      backgroundColor: backgroundColor,
      minHeight: minHeight,
      borderRadius: borderRadius,
    );
    if (target == null) return reduced ? AppLoadingView(size: 16) : bar(null);
    if (reduced || chart && !AppMotion.chart(context)) return bar(target);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: chart ? 0 : target, end: target),
      duration: AppDuration.motion(
        context,
        chart ? AppDuration.layout : AppDuration.fast,
      ),
      curve: AppCurves.panel,
      builder: (_, v, _) => bar(v),
    );
  }
}

class AppAnimatedCounter extends StatelessWidget {
  const AppAnimatedCounter(
    this.value, {
    super.key,
    this.style,
    this.format,
    this.chart = false,
  });
  final int value;
  final String Function(int)? format;
  final TextStyle? style;
  final bool chart;
  @override
  Widget build(BuildContext context) {
    String label(int v) => format?.call(v) ?? v.toString();
    return TweenAnimationBuilder<int>(
      tween: IntTween(begin: value, end: value),
      duration: chart && !AppMotion.chart(context)
          ? Duration.zero
          : AppDuration.motion(context, AppDuration.standard),
      curve: AppCurves.panel,
      builder: (_, v, _) =>
          Text(label(v), style: style, semanticsLabel: label(value)),
    );
  }
}

class AppChartAnimation extends StatelessWidget {
  const AppChartAnimation({super.key, required this.builder});
  final Widget Function(BuildContext, double) builder;
  @override
  Widget build(BuildContext context) => !AppMotion.chart(context)
      ? builder(context, 1)
      : TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: AppDuration.motion(context, AppDuration.layout),
          curve: AppCurves.panel,
          builder: (context, value, _) => builder(context, value),
        );
}

class AppImageTransition extends StatelessWidget {
  const AppImageTransition({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: AppDuration.fade(context, AppDuration.fast),
    curve: AppCurves.fade,
    builder: (_, opacity, child) => Opacity(opacity: opacity, child: child),
    child: child,
  );
}

class AppLoadingIndicator extends StatelessWidget {
  const AppLoadingIndicator({
    super.key,
    this.strokeWidth = 2,
    this.value,
    this.color,
  });
  final double strokeWidth;
  final double? value;
  final Color? color;
  @override
  Widget build(BuildContext context) =>
      value == null && MediaQuery.disableAnimationsOf(context)
      ? FittedBox(
          fit: BoxFit.scaleDown,
          child: Icon(
            PhosphorIconsRegular.hourglassHigh,
            color: color,
            semanticLabel: 'Loading'.tl,
          ),
        )
      : CircularProgressIndicator(
          strokeWidth: strokeWidth,
          value: value,
          color: color,
          semanticsLabel: 'Loading'.tl,
        );
}

class AppListTransition extends StatelessWidget {
  const AppListTransition({
    super.key,
    required this.animation,
    required this.child,
  });
  final Animation<double> animation;
  final Widget child;
  static Duration durationOf(BuildContext context) =>
      AppDuration.motion(context, AppDuration.standard);
  @override
  Widget build(BuildContext context) => SizeTransition(
    sizeFactor: animation.drive(CurveTween(curve: AppCurves.panel)),
    child: FadeTransition(opacity: animation, child: child),
  );
}

class AppFilterGroup extends StatelessWidget {
  const AppFilterGroup({
    super.key,
    required this.children,
    this.spacing = 6,
    this.runSpacing = 0,
  });
  final List<Widget> children;
  final double spacing, runSpacing;
  @override
  Widget build(BuildContext context) =>
      Wrap(spacing: spacing, runSpacing: runSpacing, children: children);
}
