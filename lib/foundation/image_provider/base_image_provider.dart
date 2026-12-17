import 'dart:async' show Future, StreamController, scheduleMicrotask;
import 'dart:math';
import 'dart:ui' as ui show Codec;
import 'dart:ui';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/utils/ugoira.dart';

abstract class BaseImageProvider<T extends BaseImageProvider<T>>
    extends ImageProvider<T> {
  const BaseImageProvider();

  static const int maxImagePixel = 2560 * 1440;

  static TargetImageSize _getTargetSize(int width, int height) {
    // ignore invalid size
    if (width <= 0 || height <= 0) {
      return TargetImageSize(width: width, height: height);
    }
    // ignore too wide or too tall image
    final imageRatio = width / height;
    if (imageRatio > 2 || imageRatio < 0.5) {
      return TargetImageSize(width: width, height: height);
    }
    // resize if too large
    if (width * height > maxImagePixel) {
      final ratio = sqrt(maxImagePixel / (width * height));
      return TargetImageSize(width: (width * ratio).round(), height: (height * ratio).round());
    }
    return TargetImageSize(width: width, height: height);
  }

  @override
  ImageStreamCompleter loadImage(T key, ImageDecoderCallback decode) {
    final chunkEvents = StreamController<ImageChunkEvent>();
    final completer = _ImageLoadCompleter(
      codec: _loadBufferAsync(key, chunkEvents, decode),
      chunkEvents: chunkEvents.stream,
      handleErrorsLocally: handleLoadingErrorsLocally,
      informationCollector: () sync* {
        yield DiagnosticsProperty<ImageProvider>(
          'Image provider: $this \n Image key: $key',
          this,
          style: DiagnosticsTreeStyle.errorProperty,
        );
      },
    );
    if (handleLoadingErrorsLocally) {
      // _loadBufferAsync already logs these as Image Loading errors.
      completer.addEphemeralErrorListener((_, _) {});
    }
    return completer;
  }

  Future<ui.Codec> _loadBufferAsync(
    T key,
    StreamController<ImageChunkEvent> chunkEvents,
    ImageDecoderCallback decode,
  ) async {
    try {
      int retryTime = 1;

      bool stop = false;

      chunkEvents.onCancel = () {
        stop = true;
      };

      var retriedThumbnail = false;
      while (!stop) {
        VoidCallback? onDecoded;
        final diskKey = thumbnailDiskKey;
        final Uint8List data;
        try {
          final bytes = await loadForDecode(chunkEvents, () {
            if (stop) {
              throw const _ImageLoadingStopException();
            }
          }, (callback) => onDecoded = callback);
          if (bytes.isEmpty) {
            throw Exception("Empty image data");
          }
          data = bytes;
        } on _ImageLoadingStopException {
          rethrow;
        } catch (e) {
          if (retriedThumbnail ||
              !retryLoadingErrors ||
              e is DioException && e.response?.statusCode == 410) {
            rethrow;
          }
          if (e.toString().contains("Invalid Status Code: 404")) {
            rethrow;
          }
          if (e.toString().contains("Invalid Status Code: 403")) {
            rethrow;
          }
          if (e.toString().contains("handshake")) {
            if (retryTime < 5) {
              retryTime = 5;
            }
          }
          retryTime <<= 1;
          if (retryTime > (1 << 3) || stop) {
            rethrow;
          }
          await Future.delayed(Duration(seconds: retryTime));
          continue;
        }

        if (stop) break;
        ui.Codec codec;
        try {
          if (isUgoiraData(data)) {
            codec = await UgoiraCodec.create(
              data,
              getTargetSize: decodeSize,
            );
          } else {
            final buffer = await ImmutableBuffer.fromUint8List(data);
            codec = await decode(
              buffer,
              getTargetSize: decodeSize,
            );
          }
          // Flutter can create the codec successfully but fail on the first
          // frame. Keep that failure inside the same bounded cache retry.
          if (diskKey != null && validateFirstFrame) {
            try {
              final first = await codec.getNextFrame();
              codec = _PrimedCodec(codec, first);
            } catch (_) {
              codec.dispose();
              rethrow;
            }
          }
        } catch (_) {
          // A deferred history replacement belongs to a different URL.
          if (onDecoded != null || stop) rethrow;
          await CacheManager().delete(diskKey ?? this.key);
          if (diskKey == null || retriedThumbnail) rethrow;
          retriedThumbnail = true;
          continue;
        }
        if (stop) {
          codec.dispose();
          throw const _ImageLoadingStopException();
        }
        onDecoded?.call();
        return codec;
      }
      throw const _ImageLoadingStopException();
    } on _ImageLoadingStopException {
      rethrow;
    } catch (e, s) {
      scheduleMicrotask(() {
        PaintingBinding.instance.imageCache.evict(key);
      });
      Log.error("Image Loading", e, s);
      rethrow;
    } finally {
      chunkEvents.close();
    }
  }

  /// Keep any deferred write local to this load, even for shared providers.
  @protected
  Future<Uint8List> loadForDecode(
    StreamController<ImageChunkEvent> chunkEvents,
    void Function() checkStop,
    void Function(VoidCallback) afterDecode,
  ) => load(chunkEvents, checkStop);

  Future<Uint8List> load(
    StreamController<ImageChunkEvent> chunkEvents,
    void Function() checkStop,
  );

  String get key;

  /// Flutter's image identity can differ from the on-disk thumbnail key.
  @protected
  String? get thumbnailDiskKey => null;

  @override
  bool operator ==(Object other) {
    return other is BaseImageProvider<T> && key == other.key;
  }

  @override
  int get hashCode => key.hashCode;

  @override
  String toString() {
    return "$runtimeType($key)";
  }

  @protected
  TargetImageSize Function(int, int)? get decodeSize =>
      enableResize ? _getTargetSize : null;

  bool get validateFirstFrame => false;

  bool get enableResize => false;

  bool get handleLoadingErrorsLocally => false;

  bool get retryLoadingErrors => true;
}

typedef FileDecoderCallback = Future<ui.Codec> Function(Uint8List);

class _ImageLoadCompleter extends MultiFrameImageStreamCompleter {
  _ImageLoadCompleter({
    required super.codec,
    required super.chunkEvents,
    required super.informationCollector,
    required this.handleErrorsLocally,
  }) : super(scale: 1.0);

  final bool handleErrorsLocally;
  bool _disposed = false;

  @override
  void onDisposed() {
    _disposed = true;
    super.onDisposed();
  }

  @override
  void reportError({
    DiagnosticsNode? context,
    required Object exception,
    StackTrace? stack,
    InformationCollector? informationCollector,
    bool silent = false,
  }) {
    // Flutter removes the ephemeral error listener when the stream disposes.
    if (_disposed && handleErrorsLocally) return;
    super.reportError(
      context: context,
      exception: exception,
      stack: stack,
      informationCollector: informationCollector,
      silent: silent,
    );
  }
}

class _ImageLoadingStopException implements Exception {
  const _ImageLoadingStopException();
}

/// Deliver the validated frame exactly once, preserving animation timing.
class _PrimedCodec implements ui.Codec {
  _PrimedCodec(this._codec, this._first);
  final ui.Codec _codec;
  FrameInfo? _first;

  @override
  int get frameCount => _codec.frameCount;
  @override
  int get repetitionCount => _codec.repetitionCount;

  @override
  Future<FrameInfo> getNextFrame() {
    final first = _first;
    _first = null;
    return first == null ? _codec.getNextFrame() : Future.value(first);
  }

  @override
  void dispose() {
    _first?.image.dispose();
    _first = null;
    _codec.dispose();
  }
}
