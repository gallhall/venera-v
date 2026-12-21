import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/bangumi/bangumi.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/video/subject_downloads.dart';
import 'package:venera/pages/bangumi/bangumi_play.dart';
import 'package:venera/pages/reader/reader.dart';
import 'package:venera/pages/video/video_player_page.dart';

extension OpenLocalComic on LocalComic {
  /// The first downloaded chapter, 1-based, and its group, 1-based too.
  (int?, int?) _firstDownloadedChapter() {
    final chapters = this.chapters;
    if (downloadedChapters.isEmpty || chapters == null) return (null, null);
    if (chapters.isGrouped) {
      for (int i = 0; i < chapters.groupCount; i++) {
        var group = chapters.getGroupByIndex(i);
        var keys = group.keys.toList();
        for (int j = 0; j < keys.length; j++) {
          if (downloadedChapters.contains(keys[j])) return (j + 1, i + 1);
        }
      }
    } else {
      var keys = chapters.allChapters.keys;
      for (int i = 0; i < keys.length; i++) {
        if (downloadedChapters.contains(keys.elementAt(i))) {
          return (i + 1, null);
        }
      }
    }
    return (null, null);
  }

  /// The player for this video, downloaded from the source [sourceKey]
  /// or imported (`local`). Starts where the history is, or else with the
  /// first downloaded episode.
  VideoPlayerPage videoPlayer(
    String sourceKey, {
    int? initialEp,
    int? initialGroup,
    Duration? position,
    BangumiPlaybackContext? bangumi,
  }) {
    var history = HistoryManager().find(id, comicType);
    // A download of a Bangumi subject continues from the subject's history.
    var subjectId =
        bangumiSubjectIdFromHistory(id) ??
        switch (BangumiManager().bindingOf(sourceKey, id)) {
          var b? when !b.isBook => b.subjectId,
          _ => null,
        };
    history ??= subjectId == null
        ? null
        : HistoryManager().find(bangumiHistoryId(subjectId), ComicType.bangumi);
    var (ep, group) = _firstDownloadedChapter();
    return VideoPlayerPage(
      sourceKey: sourceKey,
      details: videoDetails(sourceKey),
      initialEp: initialEp ?? (history == null ? ep : null),
      initialGroup: initialGroup ?? (history == null ? group : null),
      initialPosition: position,
      bangumi: bangumi,
      history: history ?? History.fromModel(model: this, ep: 0, page: 0),
    );
  }

  void read() {
    // Also once the source of a downloaded video is gone: the player plays
    // the episodes downloaded without it.
    if (isVideo) {
      // A download of a Bangumi subject plays as the subject does: the
      // other episodes from their downloads or the sources.
      var subjectId = SubjectDownloads.subjectOf(this);
      if (subjectId != null) {
        openDownloadedSubject(
          subjectId,
          title: title,
          cover: 'file://${coverFile.path}',
        ).then((opened) {
          if (!opened) {
            App.rootContext.to(() => videoPlayer(sourceKey));
          }
        });
        return;
      }
      App.rootContext.to(() => videoPlayer(sourceKey));
      return;
    }
    var history = HistoryManager().find(id, comicType);
    var (firstDownloadedChapter, firstDownloadedChapterGroup) =
        _firstDownloadedChapter();
    App.rootContext.to(
      () => Reader(
        type: comicType,
        cid: id,
        name: title,
        chapters: chapters,
        initialChapter: history?.ep ?? firstDownloadedChapter,
        initialPage: history?.page,
        initialChapterGroup: history?.group ?? firstDownloadedChapterGroup,
        history: history ?? History.fromModel(model: this, ep: 0, page: 0),
        author: subtitle,
        tags: tags,
      ),
    );
  }
}
