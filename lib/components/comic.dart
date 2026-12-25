part of 'components.dart';

ImageProvider? _historyCoverFallback(Comic comic) {
  if (comic is! History) {
    return null;
  }
  var cover = BangumiManager().bindingOf(comic.sourceKey, comic.id)?.image;
  return cover == null || cover.isEmpty ? null : CachedImageProvider(cover);
}

/// The cover provider comic tiles use, for pages opened from a tile to show
/// the same cached image.
ImageProvider? comicCoverProvider(Comic comic, {bool preferLocal = false}) =>
    _findImageProvider(comic, preferLocal: preferLocal);

ImageProvider? _findImageProvider(Comic comic, {bool preferLocal = false}) {
  ImageProvider image;
  if (comic is LocalComic) {
    image = LocalComicImageProvider(comic);
  } else if (comic is History) {
    // An empty cover is not a key to look up: the source has none, and
    // HistoryImageProvider would load the details again for nothing.
    if (comic.cover.isEmpty &&
        LocalManager().find(comic.id, comic.type) == null) {
      return _historyCoverFallback(comic);
    }
    image = HistoryImageProvider(comic);
  } else if (comic.sourceKey == 'local') {
    var localComic = LocalManager().find(comic.id, ComicType.local);
    if (localComic == null) {
      return null;
    }
    image = FileImage(localComic.coverFile);
  } else if (comic.cover.isEmpty && comic is! FavoriteItem) {
    // e.g. search results of Kazumi rules, which have no covers
    return null;
  } else {
    image = CachedImageProvider(
      comic.cover,
      sourceKey: comic.sourceKey,
      cid: comic.id,
      recoverCover: true,
      preferLocalCover:
          preferLocal || comic is FavoriteItem || comic is WatchLaterItem,
    );
  }
  return image;
}

class ComicTile extends StatelessWidget {
  const ComicTile({
    super.key,
    required this.comic,
    this.enableLongPressed = true,
    this.badge,
    this.menuOptions,
    this.onTap,
    this.onLongPressed,
    this.heroID,
  });

  final Comic comic;

  final bool enableLongPressed;

  final String? badge;

  final List<MenuEntry>? menuOptions;

  final VoidCallback? onTap;

  final VoidCallback? onLongPressed;

  final int? heroID;

  void _onTap() {
    if (onTap != null) {
      onTap!();
      return;
    }
    App.mainNavigatorKey?.currentContext?.to(
      () => ComicPage(
        id: comic.id,
        sourceKey: comic.sourceKey,
        cover: comic.cover,
        coverProvider: _findImageProvider(comic),
        title: comic.title,
        heroID: heroID,
      ),
    );
  }

  void _onLongPressed(context) {
    if (onLongPressed != null) {
      onLongPressed!();
      return;
    }
    onLongPress(context);
  }

  void onLongPress(BuildContext context) {
    var renderBox = context.findRenderObject() as RenderBox;
    var size = renderBox.size;
    var location = renderBox.localToGlobal(
      Offset((size.width - 242) / 2, size.height / 2),
    );
    showMenu(location, context);
  }

  void onSecondaryTap(TapDownDetails details, BuildContext context) {
    showMenu(details.globalPosition, context);
  }

  MenuEntry _watchLaterEntry(BuildContext context) {
    var item = WatchLaterItem.fromComic(comic);
    var added = WatchLater().contains(item.id, item.type);
    return MenuEntry(
      isDelete: added,
      icon: added ? PhosphorIconsRegular.trash : PhosphorIconsRegular.clock,
      color: added ? Theme.of(context).colorScheme.error : null,
      text: added ? 'Delete from Watch Later'.tl : 'Watch Later'.tl,
      onClick: () => toggleWatchLater(item),
    );
  }

  void showMenu(Offset location, BuildContext context) {
    final watchLater = _watchLaterEntry(context);
    final extra = menuOptions ?? const <MenuEntry>[];
    showMenuX(
      App.rootContext,
      location,
      [
        MenuEntry(
          icon: PhosphorIconsRegular.bookOpenText,
          text: 'Details'.tl,
          onClick: () {
            App.mainNavigatorKey?.currentContext?.to(
              () => ComicPage(
                id: comic.id,
                sourceKey: comic.sourceKey,
                cover: comic.cover,
                coverProvider: _findImageProvider(comic),
                title: comic.title,
              ),
            );
          },
        ),
        MenuEntry(
          icon: PhosphorIconsRegular.copy,
          text: 'Copy Title'.tl,
          onClick: () {
            Clipboard.setData(ClipboardData(text: comic.title));
            App.rootContext.showMessage(kind: ToastKind.success, message: 'Title copied'.tl);
          },
        ),
        MenuEntry(
          icon: PhosphorIconsRegular.shootingStar,
          text: 'Add to favorites'.tl,
          onClick: () {
            addFavorite([comic]);
          },
        ),
        if (!watchLater.isDelete) watchLater,
        if (comic is History || !ComicType.fromKey(comic.sourceKey).isBangumi)
          MenuEntry(
            icon: PhosphorIconsRegular.prohibit,
            text: 'Block'.tl,
            onClick: () => block(context),
          ),
        ...extra.where((entry) => !entry.isDelete),
        if (watchLater.isDelete) watchLater,
        ...extra.where((entry) => entry.isDelete),
      ],
      title: comic.title,
    );
  }

