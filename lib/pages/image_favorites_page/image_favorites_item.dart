part of 'image_favorites_page.dart';

class _ImageFavoritesItem extends StatefulWidget {
  const _ImageFavoritesItem({
    required this.imageFavoritesComic,
    required this.selectedImageFavorites,
    required this.addSelected,
    required this.multiSelectMode,
    required this.finalImageFavoritesComicList,
  });

  final ImageFavoritesComic imageFavoritesComic;
  final Function(ImageFavorite) addSelected;
  final Map<ImageFavorite, bool> selectedImageFavorites;
  final List<ImageFavoritesComic> finalImageFavoritesComicList;
  final bool multiSelectMode;

  @override
  State<_ImageFavoritesItem> createState() => _ImageFavoritesItemState();
}

class _ImageFavoritesItemState extends State<_ImageFavoritesItem> {
  late var imageFavorites = widget.imageFavoritesComic.images.toList();

  @override
  void didUpdateWidget(_ImageFavoritesItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageFavoritesComic != widget.imageFavoritesComic) {
      imageFavorites = widget.imageFavoritesComic.images.toList();
    }
  }

  void goComicInfo(ImageFavoritesComic comic) {
    App.mainNavigatorKey?.currentContext?.to(
      () => ComicPage(id: comic.id, sourceKey: comic.sourceKey),
    );
  }

  void goReaderPage(ImageFavoritesComic comic, int ep, int page) {
    App.rootContext.to(
      () => ReaderWithLoading(
        id: comic.id,
        sourceKey: comic.sourceKey,
        initialEp: ep,
        initialPage: page,
      ),
    );
  }

  void goPhotoView(ImageFavorite imageFavorite) {
    Navigator.of(App.rootContext).push(
      MaterialPageRoute(
        builder: (context) => ImageFavoritesPhotoView(
          comic: widget.imageFavoritesComic,
          imageFavorite: imageFavorite,
        ),
      ),
    );
  }

  void copyTitle() {
    Clipboard.setData(ClipboardData(text: widget.imageFavoritesComic.title));
    App.rootContext.showMessage(message: 'Copy the title successfully'.tl);
  }

  void onLongPress() {
    var renderBox = context.findRenderObject() as RenderBox;
    var size = renderBox.size;
    var location = renderBox.localToGlobal(
      Offset((size.width - 242) / 2, size.height / 2),
    );
    showMenu(location, context);
  }

  void onSecondaryTap(TapDownDetails details) {
    showMenu(details.globalPosition, context);
  }

  void showMenu(Offset location, BuildContext context) {
    showMenuX(App.rootContext, location, [
      MenuEntry(
        icon: PhosphorIconsRegular.bookOpenText,
        text: 'Details'.tl,
        onClick: () {
          goComicInfo(widget.imageFavoritesComic);
        },
      ),
      MenuEntry(
        icon: PhosphorIconsRegular.copy,
        text: 'Copy Title'.tl,
        onClick: () {
          copyTitle();
        },
      ),
      MenuEntry(
        icon: PhosphorIconsRegular.selectionAll,
        text: 'Select All'.tl,
        onClick: () {
          for (var ele in widget.imageFavoritesComic.images) {
            widget.addSelected(ele);
          }
        },
      ),
      MenuEntry(
        icon: PhosphorIconsRegular.article,
        text: 'Photo View'.tl,
        onClick: () {
          goPhotoView(widget.imageFavoritesComic.images.first);
        },
      ),
    ], title: widget.imageFavoritesComic.title);
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onSecondaryTapDown: onSecondaryTap,
        onLongPress: onLongPress,
        onTap: () {
          if (widget.multiSelectMode) {
            for (var ele in widget.imageFavoritesComic.images) {
              widget.addSelected(ele);
            }
          } else {
            // 单击跳转漫画详情
            goComicInfo(widget.imageFavoritesComic);
          }
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            buildTop(),
            SizedBox(
              height: 136 + MediaQuery.textScalerOf(context).scale(12) * 1.5,
              child: HorizontalCoverList(
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemBuilder: buildItem,
                  itemCount: imageFavorites.length,
                ),
              ),
            ).paddingHorizontal(8),
            buildBottom(),
          ],
        ),
      ),
    );
  }

  Widget buildItem(BuildContext context, int index) {
    var image = imageFavorites[index];
    bool isSelected = widget.selectedImageFavorites[image] ?? false;
    int curPage = image.page;
    String pageText = curPage == firstPage
        ? '@a Cover'.tlParams({"a": image.epName})
        : curPage.toString();

    return FavoriteImageTile(
      label: "${widget.imageFavoritesComic.title} $pageText",
      caption: pageText,
      selected: widget.multiSelectMode ? isSelected : null,
      onTap: () {
        // 单击去阅读页面, 跳转到当前点击的page
        if (widget.multiSelectMode) {
          widget.addSelected(image);
        } else {
          goReaderPage(widget.imageFavoritesComic, image.ep, curPage);
        }
      },
      onLongPress: () {
        goPhotoView(image);
      },
      child: Hero(
        tag: "${image.sourceKey}${image.ep}${image.page}",
        child: AnimatedImage(
          image: ImageFavoritesProvider(image),
          width: 96,
          height: 128,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
        ),
      ),
    ).paddingHorizontal(AppSpacing.xs);
  }

  Widget buildTop() {
    return Row(
      children: [
        Expanded(
          child: Text(
            widget.imageFavoritesComic.title,
            style: ts.s16.copyWith(fontWeight: FontWeight.w600),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 96),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: AppBadge(
              "${imageFavorites.length}/${widget.imageFavoritesComic.maxPageFromEp}",
            ),
          ),
        ),
      ],
    ).paddingHorizontal(AppSpacing.lg).paddingVertical(AppSpacing.md);
  }

  Widget buildBottom() {
    var enableTranslate = App.locale.languageCode == 'zh';
    String time = DateFormat(
      'yyyy-MM-dd',
    ).format(widget.imageFavoritesComic.time);
    List<String> tags = [];
    for (var tag in widget.imageFavoritesComic.tags) {
      var text = enableTranslate ? tag.translateTagsToCN : tag;
      if (text.contains(':')) {
        text = text.split(':').last;
      }
      tags.add(text);
      if (tags.length == 5) {
        break;
      }
    }
    var comicSource = ComicSource.find(widget.imageFavoritesComic.sourceKey);
    final style = ts.s12.copyWith(color: context.colorScheme.onSurfaceVariant);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.xs,
      children: [
        Text(
          "$time · ${comicSource?.name ?? 'Unknown'.tl}",
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
        if (tags.isNotEmpty)
          Text(
            tags
                .map((e) => enableTranslate ? e.translateTagsToCN : e)
                .join(" · "),
            style: style,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    ).paddingHorizontal(AppSpacing.lg).paddingBottom(AppSpacing.md);
  }
}

class FavoriteImageTile extends StatelessWidget {
  const FavoriteImageTile({
    super.key,
    required this.label,
    required this.caption,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.child,
  });

  final String label;
  final String caption;
  final bool? selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return Semantics(
      selected: selected,
      child: CoverButton.captioned(
        label: label,
        onTap: onTap,
        onLongPress: onLongPress,
        child: SizedBox(
          width: 96,
          child: Column(
            children: [
              Container(
                height: 128,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  color: colors.surfaceContainerHigh,
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    child,
                    if (selected != null)
                      PositionedDirectional(
                        top: 6,
                        end: 6,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: selected!
                                ? colors.primary
                                : MediaOverlayColors.scrim,
                            border: Border.all(
                              color: MediaOverlayColors.content,
                            ),
                          ),
                          child: SizedBox.square(
                            dimension: 22,
                            child: selected!
                                ? Icon(
                                    PhosphorIconsRegular.check,
                                    size: 16,
                                    color: colors.onPrimary,
                                  )
                                : null,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                caption,
                style: ts.s12.copyWith(
                  color: selected == true
                      ? colors.primary
                      : colors.onSurfaceVariant,
                  fontWeight: selected == true
                      ? FontWeight.w600
                      : FontWeight.w400,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
