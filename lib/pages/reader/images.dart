part of 'reader.dart';

class _ReaderImages extends StatefulWidget {
  const _ReaderImages({super.key});

  @override
  State<_ReaderImages> createState() => _ReaderImagesState();
}

class _ReaderImagesState extends State<_ReaderImages> {
  String? error;

  bool inProgress = false;

  late _ReaderState reader;

  @override
  void initState() {
    reader = context.reader;
    reader.isLoading = true;
    super.initState();
  }

  @override
  void dispose() {
    super.dispose();
    ImageDownloader.cancelAllLoadingImages();
  }

  /// Handle jumping to last page when _jumpToLastPageOnLoad is true
  void _handleJumpToLastPage() {
    if (reader._jumpToLastPageOnLoad) {
      reader._page = reader.maxPage;
      reader._jumpToLastPageOnLoad = false;
    }
  }

  void load() async {
    if (inProgress) {
      return;
    }
    inProgress = true;
    try {
      final images = await reader.loadChapterImages(reader.chapter);
      if (!mounted) {
        return;
      }
      if (images.isEmpty) {
        setState(() {
          error = "Empty chapter".tl;
          reader.images = null;
          reader.isLoading = false;
          inProgress = false;
        });
        context.readerScaffold.update();
        return;
      }
      setState(() {
        reader.images = images;
        reader.isLoading = false;
        inProgress = false;
        _handleJumpToLastPage();
      });
      Future.microtask(reader.updateHistory);
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        error = e.toString();
        reader.isLoading = false;
        inProgress = false;
      });
    }
    context.readerScaffold.update();
  }

  @override
  Widget build(BuildContext context) {
    if (reader.isLoading) {
      load();
      return const AppLoadingView();
    } else if (error != null) {
      return GestureDetector(
        onTap: () {
          context.readerScaffold.openOrClose();
        },
        child: SizedBox.expand(
          child: AppErrorView(
            withAppbar: true,
            message: error!,
            retry: () {
              setState(() {
                reader.isLoading = true;
                error = null;
              });
            },
          ),
        ),
      );
    } else {
      if (reader.mode.isGallery) {
        var showComments = reader.settings.showChapterComments == true;
        var showCommentsAtEnd =
            reader.settings.showChapterCommentsAtEnd == true;
        return _GalleryMode(
          key: Key(
            '${reader.mode.key}_${reader.imagesPerPage}_${showComments}_$showCommentsAtEnd',
          ),
        );
      } else {
        return _ContinuousMode(
          key: ValueKey('${reader.mode.key}_${reader.seamlessChapters}'),
        );
      }
    }
  }
}

class _GalleryMode extends StatefulWidget {
  const _GalleryMode({super.key});

  @override
  State<_GalleryMode> createState() => _GalleryModeState();
}

