part of 'components.dart';

class AnimatedImage extends StatefulWidget {
  /// show animation when loading is complete.
  AnimatedImage({
    required ImageProvider image,
    super.key,
    double scale = 1.0,
    this.semanticLabel,
    this.excludeFromSemantics = false,
    this.width,
    this.height,
    this.color,
    this.opacity,
    this.colorBlendMode,
    this.fit,
    this.alignment = Alignment.center,
    this.repeat = ImageRepeat.noRepeat,
    this.centerSlice,
    this.matchTextDirection = false,
    this.gaplessPlayback = false,
    this.filterQuality = FilterQuality.medium,
    this.isAntiAlias = false,
    this.part,
    this.onError,
    Map<String, String>? headers,
    int? cacheWidth,
    int? cacheHeight,
  }) : image = ResizeImage.resizeIfNeeded(cacheWidth, cacheHeight, image),
       assert(cacheWidth == null || cacheWidth > 0),
       assert(cacheHeight == null || cacheHeight > 0);

  final ImageProvider image;

  final String? semanticLabel;

  final bool excludeFromSemantics;

  final double? width;

  final double? height;

  final bool gaplessPlayback;

  final bool matchTextDirection;

  final Rect? centerSlice;

  final ImageRepeat repeat;

  final AlignmentGeometry alignment;

  final BoxFit? fit;

  final BlendMode? colorBlendMode;

  final FilterQuality filterQuality;

  final Animation<double>? opacity;

  final Color? color;

  final bool isAntiAlias;

  final ImagePart? part;

  final Function? onError;

  static void clear() => _AnimatedImageState.clear();

  @override
  State<AnimatedImage> createState() => _AnimatedImageState();
}

class _AnimatedImageState extends State<AnimatedImage>
    with WidgetsBindingObserver {
  late final _frames = AppImageFrames(
    changed: () {
      if (mounted) setState(() {});
    },
    onFirstFrame: (sync) =>
        _fadeFirstFrame = !_reducedMotion && !sync && _imageInfo == null,
    onError: (error, stack) => widget.onError?.call(error, stack),
  );
  ImageStream? get _imageStream => _frames.stream;
  ImageInfo? get _imageInfo => _frames.info;

  late bool _invertColors;

  bool _fadeFirstFrame = false;
  bool _reducedMotion = false;
  late DisposableBuildContext<State<AnimatedImage>> _scrollAwareContext;

  static final Map<int, Size> _cache = {};

  static clear() => _cache.clear();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scrollAwareContext = DisposableBuildContext<State<AnimatedImage>>(this);
  }

  @override
  void dispose() {
    assert(_imageStream != null);
    WidgetsBinding.instance.removeObserver(this);
    _frames.dispose();
    _scrollAwareContext.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (_reducedMotion) _fadeFirstFrame = false;
    _updateInvertColors();
    _resolveImage();

    if (TickerMode.valuesOf(context).enabled) {
      _frames.listen();
    } else {
      _frames.pause(keepStreamAlive: true);
    }

    super.didChangeDependencies();
  }

  @override
  void didUpdateWidget(AnimatedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.image != oldWidget.image) {
      _resolveImage();
    }
  }

  @override
  void didChangeAccessibilityFeatures() {
    super.didChangeAccessibilityFeatures();
    setState(() {
      _updateInvertColors();
    });
  }

  @override
  void reassemble() {
    _resolveImage(); // in case the image cache was flushed
    super.reassemble();
  }

  void _updateInvertColors() {
    _invertColors =
        MediaQuery.maybeInvertColorsOf(context) ??
        SemanticsBinding.instance.accessibilityFeatures.invertColors;
  }

  void _resolveImage() {
    final ScrollAwareImageProvider provider = ScrollAwareImageProvider<Object>(
      context: _scrollAwareContext,
      imageProvider: widget.image,
    );
    final ImageStream newStream = provider.resolve(
      createLocalImageConfiguration(
        context,
        size: widget.width != null && widget.height != null
            ? Size(widget.width!, widget.height!)
            : null,
      ),
    );
    _updateSourceStream(newStream);
  }

  void _updateSourceStream(ImageStream newStream) {
    _frames.change(newStream, gapless: widget.gaplessPlayback);
  }

  @override
  Widget build(BuildContext context) {
    Widget result;

    if (_imageInfo != null) {
      if (widget.part != null) {
        result = CustomPaint(
          isComplex: true,
          painter: ImagePainter(
            image: _imageInfo!.image,
            part: widget.part!,
            fit: widget.fit ?? BoxFit.cover,
          ),
          child: SizedBox(width: widget.width, height: widget.height),
        );
      } else {
        result = RawImage(
          image: _imageInfo?.image,
          width: widget.width,
          height: widget.height,
          debugImageLabel: _imageInfo?.debugLabel,
          scale: _imageInfo?.scale ?? 1.0,
          color: widget.color,
          opacity: widget.opacity,
          colorBlendMode: widget.colorBlendMode,
          fit: BoxFit.cover,
          alignment: widget.alignment,
          repeat: widget.repeat,
          centerSlice: widget.centerSlice,
          matchTextDirection: widget.matchTextDirection,
          invertColors: _invertColors,
          isAntiAlias: widget.isAntiAlias,
          filterQuality: widget.filterQuality,
        );
      }
    } else if (_frames.error != null) {
      result = const Center(child: Icon(PhosphorIconsRegular.warningCircle));

      if (!widget.excludeFromSemantics) {
        result = Semantics(
          container: widget.semanticLabel != null,
          image: true,
          label: widget.semanticLabel ?? '',
          child: result,
        );
      }
    } else {
      result = const Center();
    }

    // Never hold on to the previous image while its ImageInfo is disposed.
    // Only fade the first asynchronous frame, not cache hits or GIF frames.
    if (!_fadeFirstFrame) return result;
    return AppImageTransition(child: result);
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder description) {
    super.debugFillProperties(description);
    description.add(DiagnosticsProperty<ImageStream>('stream', _imageStream));
    description.add(DiagnosticsProperty<ImageInfo>('pixels', _imageInfo));
    description.add(
      DiagnosticsProperty<ImageChunkEvent>('loadingProgress', _frames.progress),
    );
    description.add(DiagnosticsProperty<int>('frameNumber', _frames.frame));
    description.add(
      DiagnosticsProperty<bool>('wasSynchronouslyLoaded', _frames.synchronous),
    );
  }
}

class ImagePart {
  final double? x1;
  final double? y1;
  final double? x2;
  final double? y2;

  const ImagePart({this.x1, this.y1, this.x2, this.y2});
}

class ImagePainter extends CustomPainter {
  final ui.Image image;

  final ImagePart part;

  final BoxFit fit;

  /// Render a part of the image.
  const ImagePainter({
    required this.image,
    this.part = const ImagePart(),
    this.fit = BoxFit.cover,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final Rect src = Rect.fromPoints(
      Offset(part.x1 ?? 0, part.y1 ?? 0),
      Offset(
        part.x2 ?? image.width.toDouble(),
        part.y2 ?? image.height.toDouble(),
      ),
    );
    var fitted = applyBoxFit(
      fit,
      Size(src.width, src.height),
      size,
    ).destination;
    var dst = Alignment.center.inscribe(fitted, Offset.zero & size);
    canvas.drawImageRect(image, src, dst, Paint());
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return oldDelegate is! ImagePainter ||
        oldDelegate.image != image ||
        oldDelegate.part.x1 != part.x1 ||
        oldDelegate.part.y1 != part.y1 ||
        oldDelegate.part.x2 != part.x2 ||
        oldDelegate.part.y2 != part.y2;
  }
}
