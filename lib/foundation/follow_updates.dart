import 'dart:async';
import 'dart:convert';
import 'package:venera/foundation/bangumi/bangumi.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/utils/channel.dart';

class ComicUpdateResult {
  final bool updated;
  final String? errorMessage;

  ComicUpdateResult(this.updated, this.errorMessage);
}

Future<ComicUpdateResult> updateBangumiFavorite(
  FavoriteItemWithUpdateInfo c,
  String folder, {
  Future<List<BangumiEpisode>> Function(int subjectId)? loadEpisodes,
  DateTime? now,
}) async {
  final subjectId = bangumiSubjectIdFromHistory(c.id);
  if (subjectId == null) return ComicUpdateResult(false, null);
  if (loadEpisodes == null && !LocalFavoritesManager().isInitialized) {
    return ComicUpdateResult(false, null);
  }
  try {
    final episodes =
        await (loadEpisodes ?? BangumiManager().api.episodes)(subjectId);
    final d = now ?? DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final today = '${d.year}-${two(d.month)}-${two(d.day)}';
    BangumiEpisode? latest;
    for (final episode in episodes) {
      if (episode.type != 0 || episode.airdate.isEmpty) continue;
      if (episode.airdate.compareTo(today) > 0) continue;
      if (latest == null ||
          episode.airdate.compareTo(latest.airdate) > 0 ||
          (episode.airdate == latest.airdate && episode.sort > latest.sort)) {
        latest = episode;
      }
    }
    if (latest == null) {
      LocalFavoritesManager().updateCheckTime(folder, c.id, c.type);
      return ComicUpdateResult(false, null);
    }
    final updateTime = '${latest.airdate}-${latest.number}';
    if (updateTime != c.updateTime) {
      LocalFavoritesManager().updateUpdateTime(
        folder,
        c.id,
        c.type,
        updateTime,
      );
      return ComicUpdateResult(true, null);
    }
    LocalFavoritesManager().updateCheckTime(folder, c.id, c.type);
    return ComicUpdateResult(false, null);
  } catch (e, s) {
    Log.error('Check Bangumi Updates', e, s);
    return ComicUpdateResult(false, e.toString());
  }
}

Future<ComicUpdateResult> updateComic(
    FavoriteItemWithUpdateInfo c, String folder) async {
  if (c.type.isBangumi) {
    return updateBangumiFavorite(c, folder);
  }
  int retries = 3;
  while (true) {
    try {
      var comicSource = c.type.comicSource;
      if (comicSource == null) {
        return ComicUpdateResult(false, "Comic source not found");
      }
      if (!comicSource.isEnabled) return ComicUpdateResult(false, null);
      var newInfo = (await comicSource.loadComicInfo!(c.id)).data;
      if (!comicSource.isEnabled) return ComicUpdateResult(false, null);

      var newTags = <String>[];
      for (var entry in newInfo.tags.entries) {
        const shouldIgnore = ['author', 'artist', 'time'];
        var namespace = entry.key;
        if (shouldIgnore.contains(namespace.toLowerCase())) {
          continue;
        }
        for (var tag in entry.value) {
          newTags.add("$namespace:$tag");
        }
      }

      var item = FavoriteItem(
        id: c.id,
        name: newInfo.title,
        coverPath: newInfo.cover,
        author: newInfo.subTitle ??
            newInfo.tags['author']?.firstOrNull ??
            c.author,
        type: c.type,
        tags: newTags,
      );

      LocalFavoritesManager().updateInfo(folder, item, false);

      var updated = false;
      var updateTime = newInfo.findUpdateTime();
      if (updateTime != null && updateTime != c.updateTime) {
        LocalFavoritesManager().updateUpdateTime(
          folder,
          c.id,
          c.type,
          updateTime,
        );
        updated = true;
      } else {
        LocalFavoritesManager().updateCheckTime(folder, c.id, c.type);
      }
      return ComicUpdateResult(updated, null);
    } catch (e, s) {
      Log.error("Check Updates", e, s);
      await Future.delayed(const Duration(seconds: 2));
      retries--;
      if (retries == 0) {
        return ComicUpdateResult(false, e.toString());
      }
    }
  }
}

class UpdateProgress {
  final int total;
  final int current;
  final int errors;
  final int updated;
  final FavoriteItemWithUpdateInfo? comic;
  final String? errorMessage;

  UpdateProgress(this.total, this.current, this.errors, this.updated,
      [this.comic, this.errorMessage]);
}

void updateFolderBase(
  String folder,
  StreamController<UpdateProgress> stream,
  bool ignoreCheckTime,
) async {
  var comics = LocalFavoritesManager().getComicsWithUpdatesInfo(folder);
  int total = comics.length;
  int current = 0;
  int errors = 0;
  int updated = 0;

  stream.add(UpdateProgress(total, current, errors, updated));

  var comicsToUpdate = <FavoriteItemWithUpdateInfo>[];

  for (var comic in comics) {
    if (!comic.type.isBangumi && comic.type.comicSource?.isEnabled == false) {
      current++;
      stream.add(UpdateProgress(total, current, errors, updated));
      continue;
    }
    if (!ignoreCheckTime) {
      var lastCheckTime = comic.lastCheckTime;
      if (lastCheckTime != null &&
          DateTime.now().difference(lastCheckTime).inDays < 1) {
        current++;
        stream.add(UpdateProgress(total, current, errors, updated));
        continue;
      }
    }
    comicsToUpdate.add(comic);
  }

  total = comicsToUpdate.length;
  current = 0;
  stream.add(UpdateProgress(total, current, errors, updated));

  var channel = Channel<FavoriteItemWithUpdateInfo>(10);

  // Producer
  () async {
    var c = 0;
    for (var comic in comicsToUpdate) {
      await channel.push(comic);
      c++;
      // Throttle
      if (c % 5 == 0) {
        var delay = c % 100 + 1;
        if (delay > 10) {
          delay = 10;
        }
        await Future.delayed(Duration(seconds: delay));
      }
    }
    channel.close();
  }();

  // Consumers
  var updateFutures = <Future>[];
  for (var i = 0; i < 5; i++) {
    var f = () async {
      while (true) {
        var comic = await channel.pop();
        if (comic == null) {
          break;
        }
        var result = await updateComic(comic, folder);
        current++;
        if (result.updated) {
          updated++;
        }
        if (result.errorMessage != null) {
          errors++;
        }
        stream.add(UpdateProgress(total, current, errors, updated, comic, result.errorMessage));
      }
    }();
    updateFutures.add(f);
  }

  await Future.wait(updateFutures);

  if (updated > 0) {
    LocalFavoritesManager().notifyChanges();
  }

  stream.close();
}


Stream<UpdateProgress> updateFolder(String folder, bool ignoreCheckTime) {
  var stream = StreamController<UpdateProgress>();
  updateFolderBase(folder, stream, ignoreCheckTime);
  return stream.stream;
}

Future<String> getUpdatedComicsAsJson(String folder) async {
  var comics = LocalFavoritesManager().getComicsWithUpdatesInfo(folder);
  var updatedComics = comics.where((c) => c.hasNewUpdate).toList();
  var jsonList = updatedComics.map((c) => {
    'id': c.id,
    'name': c.name,
    'coverUrl': c.coverPath,
    'author': c.author,
    'type': c.type.sourceKey,
    'updateTime': c.updateTime,
    'tags': c.tags,
  }).toList();
  return jsonEncode(jsonList);
}
