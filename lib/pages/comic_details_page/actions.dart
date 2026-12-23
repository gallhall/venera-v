part of 'comic_page.dart';

abstract mixin class _ComicPageActions {
  void update();

  /// Provided by the page's State; undo can fire after the page is closed.
  bool get mounted;

  ComicDetails get comic;

  ComicSource get comicSource => ComicSource.find(comic.sourceKey)!;

  History? get history;

  bool isLiking = false;

  bool isLiked = false;

  void likeOrUnlike() async {
    if (isLiking) return;
    isLiking = true;
    update();
    var res = await comicSource.likeOrUnlikeComic!(comic.id, isLiked);
    if (res.error) {
      App.rootContext.showMessage(message: res.errorMessage!);
    } else {
      isLiked = !isLiked;
      comicSource.cardLikes?.publish(comic.id, comic.displayedLikes(isLiked));
    }
    isLiking = false;
    update();
  }

  /// whether the comic is added to local favorite
  bool isAddToLocalFav = false;

  /// whether the comic is favorite on the server
  bool isFavorite = false;

  FavoriteItem _toFavoriteItem() {
    var tags = <String>[];
    for (var e in comic.tags.entries) {
      tags.addAll(e.value.map((tag) => '${e.key}:$tag'));
    }
    return FavoriteItem(
      id: comic.id,
      name: comic.title,
      coverPath: comic.cover,
      author: comic.subTitle ?? comic.uploader ?? '',
      type: comic.comicType,
      tags: tags,
    );
  }

  void openFavPanel() {
    showSubPage(
      App.rootContext,
      _FavoritePanel(
        cid: comic.id,
        type: comic.comicType,
        isFavorite: isFavorite,
        onFavorite: (local, network) {
          if (!mounted) {
            return;
          }
          if (network != null) {
            isFavorite = network;
          }
          if (local != null) {
            isAddToLocalFav = local;
          }
          update();
        },
        favoriteItem: _toFavoriteItem(),
        updateTime: comic.findUpdateTime(),
      ),
    );
  }

  bool get isWatchLater => WatchLater().contains(comic.id, comic.comicType);

  void toggleWatchLater() {
    watch_later.toggleWatchLater(WatchLaterItem(
      id: comic.id,
      type: comic.comicType,
      title: comic.title,
      subtitle: comic.subTitle ?? comic.uploader ?? '',
      cover: comic.cover,
    ));
  }

  void quickFavorite() {
    var folder = appdata.settings['quickFavorite'];
    if (folder is! String) {
      return;
    }
    LocalFavoritesManager().addComic(
      folder,
      _toFavoriteItem(),
      null,
      comic.findUpdateTime(),
    );
    isAddToLocalFav = true;
    update();
    App.rootContext.showMessage(message: "Added".tl);
  }

  void share() {
    var text = comic.title;
    if (comic.url != null) {
      text += '\n${comic.url}';
    }
    Share.shareText(text);
  }

  /// read the comic
  ///
  /// [ep] the episode number, start from 1
  ///
  /// [page] the page number, start from 1
  ///
  /// [group] the chapter group number, start from 1
  void read([int? ep, int? page, int? group]) {
    if (comicSource.isVideoSource) {
      App.rootContext
          .to(
            () => VideoPlayerPage(
              sourceKey: comic.sourceKey,
              details: comic,
              initialEp: ep,
              initialGroup: group,
              history: history,
            ),
          )
          .then((_) => onReadEnd());
      return;
    }
    App.rootContext
        .to(
      () => Reader(
        type: comic.comicType,
        cid: comic.id,
        name: comic.title,
        chapters: comic.chapters,
        initialChapter: ep,
        initialPage: page,
        initialChapterGroup: group,
        history: history ?? History.fromModel(model: comic, ep: 0, page: 0),
        author: comic.findAuthor() ?? '',
        tags: comic.plainTags,
      )
    )
        .then((_) {
      onReadEnd();
    });
  }

  void continueRead() {
    var ep = history?.ep ?? 1;
    var page = history?.page ?? 1;
    var group = history?.group ?? 1;
    read(ep, page, group);
  }

  void onReadEnd();

  void download() async {
    if (comicSource.isVideoSource) return downloadVideo();
    if (DownloadQueue().isDownloading(comic.id, comic.comicType)) {
      App.rootContext.showMessage(message: "The comic is downloading".tl);
      return;
    }
    if (comic.chapters == null &&
        LocalManager().isDownloaded(comic.id, comic.comicType, 0)) {
      App.rootContext.showMessage(message: "The comic is downloaded".tl);
      return;
    }

    if (comicSource.archiveDownloader != null &&
        LocalManager().find(comic.id, comic.comicType) == null) {
      final method = await showOptionsSheet<int>(
        App.rootContext,
        title: "Download".tl,
        options: {-1: "Normal".tl, 0: "Archive".tl},
        selected: -1,
      );
      if (method == null) {
        return;
      }
      if (method == 0) {
        final loading = showLoadingDialog(App.rootContext, allowCancel: false);
        final result = await comicSource.archiveDownloader!.getArchives(comic.id);
        loading.close();
        if (result.error) {
          App.rootContext.showMessage(message: result.errorMessage!);
          return;
        }
        final archives = result.data;
        final selected = await showOptionsSheet<int>(
          App.rootContext,
          title: "Archive".tl,
          options: {
            for (int i = 0; i < archives.length; i++)
              i: "${archives[i].title}\n${archives[i].description}",
          },
        );
        if (selected == null) {
          return;
        }
        final gettingLink = showLoadingDialog(App.rootContext, allowCancel: false);
        final res = await comicSource.archiveDownloader!.getDownloadUrl(
          comic.id, archives[selected].id);
        gettingLink.close();
        if (res.error) {
          App.rootContext.showMessage(message: res.errorMessage!);
        } else if (res.data.isNotEmpty) {
          DownloadQueue().add(ArchiveDownloadTask(res.data, comic));
          App.rootContext.showMessage(message: "Download started".tl);
        }
        return;
      }
    }

    if (comic.chapters == null) {
      DownloadQueue().add(ImagesDownloadTask(
        source: comicSource,
        comicId: comic.id,
        comic: comic,
      ));
    } else {
      List<int>? selected;
      var downloaded = <int>[];
      var localComic = LocalManager().find(comic.id, comic.comicType);
      if (localComic != null) {
        for (int i = 0; i < comic.chapters!.length; i++) {
          if (localComic.downloadedChapters
              .contains(comic.chapters!.ids.elementAt(i))) {
            downloaded.add(i);
          }
        }
      }
      await showSubPage(
        App.rootContext,
        _SelectDownloadChapter(
          comic.chapters!.titles.toList(),
          (v) => selected = v,
          downloaded,
        ),
      );
      if (selected == null) return;
      DownloadQueue().add(ImagesDownloadTask(
        source: comicSource,
        comicId: comic.id,
        comic: comic,
        chapters: selected!.map((i) {
          return comic.chapters!.ids.elementAt(i);
        }).toList(),
      ));
    }
    App.rootContext.showMessage(message: "Download started".tl);
    update();
  }

  Future<void> downloadVideo() async {
    if (await downloadVideoEpisodes(comicSource, comic)) update();
  }

  void onTapTag(String tag, String namespace) {
    var target = comicSource.handleClickTagEvent?.call(namespace, tag);
    var context = App.mainNavigatorKey!.currentContext!;
    target?.jump(context);
  }

  void showMoreActions() {
    var context = App.rootContext;
    showMenuX(
        context,
        Offset(
          context.width - 16,
          context.padding.top,
        ),
        [
          MenuEntry(
            icon: PhosphorIconsRegular.copy,
            text: "Copy Title".tl,
            onClick: () {
              Clipboard.setData(ClipboardData(text: comic.title));
              context.showMessage(message: "Copied".tl);
            },
          ),
          MenuEntry(
            icon: PhosphorIconsRegular.copy,
            text: "Copy ID".tl,
            onClick: () {
              Clipboard.setData(ClipboardData(text: comic.id));
              context.showMessage(message: "Copied".tl);
            },
          ),
          if (comic.url != null)
            MenuEntry(
              icon: PhosphorIconsRegular.link,
              text: "Copy URL".tl,
              onClick: () {
                Clipboard.setData(ClipboardData(text: comic.url!));
                context.showMessage(message: "Copied".tl);
              },
            ),
          if (comic.url != null)
            MenuEntry(
              icon: PhosphorIconsRegular.browser,
              text: "Open in Browser".tl,
              onClick: () {
                launchUrlString(comic.url!);
              },
            ),
        ], title: comic.title);
  }

  void showComments() {
    showSubPage(
      App.rootContext,
      CommentsPage(
        target: CommentTarget.comic(
          source: comicSource,
          comicId: comic.comicId,
          subId: comic.subId,
          title: comic.title,
        ),
      ),
    );
  }

  /// Links the comic or video to a Bangumi subject, or shows the subject.
  void openBangumi() async {
    await showSubPage(
      App.rootContext,
      BangumiPanel(
        sourceKey: comic.sourceKey,
        id: comic.id,
        title: comic.title,
        isVideo: comicSource.isVideoSource,
        chapters: comic.chapters,
        history: history,
      ),
    );
    update();
  }

  void starRating() {
    if (!comicSource.isLogged) {
      return;
    }
    var rating = 0.0;
    var isLoading = false;
    showDialog(
      context: App.rootContext,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => ContentDialog(
          title: "Rating".tl,
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              height: 100,
              child: Center(
                child: SizedBox(
                  width: 210,
                  child: Column(
                    children: [
                      const SizedBox(
                        height: 10,
                      ),
                      RatingWidget(
                        padding: 2,
                        onRatingUpdate: (value) => rating = value,
                        value: 1,
                        selectable: true,
                        size: 40,
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: isLoading ? null : () {
                          setState(() {
                            isLoading = true;
                          });
                          comicSource.starRatingFunc!(comic.id, rating.round())
                              .then((value) {
                            if (value.success) {
                              App.rootContext
                                  .showMessage(message: "Success".tl);
                              Navigator.of(dialogContext).pop();
                            } else {
                              App.rootContext
                                  .showMessage(message: value.errorMessage!);
                              setState(() {
                                isLoading = false;
                              });
                            }
                          });
                        },
                        child: LoadingButtonChild(
                          isLoading: isLoading,
                          color: context.colorScheme.onPrimary,
                          child: Text("Submit".tl),
                        ),
                      )
                    ],
                  ),
                ),
              ),
            )
          ]),
        ),
      ),
    );
  }
}
