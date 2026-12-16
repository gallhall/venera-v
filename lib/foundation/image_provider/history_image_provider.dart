import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/images.dart';
import '../history.dart';
import 'base_image_provider.dart';
import 'history_image_provider.dart' as image_provider;

class HistoryImageProvider
    extends BaseImageProvider<image_provider.HistoryImageProvider> {
  const HistoryImageProvider(this.history);

  final History history;

  @override
  bool get handleLoadingErrorsLocally => true;

  static final _recoveries =
      <(int, String, String), Future<(String, Uint8List)?>>{};

  @override
  Future<Uint8List> loadForDecode(
    StreamController<ImageChunkEvent> chunkEvents,
    void Function() checkStop,
    void Function(VoidCallback) afterDecode,
  ) async {
    final expired = history.cover;
    try {
      return await load(chunkEvents, checkStop);
    } on DioException catch (error) {
      if (error.response?.statusCode != 410 ||
          !expired.contains('/') ||
          history.type.isBangumi ||
          history.sourceKey == 'local') {
        rethrow;
      }
      checkStop();
      final key = (history.type.value, history.id, expired);
      final result = await _recoveries.putIfAbsent(
        key,
        () => _recover(expired).whenComplete(() {
          _recoveries.remove(key);
        }),
      );
      checkStop();
      // Propagate the original 410 on failure so the normal retry loop stops.
      if (result == null) rethrow;
      final (url, bytes) = result;
      afterDecode(() {
        try {
          HistoryManager().replaceExpiredCover(history, expired, url);
        } catch (e, s) {
          Log.error('History cover', e, s);
        }
      });
      return bytes;
    }
  }

  Future<(String, Uint8List)?> _recover(String expired) async {
    try {
      final loadInfo = history.type.comicSource?.loadComicInfo;
      if (loadInfo == null) return null;
      final details = await loadInfo(history.id);
      if (details.error) return null;
      final url = details.data.cover.trim();
      if (url == expired || !url.contains('/')) return null;
      final bytes = await downloadCover(url);
      if (bytes.isNotEmpty) return (url, bytes);
    } catch (e, s) {
      Log.error('History cover', e, s);
    }
    return null;
  }

  @override
  Future<Uint8List> load(chunkEvents, checkStop) async {
    var url = history.cover;
    if (!url.contains('/')) {
      var localComic = LocalManager().find(history.id, history.type);
      if (localComic != null) {
        return localComic.coverFile.readAsBytes();
      }
      var comicSource =
          history.type.comicSource ?? (throw "Comic source not found.");
      var comic = await comicSource.loadComicInfo!(history.id);
      checkStop();
      url = comic.data.cover;
      history.cover = url;
      HistoryManager().addHistory(history);
    }
    return downloadCover(url, chunkEvents, checkStop);
  }

  @protected
  Future<Uint8List> downloadCover(
    String url, [
    StreamController<ImageChunkEvent>? chunkEvents,
    void Function()? checkStop,
  ]) async {
    await for (var progress in ImageDownloader.loadThumbnail(
      url,
      history.type.sourceKey,
      history.id,
    )) {
      checkStop?.call();
      chunkEvents?.add(ImageChunkEvent(
        cumulativeBytesLoaded: progress.currentBytes,
        expectedTotalBytes: progress.totalBytes,
      ));
      if (progress.imageBytes != null) {
        return progress.imageBytes!;
      }
    }
    throw "Error: Empty response body.";
  }

  @override
  Future<HistoryImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture(this);
  }

  @override
  String get key => "history${history.id}${history.type.value}";
}
