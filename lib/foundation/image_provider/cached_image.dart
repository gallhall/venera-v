import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/network/images.dart';
import 'package:venera/network/bangumi_ech.dart';
import 'package:venera/utils/io.dart';

import '../cache_manager.dart';
import '../log.dart';
import 'cover_recovery.dart';
import 'base_image_provider.dart';
import 'cached_image.dart' as image_provider;

class CachedImageProvider
    extends BaseImageProvider<image_provider.CachedImageProvider> {
  /// Image provider for normal image.
  ///
  /// [url] is the url of the image. Local file path is also supported.
  const CachedImageProvider(
    this.url, {
    this.headers,
    this.sourceKey,
    this.cid,
    this.preferLocalCover = false,
    this.recoverCover = false,
  });

  final String url;
  final bool recoverCover;

  @override
  bool get validateFirstFrame => recoverCover;

  @override
  Future<Uint8List> loadForDecode(
    StreamController<ImageChunkEvent> chunkEvents,
    void Function() checkStop,
    void Function(VoidCallback) afterDecode,
  ) async {
    try {
      return await load(chunkEvents, checkStop);
    } on DioException catch (error) {
      final source = sourceKey;
      final id = cid;
      if (!recoverCover ||
          source == null ||
          id == null ||
          error.response?.statusCode != 410 ||
          thumbnailDiskKey == null) {
        rethrow;
      }
      checkStop();
      final result = await CoverRecovery.refresh(
        ComicType.fromKey(source),
        id,
        url,
        loadReplacement,
      );
      checkStop();
      if (result == null) rethrow;
      final bytes = result.$2;
      // Statistics and saved lists keep snapshots. Cache only decoded images
      // under the snapshot key, without rewriting progress or synced records.
      afterDecode(() => unawaited(_cacheReplacement(bytes)));
      return bytes;
    }
  }

  @protected
  Future<Uint8List> loadReplacement(String replacement) async {
    await for (final event in ImageDownloader.fetchThumbnail(
      replacement,
      sourceKey!,
      cid!,
    )) {
      if (event.imageBytes != null) return event.imageBytes!;
    }
    throw const FormatException('Empty replacement cover');
  }

  Future<void> _cacheReplacement(Uint8List bytes) async {
    try {
      await CacheManager().writeCache(
        thumbnailDiskKey!,
        bytes,
        const Duration(days: 30).inMilliseconds,
      );
    } catch (e, s) {
      Log.error('Cache replacement cover', e, s);
    }
  }

  final Map<String, String>? headers;

  final String? sourceKey;

  final String? cid;

  // Saved collections can have an offline copy.
  final bool preferLocalCover;

  @override
  bool get handleLoadingErrorsLocally =>
      isBangumiHost(Uri.tryParse(url)?.host ?? '');

  // The Bangumi adapter already retries and applies replay safety rules.
  @override
  bool get retryLoadingErrors => !handleLoadingErrorsLocally;

  static int loadingCount = 0;

  static const _kMaxLoadingCount = 8;

  @override
  Future<Uint8List> load(chunkEvents, checkStop) async {
    while (loadingCount > _kMaxLoadingCount) {
      await Future.delayed(const Duration(milliseconds: 100));
      checkStop();
    }
    loadingCount++;
    try {
      if (preferLocalCover && sourceKey != null && cid != null) {
        final local = LocalManager().find(cid!, ComicType.fromKey(sourceKey!));
        if (local != null) {
          try {
            final bytes = await local.coverFile.readAsBytes();
            if (bytes.isNotEmpty) return bytes;
          } on FileSystemException {
            // A download may have moved or been deleted.
          }
          checkStop();
        }
      }
      if (url.isEmpty) throw const FormatException('Missing cover');
      if (url.startsWith("file://")) {
        var file = File(url.substring(7));
        return file.readAsBytes();
      }
      await for (var progress in ImageDownloader.loadThumbnail(
        url,
        sourceKey,
        cid,
      )) {
        checkStop();
        chunkEvents.add(
          ImageChunkEvent(
            cumulativeBytesLoaded: progress.currentBytes,
            expectedTotalBytes: progress.totalBytes,
          ),
        );
        if (progress.imageBytes != null) {
          return progress.imageBytes!;
        }
      }
      throw "Error: Empty response body.";
    } finally {
      loadingCount--;
    }
  }

  @override
  Future<CachedImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture(this);
  }

  @override
  String? get thumbnailDiskKey => localImageFile(url) == null
      ? ImageDownloader.thumbnailKey(url, sourceKey, cid)
      : null;

  @override
  String get key => recoverCover
      ? 'cover:$preferLocalCover:${ImageDownloader.thumbnailKey(url, sourceKey, cid)}'
      : url + (sourceKey ?? "") + (cid ?? "");
}
