import 'dart:async';
import 'dart:io';

import 'package:dio/io.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/network/proxy.dart';
import 'package:venera/utils/io.dart' show writeStringAtomically;
import 'file_transfer.dart';

class FileDownloader {
  final String url;
  final String savePath;
  final int maxConcurrent;

  FileDownloader(this.url, this.savePath, {this.maxConcurrent = 4});

  final _dio = Dio();
  final _iosToken = CancelToken();
  bool _canceled = false;
  Future<void>? _running;
  int _received = 0;
  int _size = 0;
  File get _status => File('$savePath.download');

  Stream<DownloadingStatus> start() {
    final output = StreamController<DownloadingStatus>();
    _running = _download(output);
    return output.stream;
  }

  Future<void> _download(StreamController<DownloadingStatus> output) async {
    Timer? timer;
    try {
      if (await BackgroundTransfers.instance.available) {
        await _downloadInBackground(output);
        return;
      }
      final proxy = await getProxy();
      if (_canceled) return;
      _dio.httpClientAdapter = IOHttpClientAdapter(
        createHttpClient: () => HttpClient()
          ..findProxy = (uri) => proxy == null || bypassesSystemProxy(uri.host)
              ? 'DIRECT'
              : 'PROXY $proxy',
      );
      await File(savePath).parent.create(recursive: true);
      var previous = 0;
      timer = Timer.periodic(const Duration(seconds: 1), (_) {
        output.add(
          DownloadingStatus(
            _received,
            _size,
            (_received - previous).clamp(0, _received),
          ),
        );
        previous = _received;
      });
      await _transfer();
      if (_canceled) return;
      if (_received == 0 || (_size > 0 && _received != _size)) {
        throw const HttpException('Incomplete archive');
      }
      if (await _status.exists()) await _status.delete();
      output.add(DownloadingStatus(_received, _received, 0, true));
    } catch (e, stack) {
      if (!_canceled) output.addError(e, stack);
    } finally {
      timer?.cancel();
      _dio.close(force: true);
      if (!output.isClosed) await output.close();
    }
  }

  Future<void> _transfer() async {
    Response<void>? head;
    try {
      head = await _dio.head<void>(
        url,
        options: Options(headers: {'Accept-Encoding': 'identity'}),
      );
    } on DioException {
      // Some hosts only allow GET.
    }
    if (_canceled) return;
    _size = int.tryParse(head?.headers.value('content-length') ?? '') ?? 0;
    final file = File(savePath);
    // Only a strong entity tag can safely bind all ranges to the same bytes.
    final validator = head?.headers.value('etag')?.trim();
    if (_size > 0 && validator != null && validator.length >= 2 &&
        validator.startsWith('"') && validator.endsWith('"')) {
      final identity = transferIdentity([url, _size, validator]);
      if (await _ranges(file, identity, validator)) return;
    }
    if (_canceled) return;
    // A server that ignores ranges must never be appended to an old partial file.
    if (await _status.exists()) await _status.delete();
    _received = 0;
    final response = await _get();
    if (response.statusCode != 200) {
      throw const HttpException('Expected a full archive');
    }
    _size = int.tryParse(response.headers.value('content-length') ?? '') ?? 0;
    final out = await file.open(mode: FileMode.write);
    try {
      await for (final bytes in response.data!.stream) {
        if (_canceled) return;
        await out.writeFrom(bytes);
        _received += bytes.length;
      }
    } finally {
      await out.close();
    }
  }

  Future<Response<ResponseBody>> _get([String? range, String? validator]) =>
      _dio.get<ResponseBody>(
        url,
        options: Options(
          responseType: ResponseType.stream,
          headers: {
            'Accept-Encoding': 'identity',
            if (range != null) 'Range': range,
            if (validator != null)
              'If-Range': validator,
          },
        ),
      );