class _GalleryModeState extends State<_GalleryMode>
    implements _ImageViewController {
  late PageController controller;

  int get preCacheCount => reader.settings.preloadImageCount;

  var photoViewControllers = <int, PhotoViewController>{};

  late _ReaderState reader;

  bool get showChapterCommentsAtEnd {
    if (reader.mode != ReaderMode.galleryLeftToRight &&
        reader.mode != ReaderMode.galleryRightToLeft) {
      return false;
    }
    if (reader.widget.chapters == null) return false;
    var source = ComicSource.find(reader.type.sourceKey);
    if (source?.chapterCommentsLoader == null) return false;
    return reader.settings.showChapterComments == true &&
        reader.settings.showChapterCommentsAtEnd == true;
  }

  int get totalImagePages {
    return !reader.showSingleImageOnFirstPage()
        ? (reader.images!.length / reader.imagesPerPage).ceil()
        : 1 + ((reader.images!.length - 1) / reader.imagesPerPage).ceil();
  }

  int get totalPages => reader.totalPages;

  bool isChapterCommentsPage(int pageIndex) {
    return showChapterCommentsAtEnd && pageIndex == totalImagePages + 1;
  }

  var imageStates = <State<ComicImage>>{};

  bool isLongPressing = false;

  int fingers = 0;

  @override
  void initState() {
    reader = context.reader;
    controller = PageController(initialPage: reader.page);
    reader._imageViewController = this;
    Future.microtask(() {
      context.readerScaffold.setFloatingButton(0);
    });
    super.initState();
  }

  /// Get the range of images for the given page. [page] is 1-based.
  (int start, int end) getPageImagesRange(int page) {
    var imagesPerPage = reader.imagesPerPage;
    if (reader.showSingleImageOnFirstPage()) {
      if (page == 1) {
        return (0, 1);
      } else {
        int startIndex = (page - 2) * imagesPerPage + 1;
        int endIndex = math.min(
          startIndex + imagesPerPage,
          reader.images!.length,
        );
        return (startIndex, endIndex);
      }
    } else {
      int startIndex = (page - 1) * imagesPerPage;
      int endIndex = math.min(
        startIndex + imagesPerPage,
        reader.images!.length,
      );
      return (startIndex, endIndex);
    }
  }

  /// Get the image indices for current page. Returns null if no images.
  /// Returns a single index if only one image, or a range if multiple images.
  (int, int)? getCurrentPageImageRange() {
    if (reader.images == null || reader.images!.isEmpty) {
      return null;
    }
    var (startIndex, endIndex) = getPageImagesRange(reader.page);
    return (startIndex, endIndex);
  }

  void cache(int startPage) {
    for (int i = startPage - 1; i <= startPage + preCacheCount; i++) {
      if (i == startPage ||
          i <= 0 ||
          i > totalPages ||
          isChapterCommentsPage(i)) {
        continue;
      }
      _cachePage(i, i == startPage + 1 || i == startPage - 1);
    }
  }

  void _cachePage(int page, bool shouldPreCache) {
    if (isChapterCommentsPage(page)) return;
    var (startIndex, endIndex) = getPageImagesRange(page);
    for (int i = startIndex; i < endIndex; i++) {
      shouldPreCache
          ? _precacheImage(i + 1, context)
          : _preDownloadImage(i + 1, context);
    }
  }

  Widget _buildChapterCommentsPage() {
    var source = ComicSource.find(reader.type.sourceKey);
    var chapters = reader.widget.chapters;
    if (source == null || chapters == null) {
      return const SizedBox();
    }
    var chapterIndex = reader.chapter - 1;
    return CommentsView(
      embedded: true,
      target: CommentTarget.chapter(
        comicId: reader.cid,
        epId: chapters.ids.elementAt(chapterIndex),
        source: source,
        title: reader.widget.name,
        chapterTitle: chapters.titles.elementAt(chapterIndex),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gallery = Listener(
      onPointerDown: (event) {
        fingers++;
      },
      onPointerUp: (event) {
        fingers--;
      },
      onPointerCancel: (event) {
        fingers--;
      },
      onPointerMove: (event) {
        if (isLongPressing) {
          var controller = photoViewControllers[reader.page]!;
          Offset value = event.delta;
          if (isLongPressing) {
            controller.updateMultiple(position: controller.position + value);
          }
        }
      },
      child: PhotoViewGallery.builder(
        backgroundDecoration: BoxDecoration(color: context.colorScheme.surface),
        reverse: reader.mode == ReaderMode.galleryRightToLeft,
        scrollDirection: reader.mode == ReaderMode.galleryTopToBottom
            ? Axis.vertical
            : Axis.horizontal,
        itemCount: totalPages + 2,
        builder: (BuildContext context, int index) {
          if (index == 0 || index == totalPages + 1) {
            return PhotoViewGalleryPageOptions.customChild(
              child: const SizedBox(),
            );
          } else if (isChapterCommentsPage(index)) {
            return PhotoViewGalleryPageOptions.customChild(
              child: _buildChapterCommentsPage(),
            );
          } else {
            var (startIndex, endIndex) = getPageImagesRange(index);
            List<String> pageImages = reader.images!.sublist(
              startIndex,
              endIndex,
            );

            cache(index);

            photoViewControllers[index] ??= PhotoViewController();

            if (reader.imagesPerPage == 1 || pageImages.length == 1) {
              return PhotoViewGalleryPageOptions(
                filterQuality: FilterQuality.medium,
                controller: photoViewControllers[index],
                imageProvider: _createImageProviderFromKey(
                  pageImages[0],
                  context,
                  startIndex + 1,
                ),
                fit: BoxFit.contain,
                errorBuilder: (_, error, s, retry) {
                  return AppErrorView(
                    message: error.toString(),
                    cause: error,
                    retry: retry,
                    withAppbar: true,
                  );
                },
              );
            }

            final viewportSize = MediaQuery.of(context).size;
            return PhotoViewGalleryPageOptions.customChild(
              childSize: viewportSize,
              controller: photoViewControllers[index],
              minScale: PhotoViewComputedScale.contained * 1.0,
              maxScale: PhotoViewComputedScale.covered * 10.0,
              child: buildPageImages(pageImages, startIndex),
            );
          }
        },
        pageController: controller,
        loadingBuilder: (context, event) {
          return PhotoView.customChild(
            childSize: MediaQuery.of(context).size,
            initialScale: PhotoViewComputedScale.contained,
            minScale: PhotoViewComputedScale.contained * 1.0,
            maxScale: PhotoViewComputedScale.covered * 10.0,
            backgroundDecoration: BoxDecoration(
              color: context.colorScheme.surface,
            ),
            child: Center(
              child: SizedBox(
                width: 20.0,
                height: 20.0,
                child: CircularProgressIndicator(
                  backgroundColor: context.colorScheme.surfaceContainerHigh,
                  value: event == null || event.expectedTotalBytes == null
                      ? null
                      : event.cumulativeBytesLoaded / event.expectedTotalBytes!,
                ),
              ),
            ),
          );
        },
        onPageChanged: (i) {
          if (i == 0) {
            if (reader.isFirstChapterOfGroup ||
                !reader.toPrevChapter(toLastPage: true)) {
              controller.jumpToPage(1);
            }
          } else if (i == totalPages + 1) {
            if (reader.isLastChapterOfGroup || !reader.toNextChapter()) {
              controller.jumpToPage(totalPages);
            }
          } else {
            reader.setPage(i);
            context.readerScaffold.update();
            // Auto close toolbar when entering chapter comments page
            if (isChapterCommentsPage(i) && context.readerScaffold.isOpen) {
              context.readerScaffold.openOrClose();
            }
          }
          // Remove other pages' controllers to reset their state.
          var keys = photoViewControllers.keys.toList();
          for (var key in keys) {
            if (key != i) {
              photoViewControllers.remove(key);
            }
          }
        },
      ),
    );
    if (!App.isDesktop) return gallery;
    return DesktopGalleryInput(
      controller: controller,
      canDrag: () {
        if (isLongPressing || isChapterCommentsPage(reader.page)) return false;
        final photo = photoViewControllers[reader.page];
        final initial = photo?.getInitialScale?.call();
        return initial == null || (photo?.scale ?? initial) <= initial + 0.001;
      },
      reverse: reader.mode == ReaderMode.galleryRightToLeft,
      onTurn: (forward) => context.readerScaffold._gestureDetectorState
          ?.onMouseWheel(forward),
      allowVerticalScroll: () => isChapterCommentsPage(reader.page),
      child: gallery,
    );
  }

  Widget buildPageImages(List<String> images, int startIndex) {
    Axis axis = (reader.mode == ReaderMode.galleryTopToBottom)
        ? Axis.vertical
        : Axis.horizontal;

    bool reverse = reader.mode == ReaderMode.galleryRightToLeft;
    if (reverse) {
      images = images.reversed.toList();
    }

    List<Widget> imageWidgets;

    if (images.length == 2) {
      imageWidgets = [
        Expanded(
          child: ComicImage(
            width: double.infinity,
            height: double.infinity,
            image: _createImageProviderFromKey(
              images[0],
              context,
              startIndex + 1,
            ),
            fit: BoxFit.contain,
            alignment: axis == Axis.vertical
                ? Alignment.bottomCenter
                : Alignment.centerRight,
            onInit: (state) => imageStates.add(state),
            onDispose: (state) => imageStates.remove(state),
          ),
        ),
        Expanded(
          child: ComicImage(
            width: double.infinity,
            height: double.infinity,
            image: _createImageProviderFromKey(
              images[1],
              context,
              startIndex + 2,
            ),
            fit: BoxFit.contain,
            alignment: axis == Axis.vertical
                ? Alignment.topCenter
                : Alignment.centerLeft,
            onInit: (state) => imageStates.add(state),
            onDispose: (state) => imageStates.remove(state),
          ),
        ),
      ];
    } else {
      imageWidgets = images.map((imageKey) {
        startIndex++;
        ImageProvider imageProvider = _createImageProviderFromKey(
          imageKey,
          context,
          startIndex,
        );
        return Expanded(
          child: ComicImage(
            image: imageProvider,
            fit: BoxFit.contain,
            onInit: (state) => imageStates.add(state),
            onDispose: (state) => imageStates.remove(state),
          ),
        );
      }).toList();
    }

    return axis == Axis.vertical
        ? Column(children: imageWidgets)
        : Row(children: imageWidgets);
  }

  @override
  Future<void> animateToPage(int page) {
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.jumpToPage(page);
      return Future.value();
    }
    if ((page - controller.page!.round()).abs() > 1) {
      controller.jumpToPage(page > controller.page! ? page - 1 : page + 1);
    }
    return controller.animateToPage(
      page,
      duration: AppDuration.scaled(AppDuration.readerTurn),
      curve: AppCurves.pageTurn,
    );
  }

  @override
  void toPage(int page) {
    controller.jumpToPage(page);
  }

  @override
  void handleDoubleTap(Offset location) {
    if (reader.settings.quickCollectImage == 'DoubleTap') {
      context.readerScaffold.addImageFavorite();
      return;
    }
    var controller = photoViewControllers[reader.page]!;
    controller.onDoubleClick?.call();
  }

  @override
  void handleLongPressDown(Offset location) {
    if (!reader.settings.enableLongPressToZoom || fingers != 1) {
      return;
    }
    var photoViewController = photoViewControllers[reader.page]!;
    double target = photoViewController.getInitialScale!.call()! * 1.75;
    var size = reader.size;
    Offset zoomPosition;
    if (reader.settings.longPressZoomPosition != 'center') {
      zoomPosition = Offset(
        size.width / 2 - location.dx,
        size.height / 2 - location.dy,
      );
    } else {
      zoomPosition = Offset(0, 0);
    }
    photoViewController.animateScale?.call(target, zoomPosition);
    isLongPressing = true;
  }

  @override
  void handleLongPressUp(Offset location) {
    if (!reader.settings.enableLongPressToZoom || !isLongPressing) {
      return;
    }
    var photoViewController = photoViewControllers[reader.page]!;
    double target = photoViewController.getInitialScale!.call()!;
    photoViewController.animateScale?.call(target);
    isLongPressing = false;
  }

  Timer? keyRepeatTimer;

  @override
  void handleKeyEvent(KeyEvent event) {
    bool? forward;
    if (reader.mode == ReaderMode.galleryLeftToRight &&
        event.logicalKey == LogicalKeyboardKey.arrowRight) {
      forward = true;
    } else if (reader.mode == ReaderMode.galleryRightToLeft &&
        event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      forward = true;
    } else if (reader.mode == ReaderMode.galleryTopToBottom &&
        event.logicalKey == LogicalKeyboardKey.arrowDown) {
      forward = true;
    } else if (reader.mode == ReaderMode.galleryTopToBottom &&
        event.logicalKey == LogicalKeyboardKey.arrowUp) {
      forward = false;
    } else if (reader.mode == ReaderMode.galleryLeftToRight &&
        event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      forward = false;
    } else if (reader.mode == ReaderMode.galleryRightToLeft &&
        event.logicalKey == LogicalKeyboardKey.arrowRight) {
      forward = false;
    }
    if (event is KeyDownEvent) {
      if (keyRepeatTimer != null) {
        keyRepeatTimer!.cancel();
        keyRepeatTimer = null;
      }
      if (forward == true) {
        reader.toPage(reader.page + 1);
      } else if (forward == false) {
        reader.toPage(reader.page - 1);
      }
    }
    if (event is KeyRepeatEvent && keyRepeatTimer == null) {
      keyRepeatTimer = Timer.periodic(
        reader.enablePageAnimation(reader.cid, reader.type)
            ? const Duration(milliseconds: 200)
            : const Duration(milliseconds: 50),
        (timer) {
          if (!mounted) {
            timer.cancel();
            return;
          } else if (forward == true) {
            reader.toPage(reader.page + 1);
          } else if (forward == false) {
            reader.toPage(reader.page - 1);
          }
        },
      );
    }
    if (event is KeyUpEvent && keyRepeatTimer != null) {
      keyRepeatTimer!.cancel();
      keyRepeatTimer = null;
    }
  }

  @override
  bool handleOnTap(Offset location) {
    return false;
  }

  @override
  Future<Uint8List?> getImageByOffset(Offset offset) async {
    var imageKey = getImageKeyByOffset(offset);
    if (imageKey == null) return null;
    if (imageKey.startsWith("file://")) {
      return await File(imageKey.substring(7)).readAsBytes();
    } else {
      return (await CacheManager().findCache(
        "$imageKey@${context.reader.type.sourceKey}@${context.reader.cid}@${context.reader.eid}",
      ))!.readAsBytes();
    }
  }

  @override
  String? getImageKeyByOffset(Offset offset) {
    var range = getCurrentPageImageRange();
    if (range == null) return null;

    var (startIndex, endIndex) = range;
    int actualImageCount = endIndex - startIndex;

    if (actualImageCount == 1) {
      return reader.images![startIndex];
    }

    for (var imageState in imageStates) {
      if ((imageState as _ComicImageState).containsPoint(offset)) {
        var imageKey =
            (imageState.widget.image as ReaderImageProvider).imageKey;
        int index = reader.images!.indexOf(imageKey);
        if (index >= startIndex && index < endIndex) {
          return imageKey;
        }
      }
    }

    return reader.images![startIndex];
  }
}

const Set<PointerDeviceKind> _kTouchLikeDeviceTypes = <PointerDeviceKind>{
  PointerDeviceKind.touch,
  PointerDeviceKind.mouse,
  PointerDeviceKind.stylus,
  PointerDeviceKind.invertedStylus,
  PointerDeviceKind.unknown,
};

const double _kChangeChapterOffset = 160;

/// Keep the desktop scroll viewport under both margins. Only the slivers
/// need to be narrow, so the list still handles drags and middle clicks.
({Size viewport, EdgeInsets? padding}) continuousReaderLayout(
  Size size, {
  required bool desktop,
  required bool limitWidth,
  required ReaderMode mode,
}) {
  final columnWidth = size.height * 0.7;
  if (!limitWidth ||
      mode != ReaderMode.continuousTopToBottom ||
      size.width <= columnWidth) {
    return (viewport: size, padding: null);
  }
  if (!desktop) {
    return (viewport: Size(columnWidth, size.height), padding: null);
  }
  return (
    viewport: size,
    padding: EdgeInsets.symmetric(horizontal: (size.width - columnWidth) / 2),
  );
}

// Native scrolling already handles motion along the list axis.
@visibleForTesting
double continuousTrackpadDelta(ReaderMode mode, PointerPanZoomUpdateEvent event) {
  final delta = event.panDelta;
  if (mode == ReaderMode.continuousTopToBottom ||
      event.scale != 1.0 ||
      delta.dy.abs() <= delta.dx.abs()) {
    return 0;
  }
  return -delta.dy;
}

class _ContinuousMode extends StatefulWidget {
  const _ContinuousMode({super.key});

  @override
  State<_ContinuousMode> createState() => _ContinuousModeState();
}

class _ContinuousModeState extends State<_ContinuousMode>
    implements _ImageViewController {
  late _ReaderState reader;
  double get visibleFraction {
    final position = itemPositionsListener.itemPositions.value
        .where((p) => p.index == _indexOfPage(reader.page))
        .firstOrNull;
    if (position == null) return 0;
    final length = position.itemTrailingEdge - position.itemLeadingEdge;
    return length <= 0
        ? 0
        : (-position.itemLeadingEdge / length).clamp(0.0, .9999);
  }

  late final _savedFraction = RestoredLocation.takeField(context, 'fraction');
  bool _aligned = false;
  void _restoreFraction() {
    if (_aligned || !mounted) return;
    final fraction = reader._chapterViewGeneration == 0 ? _savedFraction : null;
    if (fraction is! num || fraction <= 0) {
      _aligned = true;
      return;
    }
    final index = _indexOfPage(reader.page);
    final p = itemPositionsListener.itemPositions.value
        .where((e) => e.index == index)
        .firstOrNull;
    if (p == null || p.itemTrailingEdge <= p.itemLeadingEdge) return;
    _aligned = true;
    final alignment = -fraction * (p.itemTrailingEdge - p.itemLeadingEdge);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          itemScrollController.isAttached &&
          index == _indexOfPage(reader.page)) {
        itemScrollController.jumpTo(index: index, alignment: alignment);
      }
    });
  }

  ReaderChain? chain;
  bool _loadingNext = false;
  String? _nextError;
  bool _restoringPosition = false;
  int _chainGeneration = 0;
  bool _advanceWhenLoaded = false;
  final _cachedChainImages = <(int, int)>{};

  int get _itemCount => chain?.itemCount ?? reader.maxPage + 1;

  int _indexOfPage(int page) => chain?.indexOf(reader.chapter, page) ?? page;

  int get _groupLastChapter {
    final chapters = reader.widget.chapters;
    if (chapters == null || !chapters.isGrouped) {
      return reader.maxChapter;
    }
    var end = 0;
    for (var i = 0; i < chapters.groups.length; i++) {
      end += chapters.getGroupByIndex(i).length;
      if (end >= reader.chapter) {
        return end;
      }
    }
    return reader.maxChapter;
  }

  String _eidFor(int chapter) =>
      reader.widget.chapters?.ids.elementAtOrNull(chapter - 1) ?? '0';

  ReaderImageProvider _chainImage(ReaderChainItem item) {
    return ReaderImageProvider(
      item.chapter.images[item.page - 1],
      reader.type.comicSource?.key,
      reader.cid,
      _eidFor(item.chapter.chapter),
      item.page,
      enableResize: true,
    );
  }

  Future<void> _loadNext() async {
    final chain = this.chain;
    if (chain == null || _loadingNext || _nextError != null) {
      return;
    }
    final next = chain.nextToLoad(
      reader.chapter,
      reader.page,
      math.max(3, preCacheCount),
      _groupLastChapter,
    );
    if (next == null) {
      return;
    }
    final generation = _chainGeneration;
    setState(() {
      _loadingNext = true;
    });
    try {
      final images = await reader.loadChapterImages(next);
      if (!mounted || generation != _chainGeneration) {
        return;
      }
      if (reader.chapter != next - 1 || chain.last.chapter != next - 1) {
        setState(() {
          _loadingNext = false;
          _advanceWhenLoaded = false;
        });
        return;
      }
      if (images.isEmpty) {
        throw StateError('Empty chapter');
      }
      setState(() {
        chain.append(ReaderChainChapter(next, images));
        _loadingNext = false;
      });
      if (_advanceWhenLoaded) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && reader.chapter == next - 1) {
            advanceChapter();
          } else {
            _advanceWhenLoaded = false;
          }
        });
      }
    } catch (e) {
      if (!mounted || generation != _chainGeneration) {
        return;
      }
      setState(() {
        _loadingNext = false;
        _nextError = e.toString();
      });
    }
  }

  void advanceChapter() {
    final next = reader.chapter + 1;
    if (chain?.chapters.any((c) => c.chapter == next) ?? false) {
      _advanceWhenLoaded = false;
      _scrollToIndex(chain!.indexOf(next, 1));
    } else {
      _advanceWhenLoaded = true;
      _loadNext();
    }
  }

  bool retreatChapter() {
    final previous = chain?.chapters
        .where((c) => c.chapter == reader.chapter - 1)
        .firstOrNull;
    if (previous == null) {
      return false;
    }
    _scrollToIndex(chain!.indexOf(previous.chapter, previous.images.length));
    return true;
  }

  void resetChain(int page) {
    if (chain == null) {
      reader.toPage(page);
      return;
    }
    _chainGeneration++;
    _advanceWhenLoaded = false;
    _cachedChainImages.clear();
    _loadingNext = false;
    _nextError = null;
    _wheel.reset();
    _restoringPosition = true;
    setState(() {
      chain = ReaderChain(ReaderChainChapter(reader.chapter, reader.images!));
    });
    itemScrollController.jumpTo(index: _indexOfPage(page));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _restoringPosition = false;
      reader.setPage(page);
      context.readerScaffold.update();
      _loadNext();
    });
  }

  var itemScrollController = ItemScrollController();
  var itemPositionsListener = ItemPositionsListener.create();
  var photoViewController = PhotoViewController();
  ScrollController? _scrollController;

  ScrollController get scrollController => _scrollController!;

  var isCTRLPressed = false;
  static var _isMouseScrolling = false;
  var fingers = 0;
  bool disableScroll = false;

  late List<bool> cached;

  int get preCacheCount => reader.settings.preloadImageCount;

  /// Whether the user was scrolling the page.
  /// The gesture detector has a delay to detect tap event.
  /// To handle the tap event, we need to know if the user was scrolling before the delay.
  final _sinceScrollEnd = Stopwatch();
  bool _scrolling = false;

  bool get delayedIsScrolling =>
      _scrolling || (_sinceScrollEnd.isRunning && _sinceScrollEnd.elapsedMilliseconds < 300);

  var imageStates = <State<ComicImage>>{};

  bool prepareToPrevChapter = false;
  bool prepareToNextChapter = false;
  bool jumpToNextChapter = false;
  bool jumpToPrevChapter = false;

  bool isZoomedIn = false;
  bool isLongPressing = false;

  @override
  void initState() {
    reader = context.reader;
    reader._imageViewController = this;
    itemPositionsListener.itemPositions.addListener(onPositionChanged);
    if (reader.seamlessChapters) {
      chain = ReaderChain(ReaderChainChapter(reader.chapter, reader.images!));
    }
    cached = List.filled(reader.maxPage + 2, false);
    Future.delayed(const Duration(milliseconds: 100), () {
      if (mounted) {
        cacheImages(_indexOfPage(reader.page));
        _loadNext();
      }
    });
    super.initState();
  }

  @override
  void dispose() {
    itemPositionsListener.itemPositions.removeListener(onPositionChanged);
    _scrollController?.removeListener(onScroll);
    photoViewController.dispose();
    super.dispose();
  }

  void onPositionChanged() {
    _restoreFraction();
    if (_restoringPosition) {
      return;
    }
    final chain = this.chain;
    if (chain != null) {
      final positions =
          itemPositionsListener.itemPositions.value.where((p) {
              final item = chain.itemAt(p.index);
              return p.itemTrailingEdge > 0 &&
                  p.itemLeadingEdge < 1 &&
                  item != null &&
                  item.page > 0;
            }).toList()
            ..sort((a, b) => a.itemLeadingEdge.compareTo(b.itemLeadingEdge));
      if (positions.isEmpty) {
        return;
      }
      final position = positions.first;
      final item = chain.itemAt(position.index)!;
      if (reader.chapter != item.chapter.chapter || reader.page != item.page) {
        reader.chapter = item.chapter.chapter;
        reader.images = item.chapter.images;
        reader.page = item.page;
        context.readerScaffold.update();
      }
      final oldCount = chain.itemCount;
      final removed = chain.trim(reader.chapter);
      if (removed > 0) {
        _cachedChainImages.removeWhere(
          (address) => address.$1 < reader.chapter - 1,
        );
        _restoringPosition = true;
        _wheel.reset();
        setState(() {});
        // Apply the new index before the shortened list paints. The image's
        // fractional leading edge preserves its position on either axis.
        itemScrollController.jumpTo(
          index: position.index - removed,
          alignment: position.itemLeadingEdge,
        );
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) {
            return;
          }
          _restoringPosition = false;
          _loadNext();
        });
      } else {
        if (oldCount != chain.itemCount) {
          _cachedChainImages.removeWhere(
            (address) => address.$1 > reader.chapter + 1,
          );
          setState(() {});
        }
        _loadNext();
      }
      cacheImages(position.index - removed);
      return;
    }
    if (itemPositionsListener.itemPositions.value.isEmpty) {
      return;
    }
    var page = itemPositionsListener.itemPositions.value.first.index;
    page = page.clamp(1, reader.maxPage);
    if (page != reader.page) {
      reader.setPage(page);
      context.readerScaffold.update();
    }
    cacheImages(page);
  }

  final _wheel = AppScrollMotion();

  void smoothTo(double offset) {
    if (!App.isDesktop && HardwareKeyboard.instance.isShiftPressed) return;
    final controller = _scrollController;
    if (controller != null) {
      _wheel.wheel(
        context,
        controller,
        offset,
        speed: context.reader.settings.readerScrollSpeed.toDouble(),
      );
    }
  }

  void onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      if (!_isMouseScrolling) {
        setState(() {
          _isMouseScrolling = true;
        });
      }
      if (isCTRLPressed) {
        return;
      }
      smoothTo(event.scrollDelta.dy);
    }
  }

  void cacheImages(int current) {
    final chain = this.chain;
    if (chain != null) {
      for (var i = current + 1; i <= current + preCacheCount; i++) {
        final item = chain.itemAt(i);
        if (item == null || item.page == 0) {
          continue;
        }
        final key = item.chapter.images[item.page - 1];
        if (!key.startsWith('file://') &&
            _cachedChainImages.add((item.chapter.chapter, item.page))) {
          ImageDownloader.loadComicImage(
            key,
            reader.type.comicSource?.key,
            reader.cid,
            _eidFor(item.chapter.chapter),
          );
        }
      }
      return;
    }
    for (int i = current + 1; i <= current + preCacheCount; i++) {
      if (i <= reader.maxPage && !cached[i]) {
        _preDownloadImage(i, context);
        cached[i] = true;
      }
    }
  }

  void onScroll() {
    if (prepareToPrevChapter) {
      jumpToNextChapter = false;
      jumpToPrevChapter =
          scrollController.offset <
          scrollController.position.minScrollExtent - _kChangeChapterOffset;
    } else if (prepareToNextChapter) {
      jumpToNextChapter =
          scrollController.offset >
          scrollController.position.maxScrollExtent + _kChangeChapterOffset;
      jumpToPrevChapter = false;
    }
  }

  bool onScaleUpdate([double? scale]) {
    if (prepareToNextChapter || prepareToPrevChapter) {
      setState(() {
        prepareToPrevChapter = false;
        prepareToNextChapter = false;
      });
      context.readerScaffold.setFloatingButton(0);
    }
    var isZoomedIn = (scale ?? photoViewController.scale) != 1.0;
    if (isZoomedIn != this.isZoomedIn) {
      setState(() {
        this.isZoomedIn = isZoomedIn;
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final layout = continuousReaderLayout(
      reader.size,
      desktop: App.isDesktop,
      limitWidth: reader.settings.limitImageWidth,
      mode: reader.mode,
    );
    Widget widget = ScrollablePositionedList.builder(
      padding: layout.padding,
      initialScrollIndex: _indexOfPage(reader.page),
      itemScrollController: itemScrollController,
      itemPositionsListener: itemPositionsListener,
      scrollControllerCallback: (scrollController) {
        if (_scrollController != null) {
          _scrollController!.removeListener(onScroll);
        }
        _wheel.reset();
        _scrollController = scrollController;
        _scrollController!.addListener(onScroll);
      },
      itemCount: _itemCount + 1,
      addSemanticIndexes: false,
      scrollDirection: reader.mode == ReaderMode.continuousTopToBottom
          ? Axis.vertical
          : Axis.horizontal,
      reverse: reader.mode == ReaderMode.continuousRightToLeft,
      physics: isCTRLPressed || (!App.isDesktop && _isMouseScrolling) || disableScroll
          ? const NeverScrollableScrollPhysics()
          : isZoomedIn
          ? const ClampingScrollPhysics()
          : const BouncingScrollPhysics(),
      itemBuilder: (context, index) {
        if (index == 0 || index == _itemCount) {
          if (index == _itemCount &&
              chain != null &&
              (_loadingNext || _nextError != null)) {
            return _buildChapterRow(
              _nextError == null
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: AppLoadingIndicator(),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          friendlyError(_nextError!).summary,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: ts.s14.copyWith(
                            color: context.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () {
                            setState(() {
                              _nextError = null;
                            });
                            _loadNext();
                          },
                          icon: const Icon(PhosphorIconsRegular.arrowClockwise),
                          label: Text('Retry'.tl),
                        ),
                      ],
                    ),
              expanded: _nextError != null,
            );
          }
          return const SizedBox();
        }
        final item = chain?.itemAt(index);
        if (item != null && item.page == 0) {
          final title =
              reader.widget.chapters?.titles.elementAtOrNull(
                item.chapter.chapter - 1,
              ) ??
              '';
          return _buildChapterRow(
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall,
              textAlign: TextAlign.center,
            ),
          );
        }
        double? width, height;
        if (reader.mode == ReaderMode.continuousLeftToRight ||
            reader.mode == ReaderMode.continuousRightToLeft) {
          height = double.infinity;
        } else {
          width = double.infinity;
        }

        ImageProvider image = item == null
            ? _createImageProvider(index, context)
            : _chainImage(item);

        return ColoredBox(
          key: item == null
              ? null
              : ValueKey('${item.chapter.chapter}:${item.page}'),
          color: context.colorScheme.surface,
          child: ComicImage(
            filterQuality: FilterQuality.medium,
            image: image,
            width: width,
            height: height,
            fit: BoxFit.contain,
            onInit: (state) => imageStates.add(state),
            onDispose: (state) => imageStates.remove(state),
          ),
        );
      },
      scrollBehavior: (App.isDesktop
          ? const DesktopScrollBehavior()
          : const MaterialScrollBehavior()).copyWith(
        scrollbars: false,
        dragDevices: App.isDesktop ? null : _kTouchLikeDeviceTypes,
      ),
    );

    widget = Stack(
      children: [
        Positioned.fill(child: buildBackground(context)),
        Positioned.fill(child: widget),
      ],
    );

    widget = Listener(
      onPointerDown: (event) {
        fingers++;
        if (fingers > 1 && !disableScroll) {
          setState(() {
            disableScroll = true;
          });
        }
        _wheel.reset();
        if (_isMouseScrolling) {
          setState(() {
            _isMouseScrolling = false;
          });
        }
      },
      onPointerUp: (event) {
        fingers--;
        if (fingers <= 1 && disableScroll) {
          setState(() {
            disableScroll = false;
          });
        }
        if (fingers == 0) {
          if (jumpToPrevChapter) {
            context.readerScaffold.setFloatingButton(0);
            reader.toPrevChapter(toLastPage: true);
          } else if (jumpToNextChapter) {
            context.readerScaffold.setFloatingButton(0);
            reader.toNextChapter();
          }
        }
      },
      onPointerCancel: (event) {
        fingers--;
        if (fingers <= 1 && disableScroll) {
          setState(() {
            disableScroll = false;
          });
        }
      },
      onPointerPanZoomUpdate: (event) {
        if (!App.isDesktop) {
          if (event.scale == 1.0) smoothTo(-event.panDelta.dy);
        } else if (!isZoomedIn &&
            !isCTRLPressed &&
            !HardwareKeyboard.instance.isControlPressed) {
          final delta = continuousTrackpadDelta(reader.mode, event);
          if (delta != 0) smoothTo(delta);
        }
      },
      onPointerMove: (event) {
        Offset value = event.delta;
        if (photoViewController.scale == 1 || fingers != 1) {
          return;
        }
        Offset offset;
        var sp = scrollController.position;
        if (sp.pixels <= sp.minScrollExtent ||
            sp.pixels >= sp.maxScrollExtent) {
          offset = Offset(value.dx, value.dy);
        } else {
          if (reader.mode == ReaderMode.continuousTopToBottom) {
            offset = Offset(value.dx, 0);
          } else {
            offset = Offset(0, value.dy);
          }
        }
        if (isLongPressing) {
          offset += value;
        }
        photoViewController.updateMultiple(
          position: photoViewController.position + offset,
        );
      },
      onPointerSignal: App.isDesktop ? null : onPointerSignal,
      child: widget,
    );

    if (App.isDesktop) {
      widget = DesktopWheelListener(
        onSignal: (event) {
          if (event is! PointerScrollEvent) return;
          final delta = event.scrollDelta;
          final horizontal = reader.mode != ReaderMode.continuousTopToBottom;
          final dx = HorizontalWheelTabSwitcher.isHorizontalScroll(delta);
          final useX = horizontal && (dx || HardwareKeyboard.instance.isShiftPressed);
          final reverse = useX && reader.mode == ReaderMode.continuousRightToLeft;
          GestureBinding.instance.pointerSignalResolver.register(event, (_) {
            if (!mounted || isCTRLPressed || HardwareKeyboard.instance.isControlPressed) return;
            smoothTo((useX && dx ? delta.dx : delta.dy) * (reverse ? -1 : 1));
          });
        },
        child: widget,
      );
    }

    widget = NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollStartNotification) {
          _scrolling = true;
        } else if (notification is ScrollEndNotification) {
          _scrolling = false;
          _sinceScrollEnd
            ..reset()
            ..start();
        }

        var scale = photoViewController.scale ?? 1.0;

        if (notification is ScrollUpdateNotification &&
            (scale - 1).abs() < 0.05) {
          if (!scrollController.hasClients) return false;
          if (scrollController.position.pixels <=
                  scrollController.position.minScrollExtent &&
              !reader.isFirstChapterOfGroup) {
            if (!prepareToPrevChapter) {
              jumpToPrevChapter = false;
              jumpToNextChapter = false;
              context.readerScaffold.setFloatingButton(-1);
              setState(() {
                prepareToPrevChapter = true;
              });
            }
          } else if (scrollController.position.pixels >=
                  scrollController.position.maxScrollExtent &&
              !reader.isLastChapterOfGroup &&
              chain == null) {
            if (!prepareToNextChapter) {
              jumpToPrevChapter = false;
              jumpToNextChapter = false;
              context.readerScaffold.setFloatingButton(1);
              setState(() {
                prepareToNextChapter = true;
              });
            }
          } else {
            context.readerScaffold.setFloatingButton(0);
            if (prepareToPrevChapter || prepareToNextChapter) {
              jumpToPrevChapter = false;
              jumpToNextChapter = false;
              setState(() {
                prepareToPrevChapter = false;
                prepareToNextChapter = false;
              });
            }
          }
        }

        return true;
      },
      child: widget,
    );

    return PhotoView.customChild(
      backgroundDecoration: BoxDecoration(color: context.colorScheme.surface),
      childSize: layout.viewport,
      minScale: 1.0,
      maxScale: 2.5,
      strictScale: true,
      controller: photoViewController,
      onScaleUpdate: onScaleUpdate,
      child: SizedBox.fromSize(size: layout.viewport, child: widget),
    );
  }

  Widget buildBackground(BuildContext context) {
    return Column(
      children: [
        SizedBox(height: context.padding.top + 16),
        if (prepareToPrevChapter)
          _SwipeChangeChapterProgress(
            controller: scrollController,
            isPrev: true,
          ),
        const Spacer(),
        if (prepareToNextChapter)
          _SwipeChangeChapterProgress(
            controller: scrollController,
            isPrev: false,
          ),
        SizedBox(height: 36),
      ],
    );
  }

  Widget _buildChapterRow(Widget child, {bool expanded = false}) {
    final vertical = reader.mode == ReaderMode.continuousTopToBottom;
    return Container(
      width: vertical ? double.infinity : (expanded ? 240 : 96),
      height: vertical ? (expanded ? 132 : 48) : double.infinity,
      padding: const EdgeInsets.all(8),
      color: context.colorScheme.surfaceContainerLow,
      alignment: Alignment.center,
      child: child,
    );
  }

  @override
  Future<void> animateToPage(int page) => _scrollToIndex(_indexOfPage(page));

  Future<void> _scrollToIndex(int index) {
    if (MediaQuery.disableAnimationsOf(context)) {
      itemScrollController.jumpTo(index: index);
      return Future.value();
    }
    return itemScrollController.scrollTo(
      index: index,
      duration: AppDuration.scaled(AppDuration.readerTurn),
      curve: AppCurves.pageTurn,
    );
  }

  @override
  void handleDoubleTap(Offset location) {
    if (reader.settings.quickCollectImage == 'DoubleTap') {
      context.readerScaffold.addImageFavorite();
      return;
    }
    double target;
    if (photoViewController.scale !=
        photoViewController.getInitialScale?.call()) {
      target = photoViewController.getInitialScale!.call()!;
    } else {
      target = photoViewController.getInitialScale!.call()! * 1.75;
    }
    var size = MediaQuery.of(context).size;
    photoViewController.animateScale?.call(
      target,
      Offset(size.width / 2 - location.dx, size.height / 2 - location.dy),
    );
    onScaleUpdate(target);
  }

  @override
  void handleLongPressDown(Offset location) {
    if (!reader.settings.enableLongPressToZoom || delayedIsScrolling) {
      return;
    }
    double target = photoViewController.getInitialScale!.call()! * 1.75;
    var size = reader.size;
    Offset zoomPosition;
    if (reader.settings.longPressZoomPosition != 'center') {
      zoomPosition = Offset(
        size.width / 2 - location.dx,
        size.height / 2 - location.dy,
      );
    } else {
      zoomPosition = Offset(0, 0);
    }
    photoViewController.animateScale?.call(target, zoomPosition);
    onScaleUpdate(target);
    isLongPressing = true;
  }

  @override
  void handleLongPressUp(Offset location) {
    if (!reader.settings.enableLongPressToZoom) {
      return;
    }
    double target = photoViewController.getInitialScale!.call()!;
    photoViewController.animateScale?.call(target);
    onScaleUpdate(target);
    isLongPressing = false;
  }

  @override
  void toPage(int page) {
    itemScrollController.jumpTo(index: _indexOfPage(page));
    _wheel.reset();
  }

  @override
  void handleKeyEvent(KeyEvent event) {
    if (event.logicalKey == LogicalKeyboardKey.controlLeft ||
        event.logicalKey == LogicalKeyboardKey.controlRight) {
      setState(() {
        if (event is KeyDownEvent) {
          isCTRLPressed = true;
        } else if (event is KeyUpEvent) {
          isCTRLPressed = false;
        }
      });
    }
    if (event is KeyUpEvent) {
      return;
    }
    bool? forward;
    if (reader.mode == ReaderMode.continuousLeftToRight &&
        event.logicalKey == LogicalKeyboardKey.arrowRight) {
      forward = true;
    } else if (reader.mode == ReaderMode.continuousRightToLeft &&
        event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      forward = true;
    } else if (reader.mode == ReaderMode.continuousTopToBottom &&
        event.logicalKey == LogicalKeyboardKey.arrowDown) {
      forward = true;
    } else if (reader.mode == ReaderMode.continuousTopToBottom &&
        event.logicalKey == LogicalKeyboardKey.arrowUp) {
      forward = false;
    } else if (reader.mode == ReaderMode.continuousLeftToRight &&
        event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      forward = false;
    } else if (reader.mode == ReaderMode.continuousRightToLeft &&
        event.logicalKey == LogicalKeyboardKey.arrowRight) {
      forward = false;
    }
    if (forward == true) {
      if (chain != null &&
          reader.page == reader.maxPage &&
          !reader.isLastChapterOfGroup &&
          scrollController.position.extentAfter < 1) {
        advanceChapter();
        return;
      }
      AppMotion.scrollTo(
        context,
        scrollController,
        scrollController.offset + context.height * .25,
      );
    } else if (forward == false) {
      AppMotion.scrollTo(
        context,
        scrollController,
        scrollController.offset - context.height * .25,
      );
    }
  }

  @override
  bool handleOnTap(Offset location) {
    if (delayedIsScrolling) {
      return true;
    }
    return false;
  }

  @override
  Future<Uint8List?> getImageByOffset(Offset offset) async {
    for (final state in imageStates) {
      if (!(state as _ComicImageState).containsPoint(offset)) {
        continue;
      }
      final image = state.widget.image as ReaderImageProvider;
      if (image.imageKey.startsWith('file://')) {
        return File(image.imageKey.substring(7)).readAsBytes();
      }
      final file = await CacheManager().findCache(
        '${image.imageKey}@${reader.type.sourceKey}@'
        '${reader.cid}@${image.eid}',
      );
      return file?.readAsBytes();
    }
    return null;
  }

  @override
  String? getImageKeyByOffset(Offset offset) {
    String? imageKey;
    for (var imageState in imageStates) {
      if ((imageState as _ComicImageState).containsPoint(offset)) {
        imageKey = (imageState.widget.image as ReaderImageProvider).imageKey;
      }
    }
    return imageKey;
  }
}