  @override
  Widget build(BuildContext context) {
    var type = appdata.settings['comicDisplayMode'];

    Widget child = type == 'detailed'
        ? _buildDetailedMode(context)
        : _buildBriefMode(context);

    var isFavorite = appdata.settings['showFavoriteStatusOnTile']
        ? LocalFavoritesManager()
            .isExist(comic.id, ComicType.fromKey(comic.sourceKey))
        : false;
    var history = appdata.settings['showHistoryStatusOnTile']
        ? HistoryManager().find(comic.id, ComicType(comic.sourceKey.hashCode))
        : null;
    if (history?.page == 0 && history?.isVideo != true) {
      history!.page = 1;
    }

    if (!isFavorite && history == null) {
      return child;
    }

    return Stack(
      children: [
        Positioned.fill(
          child: child,
        ),
        Positioned(
          left: type == 'detailed' ? 16 : 6,
          top: 8,
          child: Container(
            height: 22,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            clipBehavior: Clip.antiAlias,
            child: Row(
              children: [
                if (isFavorite)
                  Container(
                    height: 22,
                    width: 22,
                    color: context.colorScheme.primary,
                    child: Icon(
                      PhosphorIconsFill.bookmarkSimple,
                      size: 14,
                      color: context.colorScheme.onPrimary,
                    ),
                  ),
                if (history != null)
                  Container(
                    height: 22,
                    color: context.colorScheme.tertiary,
                    constraints: const BoxConstraints(minWidth: 22),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: CustomPaint(
                      painter: _ReadingHistoryPainter(
                        history.page,
                        history.maxPage,
                        context.colorScheme.onTertiary,
                      ),
                    ),
                  )
              ],
            ),
          ),
        )
      ],
    );
  }

  Widget buildImage(BuildContext context) {
    var image = _findImageProvider(comic);
    if (image == null) {
      return const SizedBox();
    }
    return FallbackImage(
      image: image,
      fallback: _historyCoverFallback(comic),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
    );
  }