  Future<bool> _ranges(File file, String identity, String validator) async {
    const chunk = 16 * 1024 * 1024;
    final blocks = [
      for (int start = 0; start < _size; start += chunk)
        _DownloadBlock(start, (start + chunk).clamp(0, _size)),
    ];
    if (await file.exists() &&
        await file.length() == _size &&
        await _status.exists()) {
      List<String> lines;
      try {
        lines = await _status.readAsLines();
      } on FormatException {
        lines = const [];
      }
      if (lines.length == blocks.length + 1 && lines.first == identity) {
        for (final (i, block) in blocks.indexed) {
          final saved = int.tryParse(lines[i + 1]) ?? 0;
          if (saved >= 0 && saved <= block.end - block.start) {
            block.bytes = saved;
            _received += saved;
          }
        }
      }
    }
    final out = await file.open(
      mode: _received == 0 ? FileMode.write : FileMode.append,
    );
    var fallback = false;
    var failed = false;
    Future<void> writes = Future.value();
    Future<void> checkpoint() => writeStringAtomically(
      _status,
      [identity, for (final block in blocks) block.bytes].join('\n'),
    );
    final pending = blocks.where((b) => b.start + b.bytes < b.end).iterator;

    Future<void> worker() async {
      try {
        while (!failed && !fallback && !_canceled && pending.moveNext()) {
          final block = pending.current;
          final start = block.start + block.bytes;
          final end = block.end - 1;
          final response = await _get('bytes=$start-$end', validator);
          final tag = response.headers.value('etag')?.trim();
          if (response.statusCode != 206 ||
              (tag != null && tag != validator) ||
              response.headers.value('content-range') !=
                  'bytes $start-$end/$_size') {
            fallback = true;
            await response.data!.stream.listen(null).cancel();
            return;
          }
          await for (final data in response.data!.stream) {
            if (_canceled || failed || fallback) return;
            if (block.start + block.bytes + data.length > block.end) {
              throw const HttpException('Oversized range');
            }
            // Serialize file positioning and writes, with backpressure per worker.
            await (writes = writes.then((_) async {
              await out.setPosition(block.start + block.bytes);
              await out.writeFrom(data);
              block.bytes += data.length;
              _received += data.length;
            }));
          }
          if (block.start + block.bytes != block.end) {
            throw const HttpException('Incomplete range');
          }
          await (writes = writes.then((_) => checkpoint()));
        }
      } on DioException catch (e) {
        if (const [400, 405, 416, 501].contains(e.response?.statusCode)) {
          fallback = true;
          return;
        }
        failed = true;
        rethrow;
      } catch (_) {
        failed = true;
        rethrow;
      }
    }

    try {
      await out.truncate(_size);
      await checkpoint();
      await Future.wait(
        List.generate(maxConcurrent.clamp(1, blocks.length), (_) => worker()),
      );
    } finally {
      await writes.catchError((_) {});
      await out.close();
      if (!fallback) await checkpoint();
    }
    return !fallback;
  }

  Future<void> stop() async {
    _canceled = true;
    _iosToken.cancel();
    _dio.close(force: true);
    await BackgroundTransfers.instance.pause(savePath);
    await _running;
  }

  Future<void> _downloadInBackground(
    StreamController<DownloadingStatus> output,
  ) async {
    final id = '$savePath:${transferIdentity(url)}';
    final clock = Stopwatch()..start();
    var lastAt = 0;
    var lastBytes = 0;
    try {
      if (_canceled) {
        return;
      }
      final transferred = await BackgroundTransfers.instance.fetch(
        () => {'id': id, 'path': savePath, 'url': url},
        cancelToken: _iosToken,
        retryDirectly: false,
        onProgress: (received, total) {
          final elapsed = clock.elapsedMilliseconds - lastAt;
          final speed = elapsed > 0
              ? ((received - lastBytes) * 1000 / elapsed).round()
              : 0;
          output.add(DownloadingStatus(received, total > 0 ? total : 0, speed));
          lastAt = clock.elapsedMilliseconds;
          lastBytes = received;
        },
      );
      if (!transferred) {
        throw const HttpException('Background transfers are unavailable');
      }
      if (!_canceled) {
        final length = await File(savePath).length();
        output.add(DownloadingStatus(length, length, 0, true));
      }
    } catch (e, s) {
      if (!_canceled) {
        output.addError(e, s);
      }
    } finally {
      await output.close();
    }
  }
}

class DownloadingStatus {
  /// The current downloaded bytes
  final int downloadedBytes;

  /// The total bytes of the file
  final int totalBytes;

  /// Whether the download is finished
  final bool isFinished;

  /// The download speed in bytes per second
  final int bytesPerSecond;

  const DownloadingStatus(
    this.downloadedBytes,
    this.totalBytes,
    this.bytesPerSecond, [
    this.isFinished = false,
  ]);

  @override
  String toString() {
    return "Downloaded: $downloadedBytes/$totalBytes ${isFinished ? "Finished" : ""}";
  }
}

class _DownloadBlock {
  _DownloadBlock(this.start, this.end);
  final int start;
  final int end;
  int bytes = 0;
}