ImageProvider _createImageProviderFromKey(
  String imageKey,
  BuildContext context,
  int page,
) {
  var reader = context.reader;
  return ReaderImageProvider(
    imageKey,
    reader.type.comicSource?.key,
    reader.cid,
    reader.eid,
    reader.page,
    enableResize: reader
        .mode
        .isContinuous, // For continuous mode, we need to resize the image to improve performance
  );
}

ImageProvider _createImageProvider(int page, BuildContext context) {
  var reader = context.reader;
  var imageKey = reader.images![page - 1];
  return _createImageProviderFromKey(imageKey, context, page);
}

/// [_precacheImage] is used to precache the image for the given page.
/// The image is cached using the flutter's [precacheImage] method.
/// The image will be downloaded and decoded into memory.
void _precacheImage(int page, BuildContext context) {
  if (page <= 0 || page > context.reader.images!.length) {
    return;
  }
  precacheImage(_createImageProvider(page, context), context);
}

/// [_preDownloadImage] is used to download the image for the given page.
/// The image is downloaded using the [CacheManager] and saved to the local storage.
void _preDownloadImage(int page, BuildContext context) {
  if (page <= 0 || page > context.reader.images!.length) {
    return;
  }
  var reader = context.reader;
  var imageKey = reader.images![page - 1];
  if (imageKey.startsWith("file://")) {
    return;
  }
  var cid = reader.cid;
  var eid = reader.eid;
  var sourceKey = reader.type.comicSource?.key;
  ImageDownloader.loadComicImage(imageKey, sourceKey, cid, eid);
}

