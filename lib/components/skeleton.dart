part of 'components.dart';

/// Coordinates a single low-overhead shimmer animation across all descendant
/// [SkeletonBox] placeholders so every block sweeps in exact phase alignment.
class SkeletonScope extends StatefulWidget {
  const SkeletonScope({
    super.key,
    required this.child,
    this.active = true,
    this.period = const Duration(milliseconds: 1500),
  });

  final Widget child;
  final bool active;
  final Duration period;

  static Animation<double>? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_SkeletonScopeInherited>()
        ?.animation;
  }

  @override
  State<SkeletonScope> createState() => _SkeletonScopeState();
}

class _SkeletonScopeState extends State<SkeletonScope>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.period,
  );
  bool _animationsEnabled = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animationsEnabled = !MediaQuery.disableAnimationsOf(context);
    _syncController();
  }

  @override
  void didUpdateWidget(covariant SkeletonScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.period != widget.period) {
      _controller.duration = widget.period;
    }
    if (oldWidget.active != widget.active) {
      _syncController();
    }
  }

  void _syncController() {
    final shouldRun = widget.active && _animationsEnabled;
    if (shouldRun) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else if (_controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller
      ..stop(canceled: true)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final anim = widget.active && _animationsEnabled ? _controller : null;
    return _SkeletonScopeInherited(animation: anim, child: widget.child);
  }
}

class _SkeletonScopeInherited extends InheritedWidget {
  const _SkeletonScopeInherited({
    required this.animation,
    required super.child,
  });

  final Animation<double>? animation;

  @override
  bool updateShouldNotify(covariant _SkeletonScopeInherited oldWidget) =>
      oldWidget.animation != animation;
}

/// Low-contrast rounded placeholder rectangle painted directly on the canvas
/// using screen-space shimmer coordinates so separate cards stay synchronized
/// without `ShaderMask` offscreen layers or per-frame widget rebuilds.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    this.height,
    this.radius,
  });

  final double? width;
  final double? height;
  final double? radius;

  static (Color base, Color highlight) colorsOf(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isDark) {
      return (
        scheme.onSurface.withValues(alpha: 0.08),
        scheme.onSurface.withValues(alpha: 0.16),
      );
    }
    return (
      scheme.onSurface.withValues(alpha: 0.08),
      scheme.onSurface.withValues(alpha: 0.025),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (baseColor, highlightColor) = colorsOf(context);
    final animation = SkeletonScope.maybeOf(context);
    final viewportWidth = math.max(1.0, MediaQuery.sizeOf(context).width);
    final borderRadius = radius ?? AppRadius.xs;
    return ExcludeSemantics(
      child: _SkeletonBoxLeaf(
        width: width,
        height: height,
        radius: borderRadius,
        baseColor: baseColor,
        highlightColor: highlightColor,
        animation: animation,
        viewportWidth: viewportWidth,
      ),
    );
  }
}

class _SkeletonBoxLeaf extends LeafRenderObjectWidget {
  const _SkeletonBoxLeaf({
    this.width,
    this.height,
    required this.radius,
    required this.baseColor,
    required this.highlightColor,
    required this.animation,
    required this.viewportWidth,
  });

  final double? width;
  final double? height;
  final double radius;
  final Color baseColor;
  final Color highlightColor;
  final Animation<double>? animation;
  final double viewportWidth;

  @override
  _RenderSkeletonBox createRenderObject(BuildContext context) {
    return _RenderSkeletonBox(
      preferredWidth: width,
      preferredHeight: height,
      radius: radius,
      baseColor: baseColor,
      highlightColor: highlightColor,
      animation: animation,
      viewportWidth: viewportWidth,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderSkeletonBox renderObject,
  ) {
    renderObject
      ..preferredWidth = width
      ..preferredHeight = height
      ..radius = radius
      ..baseColor = baseColor
      ..highlightColor = highlightColor
      ..animation = animation
      ..viewportWidth = viewportWidth;
  }
}

class _RenderSkeletonBox extends RenderBox {
  _RenderSkeletonBox({
    required double? preferredWidth,
    required double? preferredHeight,
    required double radius,
    required Color baseColor,
    required Color highlightColor,
    required Animation<double>? animation,
    required double viewportWidth,
  }) : _preferredWidth = preferredWidth,
       _preferredHeight = preferredHeight,
       _radius = radius,
       _baseColor = baseColor,
       _highlightColor = highlightColor,
       _animation = animation,
       _viewportWidth = viewportWidth;

