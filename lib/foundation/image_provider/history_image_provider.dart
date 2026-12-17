import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/images.dart';
import 'package:venera/utils/ugoira.dart';
import '../history.dart';
import 'base_image_provider.dart';
import 'history_image_provider.dart' as image_provider;

class HistoryImageProvider
    extends BaseImageProvider<image_provider.HistoryImageProvider> {
  const HistoryImageProvider(this.history);

  final History history;

  @override
  bool get handleLoadingErrorsLocally => true;

  @override
  bool get validateFirstFrame => true;

  static final _recoveries =
      <(int, String, String), Future<(String, Uint8List)?>>{};

  // A cold start may resolve a whole row of full-resolution covers together.
  // Keep their aspect ratio and original disk bytes, including for offline use.
  @override
  ui.TargetImageSize Function(int, int) get decodeSize => (width, height) {
    if (width <= 1024 && height <= 1024) {
      return ui.TargetImageSize(width: width, height: height);
    }
    return width > height
        ? const ui.TargetImageSize(width: 1024)
        : const ui.TargetImageSize(height: 1024);
  };

  static const _retention = Duration(days: 30);
  static const _refreshAge = Duration(days: 7);
  static final _refreshes = <String, Future<void>>{};

  @visibleForTesting
  static Future<void> waitForRefreshes() => Future.wait(_refreshes.values);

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
    final local = localImageFile(url);
    if (local != null) return local.readAsBytes();
    final cache = CacheManager();
    final diskKey = ImageDownloader.thumbnailKey(
      url,
      history.sourceKey,
      history.id,
    );
    try {
      final file = await cache.findCache(diskKey, retain: _retention);
      if (file != null) {
        final bytes = await file.readAsBytes();
        if (await _valid(bytes)) {
          if (DateTime.now().difference(await file.lastModified()) >=
              _refreshAge) {
            _refreshes.putIfAbsent(
              diskKey,
              () => _refresh(url, file).whenComplete(() {
                _refreshes.remove(diskKey);
              }),
            );
          }
          return bytes;
        }
        await cache.delete(diskKey);
      }
    } on FileSystemException catch (e) {
      Log.warning('History cover', 'Cache read failed: $e');
    }
    checkStop?.call();
    final bytes = await _fetch(url, chunkEvents, checkStop);
    try {
      await cache.writeCache(diskKey, bytes, _retention.inMilliseconds);
    } on FileSystemException catch (e) {
      Log.warning('History cover', 'Cache write failed: $e');
    }
    return bytes;
  }

  Future<void> _refresh(String url, File file) async {
    try {
      try {
        final bytes = await _fetch(url, null, null);
        await CacheManager().replaceFile(file, bytes);
      } on DioException catch (e) {
        if (e.response?.statusCode != 410 ||
            history.type.isBangumi ||
            history.sourceKey == 'local' ||
            history.cover != url) {
          return;
        }
        // A successful cache hit must not prevent recovery of a retired URL.
        final replacement = await _recover(url);
        if (replacement == null) return;
        HistoryManager().replaceExpiredCover(history, url, replacement.$1);
      }
      // Keep already visible images mounted. New resolves can use fresh bytes.
      PaintingBinding.instance.imageCache.evict(this, includeLive: false);
    } catch (e) {
      Log.warning(
        'History cover',
        'Background refresh failed: ${e.runtimeType}',
      );
    }
  }

  // A non-empty HTTP 200 response can be an error page or a truncated image.
  // Check the first frame at thumbnail size before trusting it on disk.
  static Future<bool> _valid(Uint8List bytes) async {
    if (bytes.isEmpty) return false;
    try {
      final codec = isUgoiraData(bytes)
          ? await UgoiraCodec.create(bytes)
          : await ui.instantiateImageCodec(
              bytes,
              targetWidth: 8,
              targetHeight: 8,
              allowUpscaling: false,
            );
      try {
        final image = (await codec.getNextFrame()).image;
        try {
          // Some hosts return a decodable spacer in place of the cover.
          return image.width > 1 || image.height > 1;
        } finally {
          image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } catch (_) {
      return false;
    }
  }

  Future<Uint8List> _fetch(
    String url,
    StreamController<ImageChunkEvent>? chunkEvents,
    void Function()? checkStop,
  ) async {
    await for (var progress in ImageDownloader.fetchThumbnail(
      url,
      history.type.sourceKey,
      history.id,
    )) {
      checkStop?.call();
      chunkEvents?.add(
        ImageChunkEvent(
          cumulativeBytesLoaded: progress.currentBytes,
          expectedTotalBytes: progress.totalBytes,
        ),
      );
      final bytes = progress.imageBytes;
      if (bytes != null) {
        if (!await _valid(bytes)) {
          throw const FormatException('Invalid cover image');
        }
        return bytes;
      }
    }
    throw "Error: Empty response body.";
  }

  @override
  Future<HistoryImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture(this);
  }

  @override
  String? get thumbnailDiskKey {
    final url = history.cover;
    if (!url.contains('/') || localImageFile(url) != null) return null;
    return ImageDownloader.thumbnailKey(url, history.sourceKey, history.id);
  }

  @override
  String get key => "history:${history.type.value}:${history.id}";
}
