part of 'comic_page.dart';

class _CoverViewer extends StatefulWidget {
  const _CoverViewer({
    required this.imageProvider,
    required this.title,
    required this.heroTag,
  });

  final ImageProvider imageProvider;
  final String title;
  final String heroTag;

  @override
  State<_CoverViewer> createState() => _CoverViewerState();
}

class _CoverViewerState extends State<_CoverViewer> {
  bool isAppBarShow = true;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      child: Scaffold(
        backgroundColor: context.colorScheme.surface,
        body: Stack(
          children: [
            Positioned.fill(
              child: PhotoView(
                imageProvider: widget.imageProvider,
                minScale: PhotoViewComputedScale.contained * 1.0,
                maxScale: PhotoViewComputedScale.covered * 3.0,
                backgroundDecoration: BoxDecoration(
                  color: context.colorScheme.surface,
                ),
                loadingBuilder: (context, event) => Center(
                  child: SizedBox(
                    width: 24.0,
                    height: 24.0,
                    child: CircularProgressIndicator(
                      value: event == null || event.expectedTotalBytes == null
                          ? null
                          : event.cumulativeBytesLoaded /
                                event.expectedTotalBytes!,
                    ),
                  ),
                ),
                onTapUp: (context, details, controllerValue) {
                  setState(() {
                    isAppBarShow = !isAppBarShow;
                  });
                },
                heroAttributes: PhotoViewHeroAttributes(tag: widget.heroTag),
              ),
            ),
            AppAnimatedOverlayBar(visible: isAppBarShow, child: _buildAppBar()),
          ],
        ),
      ),
    );
  }

  Widget _buildAppBar() {
    return Material(
      color: context.colorScheme.surface.toOpacity(0.72),
      child: BlurEffect(
        child:
            Container(
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: context.colorScheme.outlineVariant,
                        width: 0.5,
                      ),
                    ),
                  ),
                  height: 52,
                  child: Row(
                    children: [
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'Close'.tl,
                        icon: const Icon(PhosphorIconsRegular.x),
                        onPressed: () {
                          Navigator.of(context).pop();
                        },
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          widget.title,
                          style: ts.s18,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Save Image'.tl,
                        icon: const Icon(PhosphorIconsRegular.download),
                        onPressed: _saveCover,
                      ),
                      const SizedBox(width: 8),
                    ],
                  ),
                )
                .paddingTop(context.padding.top)
                .paddingLeft(context.padding.left)
                .paddingRight(context.padding.right),
      ),
    );
  }

  void _saveCover() async {
    try {
      final data = await _coverPng(widget.imageProvider);
      final fileType = detectFileType(data);
      await saveFile(
        filename: "cover_${widget.title}${fileType.ext}",
        data: data,
      );
    } catch (e) {
      if (mounted) {
        context.showMessage(message: "Error".tl);
      }
    }
  }
}

Future<Uint8List> _coverPng(ImageProvider provider) async {
  final stream = provider.resolve(const ImageConfiguration());
  final first = Completer<ImageInfo>();
  final listener = ImageStreamListener(
    (info, _) {
      if (first.isCompleted) {
        info.dispose();
      } else {
        first.complete(info);
      }
    },
    onError: (Object error, StackTrace? stack) {
      if (!first.isCompleted) first.completeError(error, stack);
    },
  );
  ImageInfo? frame;
  try {
    stream.addListener(listener);
    frame = await first.future.timeout(const Duration(seconds: 30));
    final data = await frame.image.toByteData(format: ImageByteFormat.png);
    if (data == null) throw StateError('Cannot encode cover');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } finally {
    stream.removeListener(listener);
    frame?.dispose();
  }
}