  double? _preferredWidth;
  set preferredWidth(double? value) {
    if (_preferredWidth == value) return;
    _preferredWidth = value;
    markNeedsLayout();
  }

  double? _preferredHeight;
  set preferredHeight(double? value) {
    if (_preferredHeight == value) return;
    _preferredHeight = value;
    markNeedsLayout();
  }

  double _radius;
  set radius(double value) {
    if (_radius == value) return;
    _radius = value;
    markNeedsPaint();
  }

  Color _baseColor;
  set baseColor(Color value) {
    if (_baseColor == value) return;
    _baseColor = value;
    markNeedsPaint();
  }

  Color _highlightColor;
  set highlightColor(Color value) {
    if (_highlightColor == value) return;
    _highlightColor = value;
    markNeedsPaint();
  }

  Animation<double>? _animation;
  set animation(Animation<double>? value) {
    if (_animation == value) return;
    if (attached) _animation?.removeListener(markNeedsPaint);
    _animation = value;
    if (attached) _animation?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  double _viewportWidth;
  set viewportWidth(double value) {
    if (_viewportWidth == value) return;
    _viewportWidth = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _animation?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _animation?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final w = _preferredWidth ?? constraints.maxWidth;
    final h = _preferredHeight ?? constraints.maxHeight;
    return constraints.constrain(
      Size(
        w.isFinite ? w : constraints.minWidth,
        h.isFinite ? h : constraints.minHeight,
      ),
    );
  }

  @override
  void performLayout() {
    size = computeDryLayout(constraints);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) return;
    final rect = offset & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(_radius));
    final paint = Paint()..isAntiAlias = true;
    final anim = _animation;
    if (anim == null) {
      paint.color = _baseColor;
      context.canvas.drawRRect(rrect, paint);
      return;
    }

    // Align the sheen position to global X coordinates so all skeleton blocks
    // across separate cards/slivers sweep together seamlessly.
    final globalX = localToGlobal(Offset.zero).dx;
    final vw = _viewportWidth;
    final bandWidth = vw * 0.65;
    final centerX = (-0.35 + 1.7 * anim.value) * vw;
    final localLeft = (centerX - bandWidth / 2) - globalX + offset.dx;
    final localRight = localLeft + bandWidth;
    final gradientRect = Rect.fromLTWH(
      localLeft,
      offset.dy,
      localRight - localLeft,
      size.height,
    );
    paint.shader = LinearGradient(
      begin: const Alignment(-1, -0.2),
      end: const Alignment(1, 0.2),
      colors: [_baseColor, _highlightColor, _baseColor],
      stops: const [0.0, 0.5, 1.0],
    ).createShader(gradientRect);
    context.canvas.drawRRect(rrect, paint);
  }
}

/// Convenience placeholder for a single line of text.
class SkeletonLine extends StatelessWidget {
  const SkeletonLine({
    super.key,
    this.widthFactor = 1.0,
    this.width,
    this.height = 14,
    this.radius,
  });

  final double widthFactor;
  final double? width;
  final double height;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final box = SkeletonBox(
      width: width,
      height: height,
      radius: radius ?? AppRadius.xs,
    );
    if (width != null || widthFactor >= 1.0) return box;
    return Align(
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(widthFactor: widthFactor, child: box),
    );
  }
}

/// Fades content in once when transitioning from [loading] to loaded state,
/// avoiding layout jumps, flicker, and repeated animations on rebuilds.
class SkeletonReveal extends StatefulWidget {
  const SkeletonReveal({
    super.key,
    required this.loading,
    required this.placeholder,
    required this.child,
    this.duration = AppDuration.overlay,
  });

  final bool loading;
  final Widget placeholder;
  final Widget child;
  final Duration duration;

  @override
  State<SkeletonReveal> createState() => _SkeletonRevealState();
}