  Widget _buildDetailedMode(BuildContext context) {
    return LayoutBuilder(builder: (context, constrains) {
      final height = constrains.maxHeight - 16 -
          152 * (MediaQuery.textScalerOf(context).scale(16) / 16 - 1);

      Widget image = Container(
        width: height * 0.68,
        height: height,
        decoration: BoxDecoration(
          color: context.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        clipBehavior: Clip.antiAlias,
        child: buildImage(context),
      );

      if (heroID != null) {
        image = Hero(
          tag: "cover$heroID",
          child: image,
        );
      }

      return InkWell(
        hoverColor: context.colorScheme.onSurface.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: _onTap,
        onLongPress: enableLongPressed ? () => _onLongPressed(context) : null,
        onSecondaryTapDown: (detail) => onSecondaryTap(detail, context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              image,
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: _ComicDescription(
                  title: comic.maxPage == null ||
                          (comic is History && (comic as History).isVideo)
                      ? comic.title.replaceAll("\n", "")
                      : "[${comic.maxPage}P]${comic.title.replaceAll("\n", "")}",
                  subtitle: comic.subtitle ?? '',
                  comic: comic,
                  badge: ComicType.fromKey(comic.sourceKey).isBangumi
                      ? ComicType.bangumi.sourceName
                      : badge ?? comic.language,
                  tags: comic.tags,
                  maxLines: 2,
                  enableTranslate:
                      ComicSource.find(comic.sourceKey)?.enableTagsTranslate ??
                          false,
                  rating: comic.stars,
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildBriefMode(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        Widget image = Container(
          decoration: BoxDecoration(
            color: context.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          clipBehavior: Clip.antiAlias,
          child: buildImage(context),
        );

        if (heroID != null) {
          image = Hero(
            tag: "cover$heroID",
            child: image,
          );
        }

        return InkWell(
          hoverColor: context.colorScheme.onSurface.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: _onTap,
          onLongPress: enableLongPressed ? () => _onLongPressed(context) : null,
          onSecondaryTapDown: (detail) => onSecondaryTap(detail, context),
          child: Column(
            children: [
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: image,
                    ),
                    if ((badge ?? comic.language)?.isNotEmpty == true)
                      Positioned(
                        top: 4,
                        right: 4,
                        child: AppBadge(
                          badge ?? comic.language!,
                          backgroundColor: MediaOverlayColors.scrim,
                          foregroundColor: MediaOverlayColors.content,
                        ),
                      ),
                    Positioned.fill(
                      top: (badge ?? comic.language)?.isNotEmpty == true
                          ? MediaQuery.textScalerOf(context).scale(18) + 12
                          : AppSpacing.xs,
                      left: AppSpacing.xs,
                      right: AppSpacing.xs,
                      bottom: AppSpacing.xs,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.bottomRight,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: math.max(0, constraints.maxWidth - 20),
                          ),
                          child: _CoverCaption(comic: comic),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 6, 2, 0),
                child: Text(
                  comic.title.replaceAll('\n', ''),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: ts.s14.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ).paddingHorizontal(6).paddingVertical(8),
        );
      },
    );
  }

  List<String> _splitText(String text) {
    // split text by comma, brackets
    var words = <String>[];
    var buffer = StringBuffer();
    var inBracket = false;
    String? prevBracket;
    for (var i = 0; i < text.length; i++) {
      var c = text[i];
      if (c == '[' || c == '(') {
        if (inBracket) {
          buffer.write(c);
        } else {
          if (buffer.isNotEmpty) {
            words.add(buffer.toString().trim());
            buffer.clear();
          }
          inBracket = true;
          prevBracket = c;
        }
      } else if (c == ']' || c == ')') {
        if (prevBracket == '[' && c == ']' || prevBracket == '(' && c == ')') {
          if (buffer.isNotEmpty) {
            words.add(buffer.toString().trim());
            buffer.clear();
          }
          inBracket = false;
        } else {
          buffer.write(c);
        }
      } else if (c == ',') {
        if (inBracket) {
          buffer.write(c);
        } else {
          words.add(buffer.toString().trim());
          buffer.clear();
        }
      } else {
        buffer.write(c);
      }
    }
    if (buffer.isNotEmpty) {
      words.add(buffer.toString().trim());
    }
    words.removeWhere((element) => element == "");
    words = words.toSet().toList();
    return words;
  }

  void block(BuildContext comicTileContext) {
    showDialog(
      context: App.rootContext,
      builder: (context) {
        var words = <String>[];
        var all = <String>[];
        all.addAll(_splitText(comic.title));
        if (comic.subtitle != null && comic.subtitle != "") {
          all.add(comic.subtitle!);
        }
        all.addAll(comic.tags ?? []);
        return StatefulBuilder(builder: (context, setState) {
          return ContentDialog(
            title: 'Block'.tl,
            content: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: math.min(400, context.height - 136),
              ),
              child: SingleChildScrollView(
                child: Wrap(
                  runSpacing: 8,
                  spacing: 8,
                  children: [
                    for (var word in all)
                      FilterChip(
                        label: Text(
                          (comic.tags?.contains(word) ?? false)
                              ? word.translateTagIfNeed
                              : word,
                        ),
                        selected: words.contains(word),
                        onSelected: (_) {
                          setState(() {
                            if (!words.contains(word)) {
                              words.add(word);
                            } else {
                              words.remove(word);
                            }
                          });
                        },
                      ),
                  ],
                ),
              ).paddingHorizontal(16),
            ),
            actions: [
              FilledButton(
                onPressed: () {
                  context.pop();
                  appdata.settings['blockedWords'] = <String>{
                    ...(appdata.settings['blockedWords'] as List).whereType<String>(),
                    ...words.where((word) => word.trim().isNotEmpty),
                  }.toList();
                  appdata.saveData();
                  context.showMessage(message: 'Blocked'.tl);
                  if (comic is History) {
                    HistoryManager().refreshBlockedItems();
                  } else if (comicTileContext.mounted) {
                    comicTileContext.findAncestorStateOfType<_SliverGridComicsState>()?.update();
                  }
                },
                child: Text('Block'.tl),
              ),
            ],
          );
        });
      },
    );
  }
}

Widget _cardDescription(Comic comic, Widget Function(String) build) {
  final store = ComicSource.find(comic.sourceKey)?.cardLikes;
  if (store == null || (comic.description.isNotEmpty && !comic.description.endsWith(' likes'))) {
    return build(comic.description);
  }
  return ComicCardCount(key: ObjectKey(comic), comic: comic, store: store, builder: build);
}

class _CoverCaption extends StatelessWidget {
  const _CoverCaption({required this.comic});

  final Comic comic;

  @override
  Widget build(BuildContext context) {
    return _cardDescription(comic, (text) => _caption(context, text));
  }

  Widget _caption(BuildContext context, String description) {
    final lines = (description.isNotEmpty
            ? description.replaceAll('|', '\n')
            : comic.subtitle?.replaceAll('\n', ' ') ?? '')
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .take(3);
    if (lines.isEmpty) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.bottomRight,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: MediaQuery.highContrastOf(context)
              ? Colors.black
              : MediaOverlayColors.scrim,
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final line in lines)
                Text(
                  line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ts.s12.copyWith(
                    color: MediaOverlayColors.content,
                    height: 1.25,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ComicDescription extends StatelessWidget {
  const _ComicDescription({
    required this.title,
    required this.subtitle,
    required this.comic,
    required this.enableTranslate,
    this.badge,
    this.maxLines = 2,
    this.tags,
    this.rating,
  });

  final String title;
  final String subtitle;
  final Comic comic;
  final String? badge;
  final List<String>? tags;
  final int maxLines;
  final bool enableTranslate;
  final double? rating;

  @override
  Widget build(BuildContext context) {
    final tags = this.tags;
    var enableTranslate =
        App.locale.languageCode == 'zh' && this.enableTranslate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          title.trim(),
          style: ts.s16.copyWith(fontWeight: FontWeight.w600),
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          softWrap: true,
        ),
        if (subtitle != "")
          Text(
            subtitle,
            style: ts.s14.copyWith(color: context.colorScheme.onSurfaceVariant),
            maxLines: 1,
            softWrap: true,
            overflow: TextOverflow.ellipsis,
          ),
        const SizedBox(height: 4),
        if (tags != null && tags.isNotEmpty)
          Expanded(
            child: LayoutBuilder(builder: (context, constraints) {
              final tagHeight = MediaQuery.textScalerOf(context).scale(17) + 4;
              if (constraints.maxHeight < tagHeight) {
                return Container();
              }
              int cnt = ((constraints.maxHeight - tagHeight) / (tagHeight + 3)).floor();
              return Container(
                clipBehavior: Clip.antiAlias,
                height: tagHeight + cnt * (tagHeight + 3),
                width: double.infinity,
                decoration: const BoxDecoration(),
                child: Wrap(
                  runAlignment: WrapAlignment.start,
                  clipBehavior: Clip.antiAlias,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 4,
                  runSpacing: 3,
                  children: [
                    for (final s in tags.where((tag) => tag.trim().isNotEmpty).take(
                      (cnt + 1) * (constraints.maxWidth / 20).ceil(),
                    ))
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2,
                        ),
                        constraints: BoxConstraints(
                          minHeight: 21,
                          maxWidth: constraints.maxWidth * 0.45,
                        ),
                        decoration: BoxDecoration(
                          color: context.colorScheme.surfaceContainer,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        child: Center(
                          widthFactor: 1,
                          child: Text(
                            enableTranslate
                                ? TagsTranslation.translateTag(s)
                                : s.split(':').last,
                            style: ts.s12.copyWith(
                              color: context.colorScheme.onSurfaceVariant,
                            ),
                            softWrap: true,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                        ),
                      ),
                  ],
                ),
              ).toAlign(Alignment.topCenter);
            }),
          )
        else
          const Spacer(),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (rating != null) StarRating(value: rating!, size: 18),
                  _cardDescription(comic, (description) => Text(
                    description,
                    style: ts.s12.copyWith(
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                    maxLines: (tags == null || tags.isEmpty) ? 3 : 2,
                    overflow: TextOverflow.ellipsis,
                  )),
                ],
              ),
            ),
            if (badge != null && badge!.isNotEmpty)
              AppBadge(
                "${badge![0].toUpperCase()}${badge!.substring(1).toLowerCase()}",
              ),
          ],
        )
      ],
    );
  }
}

