part of 'reader.dart';

class ReaderWithLoading extends StatefulWidget {
  const ReaderWithLoading({
    super.key,
    required this.id,
    required this.sourceKey,
    this.initialEp,
    this.initialPage,
    this.initialGroup,
    this.position,
  });

  final String id;

  final String sourceKey;

  final int? initialEp;

  final int? initialPage;
  final int? initialGroup;
  final Duration? position;

  @override
  State<ReaderWithLoading> createState() => _ReaderWithLoadingState();
}

class _ReaderWithLoadingState
    extends LoadingState<ReaderWithLoading, ReaderProps> {
  @override
  Widget buildContent(BuildContext context, ReaderProps data) {
    if (data.localVideo != null) {
      return data.localVideo!.videoPlayer(
        widget.sourceKey,
        initialEp: widget.initialEp,
        initialGroup: widget.initialGroup,
        position: widget.position,
        bangumi: data.bangumi,
      );
    }
    if (data.videoDetails != null) {
      return VideoPlayerPage(
        sourceKey: widget.sourceKey,
        details: data.videoDetails!,
        initialEp: widget.initialEp,
        initialGroup: widget.initialGroup,
        initialPosition: widget.position,
        bangumi: data.bangumi,
        history: data.history,
      );
    }
    final group = widget.initialGroup ?? data.history.group;
    final grouped = data.chapters?.isGrouped == true;
    final validGroup =
        grouped &&
        group != null &&
        group > 0 &&
        group <= data.chapters!.groups.length;
    final ep = widget.initialEp ?? data.history.ep;
    final count = validGroup
        ? data.chapters!.getGroupByIndex(group - 1).length
        : data.chapters?.length;
    return Reader(
      type: data.type,
      cid: data.cid,
      name: data.name,
      chapters: data.chapters,
      history: data.history,
      initialChapter: count != null && ep > count ? 1 : ep,
      initialPage: widget.initialPage ?? data.history.page,
      initialChapterGroup: validGroup ? group : null,
      author: data.author,
      tags: data.tags,
    );
  }

  @override
  Future<Res<ReaderProps>> loadData() async {
    var comicSource = ComicSource.find(widget.sourceKey);
    var history = HistoryManager().find(
      widget.id,
      ComicType.fromKey(widget.sourceKey),
    );
    final saved = RestoredLocation.of(context);
    final subject = saved['subject'];
    Future<BangumiPlaybackContext?> contextFor(String title) async {
      if (saved['kind'] != 'video' || subject is! int) return null;
      return PlaybackContextLoader.app().load(
        subject,
        opened: Comic(
          title,
          '',
          widget.id,
          null,
          null,
          '',
          widget.sourceKey,
          null,
          null,
        ),
        number: saved['number'] as int?,
        title: title,
      );
    }

    final localComic = LocalManager().find(
      widget.id,
      ComicType.fromKey(widget.sourceKey),
    );
    bool hasSavedChapter() {
      if (saved.isEmpty || localComic == null) return false;
      final chapters = localComic.chapters;
      if (chapters == null) return true;
      final group = widget.initialGroup;
      final ids =
          chapters.isGrouped &&
              group != null &&
              group > 0 &&
              group <= chapters.groups.length
          ? chapters.getGroupByIndex(group - 1).keys
          : chapters.ids;
      final index = (widget.initialEp ?? 1) - 1;
      return index >= 0 &&
          localComic.downloadedChapters.contains(ids.elementAtOrNull(index));
    }

    if (comicSource?.loadComicInfo == null || hasSavedChapter()) {
      if (localComic == null) {
        return Res.error("comic not found");
      }
      return Res(
        ReaderProps(
          type: ComicType.fromKey(widget.sourceKey),
          cid: widget.id,
          name: localComic.title,
          chapters: localComic.chapters,
          history:
              history ?? History.fromModel(model: localComic, ep: 0, page: 0),
          author: localComic.subtitle,
          tags: localComic.tags,
          localVideo: localComic.isVideo ? localComic : null,
          bangumi: await contextFor(localComic.title),
        ),
      );
    } else {
      var comic = await comicSource!.loadComicInfo!(widget.id);
      if (comic.error) {
        return Res.fromErrorRes(comic);
      }
      return Res(
        ReaderProps(
          type: ComicType.fromKey(widget.sourceKey),
          cid: widget.id,
          name: comic.data.title,
          chapters: comic.data.chapters,
          history:
              history ?? History.fromModel(model: comic.data, ep: 0, page: 0),
          author: comic.data.findAuthor() ?? "",
          tags: comic.data.plainTags,
          videoDetails: comicSource.isVideoSource ? comic.data : null,
          bangumi: await contextFor(comic.data.title),
        ),
      );
    }
  }
}

class ReaderProps {
  final ComicType type;

  final String cid;

  final String name;

  final ComicChapters? chapters;

  final History history;

  final String author;

  final List<String> tags;

  /// Set for video sources, which open the player instead of the reader.
  final ComicDetails? videoDetails;

  /// Set for an imported video, or a downloaded one whose source is gone,
  /// which opens the player too.
  final LocalComic? localVideo;

  final BangumiPlaybackContext? bangumi;

  const ReaderProps({
    this.bangumi,
    this.videoDetails,
    this.localVideo,
    required this.type,
    required this.cid,
    required this.name,
    required this.chapters,
    required this.history,
    required this.author,
    required this.tags,
  });
}