class _SkeletonRevealState extends State<SkeletonReveal>
    with SingleTickerProviderStateMixin {
  late bool _wasLoading = widget.loading;
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: widget.loading ? 0.0 : 1.0,
  );
  late final Animation<double> _opacity = CurvedAnimation(
    parent: _controller,
    curve: AppCurves.fade,
  );

  @override
  void didUpdateWidget(covariant SkeletonReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.loading && !widget.loading) {
      _wasLoading = true;
      final duration = AppDuration.fade(context, widget.duration);
      if (duration == Duration.zero) {
        _controller.value = 1.0;
      } else {
        _controller.duration = duration;
        _controller.forward(from: 0.0);
      }
    } else if (!oldWidget.loading && widget.loading) {
      _wasLoading = true;
      _controller.value = 0.0;
    }
  }

  @override
  void dispose() {
    _controller
      ..stop(canceled: true)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.loading) {
      return Semantics(
        label: 'Loading'.tl,
        excludeSemantics: true,
        child: widget.placeholder,
      );
    }
    if (!_wasLoading) return widget.child;
    return FadeTransition(opacity: _opacity, child: widget.child);
  }
}

/// Multi-line paragraph skeleton matching [DescriptionBody].
class DescriptionSkeleton extends StatelessWidget {
  const DescriptionSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SkeletonLine(widthFactor: 1.0, height: 14),
        SizedBox(height: 8),
        SkeletonLine(widthFactor: 0.92, height: 14),
        SizedBox(height: 8),
        SkeletonLine(widthFactor: 0.64, height: 14),
      ],
    );
  }
}

/// Key-value information skeleton matching [DetailInformation].
class InformationSkeleton extends StatelessWidget {
  const InformationSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    Widget row(List<double> pillWidths) => Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const SkeletonBox(width: 56, height: 14),
        const SizedBox(width: 16),
        Expanded(
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final w in pillWidths)
                SkeletonBox(width: w, height: 28, radius: AppRadius.sm),
            ],
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        row(const [88, 64]),
        const SizedBox(height: 10),
        row(const [104]),
        const SizedBox(height: 10),
        row(const [72]),
        const SizedBox(height: 10),
        row(const [58, 76, 62, 80]),
      ],
    );
  }
}

/// Episode grid skeleton using the same column math and dimensions as
/// [SliverEpisodeGrid] (48px height, [AppRadius.sm], [AppSpacing.sm] gaps).
class EpisodesSkeleton extends StatelessWidget {
  const EpisodesSkeleton({super.key, this.maxRows = 2});

  final int maxRows;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final layout = _EpisodeGridLayout(
          maxWidth: maxWidth,
          allLabelsShort: false,
          count: 100,
          maxRows: maxRows,
          showAll: false,
        );
        final count = math.min(layout.columns * maxRows, 12);
        return Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (var i = 0; i < count; i++)
              SkeletonBox(
                width: layout.tileWidth,
                height: 48,
                radius: AppRadius.sm,
              ),
          ],
        );
      },
    );
  }
}

/// Source row skeleton matching `_PlaySourceCard`.
class SourceCardSkeleton extends StatelessWidget {
  const SourceCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            SkeletonBox(width: 40, height: 56, radius: AppRadius.sm),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  SkeletonLine(widthFactor: 0.45, height: 15),
                  SizedBox(height: 8),
                  SkeletonLine(widthFactor: 0.72, height: 12),
                ],
              ),
            ),
            const SizedBox(width: 12),
            const SkeletonBox(width: 24, height: 24, radius: AppRadius.pill),
          ],
        ),
      ),
    );
  }
}

/// Expanded source search result tile skeleton matching `resultTile`.
class SourceResultTileSkeleton extends StatelessWidget {
  const SourceResultTileSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          SkeletonBox(width: 40, height: 56, radius: AppRadius.sm),
          const SizedBox(width: 16),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SkeletonLine(widthFactor: 0.75, height: 14),
                SizedBox(height: 8),
                SkeletonLine(widthFactor: 0.42, height: 12),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SkeletonBox(width: 48, height: 22, radius: AppRadius.sm),
        ],
      ),
    );
  }
}