class _ReadingHistoryPainter extends CustomPainter {
  final int page;
  final int? maxPage;

  final Color foreground;

  const _ReadingHistoryPainter(this.page, this.maxPage, this.foreground);

  @override
  void paint(Canvas canvas, Size size) {
    if (maxPage == null) {
      // 在中央绘制page
      final textPainter = TextPainter(
        text: TextSpan(
          text: "$page",
          style: TextStyle(
            fontSize: size.width * 0.8,
            color: foreground,
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      textPainter.layout();
      textPainter.paint(
          canvas,
          Offset((size.width - textPainter.width) / 2,
              (size.height - textPainter.height) / 2));
    } else if (page == maxPage) {
      // 在中央绘制勾
      final paint = Paint()
        ..color = foreground
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke;
      canvas.drawLine(Offset(size.width * 0.2, size.height * 0.5),
          Offset(size.width * 0.45, size.height * 0.75), paint);
      canvas.drawLine(Offset(size.width * 0.45, size.height * 0.75),
          Offset(size.width * 0.85, size.height * 0.3), paint);
    } else {
      // 在左上角绘制page, 在右下角绘制maxPage
      final textPainter = TextPainter(
        text: TextSpan(
          text: "$page",
          style: TextStyle(
            fontSize: size.width * 0.8,
            color: foreground,
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      textPainter.layout();
      textPainter.paint(canvas, const Offset(0, 0));
      final textPainter2 = TextPainter(
        text: TextSpan(
          text: "/$maxPage",
          style: TextStyle(
            fontSize: size.width * 0.5,
            color: foreground,
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      textPainter2.layout();
      textPainter2.paint(
          canvas,
          Offset(size.width - textPainter2.width,
              size.height - textPainter2.height));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return oldDelegate is! _ReadingHistoryPainter ||
        oldDelegate.page != page ||
        oldDelegate.maxPage != maxPage ||
        oldDelegate.foreground != foreground;
  }
}

class SliverGridComics extends StatefulWidget {
  const SliverGridComics(
      {super.key,
      required this.comics,
      this.onLastItemBuild,
      this.badgeBuilder,
      this.menuBuilder,
      this.onTap,
      this.onLongPressed,
      this.selections});

  final List<Comic> comics;

  final Map<Comic, bool>? selections;

  final void Function()? onLastItemBuild;

  final String? Function(Comic)? badgeBuilder;

  final List<MenuEntry> Function(Comic)? menuBuilder;

  final void Function(Comic, int heroID)? onTap;

  final void Function(Comic, int heroID)? onLongPressed;

  @override
  State<SliverGridComics> createState() => _SliverGridComicsState();
}

class _SliverGridComicsState extends State<SliverGridComics> {
  List<Comic> comics = [];
  List<int> heroIDs = [];

  static int _nextHeroID = 0;

  void generateHeroID() {
    heroIDs.clear();
    for (var i = 0; i < comics.length; i++) {
      heroIDs.add(_nextHeroID++);
    }
  }

  @override
  void didUpdateWidget(covariant SliverGridComics oldWidget) {
    // History equality ignores refreshed metadata and playback progress.
    if (!comics.isEqualTo(widget.comics) ||
        (comics.firstOrNull is History && !identical(oldWidget.comics, widget.comics))) {
      comics.clear();
      for (var comic in widget.comics) {
        if (isBlocked(comic) == null) {
          comics.add(comic);
        }
      }
      generateHeroID();
    }
    super.didUpdateWidget(oldWidget);
  }

  @override
  void initState() {
    for (var comic in widget.comics) {
      if (isBlocked(comic) == null) {
        comics.add(comic);
      }
    }
    generateHeroID();
    HistoryManager().addListener(update);
    super.initState();
  }

  @override
  void dispose() {
    HistoryManager().removeListener(update);
    super.dispose();
  }

  void update() {
    setState(() {
      comics.clear();
      for (var comic in widget.comics) {
        if (isBlocked(comic) == null) {
          comics.add(comic);
        }
      }
      if (heroIDs.length != comics.length) generateHeroID();
    });
  }

  @override
  Widget build(BuildContext context) {
    return _SliverGridComics(
      comics: comics,
      heroIDs: heroIDs,
      selection: widget.selections,
      onLastItemBuild: widget.onLastItemBuild,
      badgeBuilder: widget.badgeBuilder,
      menuBuilder: widget.menuBuilder,
      onTap: widget.onTap,
      onLongPressed: widget.onLongPressed,
    );
  }
}

class _SliverGridComics extends StatelessWidget {
  const _SliverGridComics({
    required this.comics,
    required this.heroIDs,
    this.onLastItemBuild,
    this.badgeBuilder,
    this.menuBuilder,
    this.onTap,
    this.onLongPressed,
    this.selection,
  });

  final List<Comic> comics;

  final List<int> heroIDs;

  final Map<Comic, bool>? selection;

  final void Function()? onLastItemBuild;

  final String? Function(Comic)? badgeBuilder;

  final List<MenuEntry> Function(Comic)? menuBuilder;

  final void Function(Comic, int heroID)? onTap;

  final void Function(Comic, int heroID)? onLongPressed;

  @override
  Widget build(BuildContext context) {
    return SliverGrid(
      delegate: SliverChildBuilderDelegate((context, index) {
        if (index == comics.length - 1) {
          onLastItemBuild?.call();
        }
        var badge = badgeBuilder?.call(comics[index]);
        var isSelected = selection == null
            ? false
            : selection![comics[index]] ?? false;
        var comic = ComicTile(
          comic: comics[index],
          badge: ComicType.fromKey(comics[index].sourceKey).isBangumi
              ? ComicType.bangumi.sourceName
              : badge,
          menuOptions: menuBuilder?.call(comics[index]),
          onTap: onTap != null
              ? () => onTap!(comics[index], heroIDs[index])
              : null,
          onLongPressed: onLongPressed != null
              ? () => onLongPressed!(comics[index], heroIDs[index])
              : null,
          heroID: heroIDs[index],
        );
        if (selection == null) {
          return comic;
        }
        return Padding(
          key: ValueKey(comics[index].id),
          padding: const EdgeInsets.all(4),
          child: Stack(
            fit: StackFit.expand,
            children: [
              comic,
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedContainer(
                    duration: AppDuration.motion(context, AppDuration.feedback),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? context.colorScheme.primaryContainer.withValues(
                              alpha: 0.35,
                            )
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: isSelected
                        ? Align(
                            alignment: Alignment.topRight,
                            child: Icon(
                              PhosphorIconsFill.checkCircle,
                              color: context.colorScheme.primary,
                            ).padding(const EdgeInsets.all(8)),
                          )
                        : null,
                  ),
                ),
              ),
            ],
          ),
        );
      }, childCount: comics.length),
      gridDelegate: SliverGridDelegateWithComics(textScaler: MediaQuery.textScalerOf(context)),
    );
  }
}

String mediaSelectionTitle(int comics, int videos) {
  final label = videos > 0 && comics == 0
      ? 'Selected @c anime'
      : comics > 0 && videos == 0
          ? 'Selected @c comics'
          : 'Selected @c items';
  return label.tlParams({'c': comics + videos});
}

String selectedWorksTitle(Iterable<Comic> items) {
  int comics = 0, videos = 0;
  for (final item in items) {
    final type = ComicType.fromKey(item.sourceKey);
    final video = switch (item) {
      History h => h.isVideo,
      LocalComic local => local.isVideo,
      _ when type == ComicType.local => LocalManager().find(item.id, type)?.isVideo ?? false,
      _ => type.isBangumi || type.comicSource?.isVideoSource == true,
    };
    if (video) {
      videos++;
    } else {
      comics++;
    }
  }
  return mediaSelectionTitle(comics, videos);
}

/// return the first blocked keyword, or null if not blocked
String? isBlocked(Comic item) {
  for (var word in appdata.settings['blockedWords']) {
    if (word is! String || word.trim().isEmpty) continue;
    if (item.title.contains(word)) {
      return word;
    }
    if (item.subtitle?.contains(word) ?? false) {
      return word;
    }
    if (item.description.contains(word)) {
      return word;
    }
    for (var tag in item.tags ?? <String>[]) {
      if (tag == word) {
        return word;
      }
      if (tag.contains(':')) {
        tag = tag.split(':')[1];
        if (tag == word) {
          return word;
        }
      }
    }
  }
  return null;
}

class ComicList extends StatefulWidget {
  const ComicList({
    super.key,
    this.loadPage,
    this.loadNext,
    this.leadingSliver,
    this.trailingSliver,
    this.errorLeading,
    this.menuBuilder,
    this.controller,
    this.refreshHandlerCallback,
    this.enablePageStorage = false,
    this.loadingFooter = const SliverListFooter.loading(),
    this.emptyText,
    this.emptyAction,
  });

  final String? emptyText;

  final Widget? emptyAction;

  final Future<Res<List<Comic>>> Function(int page)? loadPage;

  final Future<Res<List<Comic>>> Function(String? next)? loadNext;

  final Widget? leadingSliver;

  final Widget? trailingSliver;

  final Widget? errorLeading;

  final List<MenuEntry> Function(Comic)? menuBuilder;

  final ScrollController? controller;

  final void Function(VoidCallback c)? refreshHandlerCallback;

  final bool enablePageStorage;
  final Widget loadingFooter;

  @override
  State<ComicList> createState() => ComicListState();
}

class ComicListState extends State<ComicList> {
  late final pager = ComicPager(loadPage: widget.loadPage, loadNext: widget.loadNext)
    ..addListener(_changed);

  /// The page shown in paging mode.
  int _page = 1;
  int get sessionPage => _page;

  @override
  void initState() {
    super.initState();
    final page = RestoredLocation.takeField(context, 'listPage');
    if (page is int && page > 1 && page <= 10000) _page = page;
  }

  late bool enablePageStorage = widget.enablePageStorage;

  int? get _maxPage => pager.maxPage;
  String? get _error => pager.error;

  void _changed() {
    if (mounted) {
      setState(() {});
      storeState();
    }
  }

  void storeState() {
    // A page may finish loading after the list was closed.
    if (enablePageStorage && mounted) {
      PageStorage.of(context).writeState(context, {...pager.state, 'page': _page});
    }
  }

  void refresh() {
    _page = 1;
    pager.refresh();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    var state = PageStorage.of(context).readState(context);
    if (state is Map<String, dynamic> && enablePageStorage) {
      pager.restore(state);
      _page = state['page'] ?? 1;
    }
    widget.refreshHandlerCallback?.call(refresh);
  }

  @override
  void dispose() {
    pager.removeListener(_changed);
    super.dispose();
  }

  void remove(Comic c) => pager.remove(c, near: _page);

  void _goTo(int page) {
    pager.clearError();
    setState(() => _page = page);
  }

  Widget _buildPageSelector() {
    return Row(
      children: [
        IconButton.filledTonal(
          onPressed: _page > 1
              ? () => _goTo(_page - 1)
              : null,
          tooltip: "Back".tl,
          icon: const Icon(PhosphorIconsRegular.caretLeft),
        ),
        Expanded(
          child: Center(
            child: Material(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(AppRadius.pill),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.pill),
                onTap: () {
                  String value = '';
                  showDialog(
                    context: App.rootContext,
                    builder: (context) {
                      return ContentDialog(
                        title: "Jump to page".tl,
                        content: TextField(
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: "Page".tl,
                          ),
                          inputFormatters: <TextInputFormatter>[
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          onChanged: (v) {
                            value = v;
                          },
                        ).paddingHorizontal(16),
                        actions: [
                          FilledButton(
                            onPressed: () {
                              Navigator.of(context).pop();
                              var page = int.tryParse(value);
                              if (page == null) {
                                context.showMessage(kind: ToastKind.warning, message: "Invalid page".tl);
                              } else {
                                if (page > 0 &&
                                    (_maxPage == null || page <= _maxPage!)) {
                                  _goTo(page);
                                } else {
                                  context.showMessage(
                                      kind: ToastKind.warning,
                                      message: "Invalid page".tl);
                                }
                              }
                            },
                            child: Text("Jump".tl),
                          ),
                        ],
                      );
                    },
                  );
                },
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Text("Page $_page / ${_maxPage ?? '?'}"),
                ),
              ),
            ),
          ),
        ),
        IconButton.filledTonal(
          onPressed: _page < (_maxPage ?? (_page + 1))
              ? () => _goTo(_page + 1)
              : null,
          tooltip: "Next".tl,
          icon: const Icon(PhosphorIconsRegular.caretRight),
        ),
      ],
    ).paddingVertical(8).paddingHorizontal(16);
  }

  Widget _buildSliverPageSelector() {
    return SliverToBoxAdapter(
      child: _buildPageSelector(),
    );
  }

  @override
  Widget build(BuildContext context) {
    var type = appdata.settings['comicListDisplayMode'];
    return type == 'paging' ? buildPagingMode() : buildContinuousMode();
  }

  Widget _buildEmptySliver() {
    return SliverFillRemaining(
      hasScrollBody: false,
      child: AppEmptyView(
        text: widget.emptyText ?? "Nothing here".tl,
        action: widget.emptyAction,
      ),
    );
  }

  Widget buildPagingMode() {
    if (_error != null) {
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          _buildPageSelector(),
          Expanded(
            child: AppErrorView(
              withAppbar: false,
              message: _error!,
              cause: pager.errorCause,
              retry: pager.clearError,
            ),
          ),
        ],
      );
    }
    // A next-link source may end before the page asked for.
    if (pager.page(_page) == null && !pager.hasMore && _maxPage != null &&
        _page > _maxPage!) {
      _page = _maxPage! < 1 ? 1 : _maxPage!;
    }
    if (pager.page(_page) == null) {
      pager.load(_page);
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          const Expanded(
            child: ComicGridPlaceholder(),
          ),
        ],
      );
    }
    return SmoothCustomScrollView(
      key: enablePageStorage ? PageStorageKey('scroll$_page') : null,
      controller: widget.controller,
      slivers: [
        if (widget.leadingSliver != null) widget.leadingSliver!,
        if (_maxPage != 1) _buildSliverPageSelector(),
        if (_page == 1 && pager.page(_page)!.isEmpty)
          _buildEmptySliver()
        else
          SliverGridComics(
            comics: pager.page(_page) ?? const [],
            menuBuilder: widget.menuBuilder,
          ),
        if (pager.page(_page)!.length > 6 && _maxPage != 1)
          _buildSliverPageSelector(),
        if (widget.trailingSliver != null) widget.trailingSliver!,
      ],
    );
  }

  Widget buildContinuousMode() {
    if (_error != null && pager.loadedPages == 0) {
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          _buildPageSelector(),
          Expanded(
            child: AppErrorView(
              withAppbar: false,
              message: _error!,
              cause: pager.errorCause,
              retry: pager.clearError,
            ),
          ),
        ],
      );
    }
    if (pager.page(1) == null) {
      pager.load(1);
      return Column(
        children: [
          if (widget.errorLeading != null) widget.errorLeading!,
          const Expanded(
            child: ComicGridPlaceholder(),
          ),
        ],
      );
    }
    if (_error == null && pager.allEmpty && pager.hasMore) {
      pager.load(pager.loadedPages + 1);
    }
    return SmoothCustomScrollView(
      key: enablePageStorage ? PageStorageKey('scroll$_page') : null,
      controller: widget.controller,
      slivers: [
        if (widget.leadingSliver != null) widget.leadingSliver!,
        if (pager.allEmpty && !pager.hasMore)
          _buildEmptySliver()
        else
          SliverGridComics(
            comics: pager.all,
            menuBuilder: widget.menuBuilder,
            onLastItemBuild: () {
              if (_error == null && pager.hasMore) {
                pager.load(pager.loadedPages + 1);
              }
            },
          ),
        if (_error != null)
          SliverListFooter.error(
            message: _error!,
            cause: pager.errorCause,
            retry: () {
              pager.clearError();
              pager.load(pager.loadedPages + 1);
            },
          )
        else if (pager.hasMore)
          widget.loadingFooter,
        if (widget.trailingSliver != null) widget.trailingSliver!,
      ],
    );
  }
}