class _SwipeChangeChapterProgress extends StatefulWidget {
  const _SwipeChangeChapterProgress({this.controller, required this.isPrev});

  final ScrollController? controller;

  final bool isPrev;

  @override
  State<_SwipeChangeChapterProgress> createState() =>
      _SwipeChangeChapterProgressState();
}

class _SwipeChangeChapterProgressState
    extends State<_SwipeChangeChapterProgress> {
  double value = 0;

  late final isPrev = widget.isPrev;

  ScrollController? controller;

  @override
  void initState() {
    super.initState();
    if (widget.controller != null) {
      controller = widget.controller;
      controller!.addListener(onScroll);
    }
  }

  @override
  void didUpdateWidget(covariant _SwipeChangeChapterProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      controller?.removeListener(onScroll);
      controller = widget.controller;
      controller?.addListener(onScroll);
      if (value != 0) {
        setState(() {
          value = 0;
        });
      }
    }
  }

  @override
  void dispose() {
    super.dispose();
    controller?.removeListener(onScroll);
  }

  void onScroll() {
    var position = controller!.position.pixels;
    var offset = isPrev
        ? controller!.position.minScrollExtent - position
        : position - controller!.position.maxScrollExtent;
    var newValue = offset / _kChangeChapterOffset;
    newValue = newValue.clamp(0.0, 1.0);
    if (newValue != value) {
      setState(() {
        value = newValue;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final msg = widget.isPrev
        ? "Swipe down for previous chapter".tl
        : "Swipe up for next chapter".tl;

    return CustomPaint(
      painter: _ProgressPainter(
        value: value,
        backgroundColor: context.colorScheme.surfaceContainerLow,
        color: context.colorScheme.surfaceContainerHighest,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            widget.isPrev
                ? PhosphorIconsRegular.arrowDown
                : PhosphorIconsRegular.arrowUp,
            color: context.colorScheme.onSurface,
            size: 16,
          ),
          const SizedBox(width: 4),
          Text(msg),
        ],
      ).paddingVertical(6).paddingHorizontal(16),
    );
  }
}

class _ProgressPainter extends CustomPainter {
  final double value;

  final Color backgroundColor;

  final Color color;

  const _ProgressPainter({
    required this.value,
    required this.backgroundColor,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = backgroundColor
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromLTRBR(
        0,
        0,
        size.width,
        size.height,
        Radius.circular(AppRadius.pill),
      ),
      paint,
    );

    paint.color = color;
    canvas.drawRRect(
      RRect.fromLTRBR(
        0,
        0,
        size.width * value,
        size.height,
        Radius.circular(AppRadius.pill),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return oldDelegate is! _ProgressPainter ||
        oldDelegate.value != value ||
        oldDelegate.backgroundColor != backgroundColor ||
        oldDelegate.color != color;
  }
}