class StarRating extends StatelessWidget {
  const StarRating({
    super.key,
    required this.value,
    this.onTap,
    this.size = 20,
  });

  final double value; // 0-5

  final VoidCallback? onTap;

  final double size;

  @override
  Widget build(BuildContext context) {
    var interval = size * 0.1;
    var value = this.value;
    if (value.isNaN) {
      value = 0;
    }
    var child = SizedBox(
      height: size,
      width: size * 5 + interval * 4,
      child: Row(
        children: [
          for (var i = 0; i < 5; i++)
            _Star(
              value: (value - i).clamp(0.0, 1.0),
              size: size,
            ).paddingRight(i == 4 ? 0 : interval),
        ],
      ),
    );
    return onTap == null
        ? child
        : GestureDetector(
            onTap: onTap,
            child: child,
          );
  }
}

class _Star extends StatelessWidget {
  const _Star({required this.value, required this.size});

  final double value; // 0-1

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: [
          Icon(
            PhosphorIconsRegular.star,
            size: size,
            color: context.colorScheme.primary,
          ),
          ClipRect(
            clipper: _StarClipper(value),
            child: Icon(
              PhosphorIconsFill.star,
              size: size,
              color: context.colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _StarClipper extends CustomClipper<Rect> {
  final double value;

  _StarClipper(this.value);

  @override
  Rect getClip(Size size) {
    return Rect.fromLTWH(0, 0, size.width * value, size.height);
  }

  @override
  bool shouldReclip(covariant CustomClipper<Rect> oldClipper) {
    return oldClipper is! _StarClipper || oldClipper.value != value;
  }
}

class RatingWidget extends StatefulWidget {
  /// star number
  final int count;

  /// Max score
  final double maxRating;

  /// Current score value
  final double value;

  /// Star size
  final double size;

  /// Space between the stars
  final double padding;

  /// Whether the score can be modified by sliding
  final bool selectable;

  /// Callbacks when ratings change
  final ValueChanged<double> onRatingUpdate;

  const RatingWidget(
      {super.key,
      this.maxRating = 10.0,
      this.count = 5,
      this.value = 10.0,
      this.size = 20,
      required this.padding,
      this.selectable = false,
      required this.onRatingUpdate});

  @override
  State<RatingWidget> createState() => _RatingWidgetState();
}

class _RatingWidgetState extends State<RatingWidget> {
  double value = 10;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (PointerDownEvent event) {
        double x = event.localPosition.dx;
        if (x < 0) {
          x = 0;
        }
        pointValue(x);
      },
      onPointerMove: (PointerMoveEvent event) {
        double x = event.localPosition.dx;
        if (x < 0) {
          x = 0;
        }
        pointValue(x);
      },
      onPointerUp: (_) {},
      behavior: HitTestBehavior.deferToChild,
      child: buildRowRating(),
    );
  }

  pointValue(double dx) {
    if (!widget.selectable) {
      return;
    }
    if (dx >=
        widget.size * widget.count + widget.padding * (widget.count - 1)) {
      value = widget.maxRating;
    } else {
      for (double i = 1; i < widget.count + 1; i++) {
        if (dx > widget.size * i + widget.padding * (i - 1) &&
            dx < widget.size * i + widget.padding * i) {
          value = i * (widget.maxRating / widget.count);
          break;
        } else if (dx > widget.size * (i - 1) + widget.padding * (i - 1) &&
            dx < widget.size * i + widget.padding * i) {
          value = (dx - widget.padding * (i - 1)) /
              (widget.size * widget.count) *
              widget.maxRating;
          break;
        }
      }
    }
    if (value % 1 >= 0.5) {
      value = value ~/ 1 + 1;
    } else {
      value = (value ~/ 1).toDouble();
    }
    if (value < 0) {
      value = 0;
    } else if (value > 10) {
      value = 10;
    }
    setState(() {
      widget.onRatingUpdate(value);
    });
  }

  int fullStars() {
    return (value / (widget.maxRating / widget.count)).floor();
  }

  double star() {
    if (widget.count / fullStars() == widget.maxRating / value) {
      return 0;
    }
    return (value % (widget.maxRating / widget.count)) /
        (widget.maxRating / widget.count);
  }

  List<Widget> buildRow() {
    int full = fullStars();
    List<Widget> children = [];
    for (int i = 0; i < full; i++) {
      children.add(Icon(
        PhosphorIconsFill.star,
        size: widget.size,
        color: context.colorScheme.secondary,
      ));
      if (i < widget.count - 1) {
        children.add(
          SizedBox(
            width: widget.padding,
          ),
        );
      }
    }
    if (full < widget.count) {
      children.add(ClipRect(
        clipper: _SMClipper(rating: star() * widget.size),
        child: Icon(
          PhosphorIconsFill.star,
          size: widget.size,
          color: context.colorScheme.secondary,
        ),
      ));
    }

    return children;
  }

  List<Widget> buildNormalRow() {
    List<Widget> children = [];
    for (int i = 0; i < widget.count; i++) {
      children.add(Icon(
        PhosphorIconsRegular.star,
        size: widget.size,
        color: context.colorScheme.secondary,
      ));
      if (i < widget.count - 1) {
        children.add(SizedBox(
          width: widget.padding,
        ));
      }
    }
    return children;
  }

  Widget buildRowRating() {
    return Stack(
      children: <Widget>[
        Row(
          children: buildNormalRow(),
        ),
        Row(
          children: buildRow(),
        )
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    value = widget.value;
  }
}

class _SMClipper extends CustomClipper<Rect> {
  final double rating;

  _SMClipper({required this.rating});

  @override
  Rect getClip(Size size) {
    return Rect.fromLTRB(0.0, 0.0, rating, size.height);
  }

  @override
  bool shouldReclip(_SMClipper oldClipper) {
    return rating != oldClipper.rating;
  }
}

class SimpleComicTile extends StatelessWidget {
  static const coverWidth = 98.0;
  static const coverHeight = 136.0;

  const SimpleComicTile(
      {super.key, required this.comic, this.onTap, this.withTitle = false, this.heroID});

  final Comic comic;

  final void Function()? onTap;

  final bool withTitle;

  final int? heroID;

  @override
  Widget build(BuildContext context) {
    var image = _findImageProvider(comic);

    Widget child = image == null
        ? const SizedBox()
        : FallbackImage(
            image: image,
            fallback: _historyCoverFallback(comic),
            width: double.infinity,
            height: double.infinity,
            fit: BoxFit.cover,
          );

    child = Container(
      width: coverWidth,
      height: coverHeight,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.md),
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );

    if (heroID != null) {
      child = Hero(
        tag: "cover$heroID",
        child: child,
      );
    }

    child = Material(
      borderRadius: BorderRadius.circular(AppRadius.md),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap ??
            () {
              context.to(
                () => ComicPage(
                  id: comic.id,
                  sourceKey: comic.sourceKey,
                  cover: comic.cover,
                  coverProvider: _findImageProvider(comic),
                  title: comic.title,
                  heroID: heroID,
                ),
              );
            },
        child: child,
      ),
    );

    if (withTitle) {
      child = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          child,
          const SizedBox(height: 4),
          SizedBox(
            width: 92,
            child: Center(
              child: Text(
                comic.title.replaceAll('\n', ''),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      );
    }

    return child;
  }
}
