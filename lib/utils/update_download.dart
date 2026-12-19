import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

const mirrorBaseUrl = String.fromEnvironment('UPDATE_MIRROR_URL');

bool validMirror(String value) {
  final uri = Uri.tryParse(value);
  return uri != null &&
      uri.scheme == 'https' &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty &&
      uri.path.isEmpty &&
      !uri.hasQuery &&
      !uri.hasFragment;
}

String normalizeUpdateSource(Object? value) => switch (value) {
  'github' => 'github',
  'cloudflare' => 'cloudflare',
  _ => 'auto',
};

enum UpdateSource { github, cloudflare }

Uri mirrorUrl(String baseUrl, String version, String name) {
  final origin = Uri.parse(baseUrl);
  return origin.replace(
    pathSegments: ['releases', 'download', 'v$version', name],
  );
}

typedef SourceChanged = void Function(UpdateSource? source);

/// Race real transfers. Time to the first 256 KiB includes connection setup,
/// redirects and time to first byte. Keep the winning stream and file open.
Future<File> downloadInstaller({
  required Dio client,
  required Directory staging,
  required Map<UpdateSource, Uri> urls,
  required int size,
  required Future<bool> Function(File) verify,
  required CancelToken cancel,
  required ProgressCallback progress,
  required SourceChanged changed,
  Duration probe = const Duration(seconds: 3),
}) async {
  final active = <UpdateSource, CancelToken>{};
  final received = <UpdateSource, int>{};
  UpdateSource? winner;
  Timer? timer;
  final headersReady = <UpdateSource>{};
  UpdateSource? interrupted;

  void choose(UpdateSource source) {
    if (winner != null || cancel.isCancelled) return;
    winner = source;
    timer?.cancel();
    for (final entry in active.entries) {
      if (entry.key != source) {
        interrupted = entry.key;
        entry.value.cancel();
      }
    }
    changed(source);
    progress(received[source] ?? 0, size);
  }

  void checkCancel() {
    if (cancel.cancelError case final error?) throw error;
  }

  checkCancel();
  unawaited(
    cancel.whenCancel.then((_) {
      for (final token in active.values) {
        token.cancel();
      }
    }),
  );

  Future<File> run(UpdateSource source) async {
    checkCancel();
    final token = active[source] = CancelToken();
    final file = File(p.join(staging.path, source.name));
    try {
      final response = await client.get<ResponseBody>(
        urls[source]!.toString(),
        options: Options(responseType: ResponseType.stream),
        cancelToken: token,
      );
      final length = response.headers.value(Headers.contentLengthHeader);
      if (response.statusCode != 200 ||
          (length != null && int.tryParse(length) != size) ||
          response.headers
                  .value(Headers.contentTypeHeader)
                  ?.startsWith('text/html') ==
              true) {
        await response.data?.stream
            .listen(null, onError: (Object _) {})
            .cancel();
        throw const FormatException('Unexpected installer response');
      }
      headersReady.add(source);
      var count = 0;
      final sink = file.openWrite();
      try {
        await sink.addStream(
          response.data!.stream.map((chunk) {
            checkCancel();
            if (token.cancelError case final error?) throw error;
            count += chunk.length;
            if (count > size) {
              throw const FormatException('Unexpected installer size');
            }
            received[source] = count;
            if (winner == source) {
              progress(count, size);
            } else if (count >= 256 * 1024 || count == size) {
              choose(source);
            }
            return chunk;
          }),
        );
      } finally {
        await sink.close();
      }
      checkCancel();
      if (count != size || !await verify(file)) {
        throw const FormatException(
          'The installer failed integrity verification',
        );
      }
      checkCancel();
      return file;
    } finally {
      active.remove(source);
      token.cancel();
    }
  }

  if (urls.length == 1) {
    choose(urls.keys.single);
    return run(urls.keys.single);
  }
  changed(null);
  timer = Timer(probe, () {
    if (active.isEmpty) return;
    // With no body data, prefer the first valid response headers. On a
    // complete tie try the mirror first, retaining GitHub as the fallback.
    final best = active.keys.reduce(
      (a, b) => (received[a] ?? 0) >= (received[b] ?? 0) ? a : b,
    );
    if ((received[best] ?? 0) > 0) {
      choose(best);
    } else {
      choose(
        headersReady.firstWhere(
          active.containsKey,
          orElse: () => active.containsKey(UpdateSource.cloudflare)
              ? UpdateSource.cloudflare
              : best,
        ),
      );
    }
  });
  // Wait for the losing writer to close before reusing its file or staging area.
  final failures = <UpdateSource, Object>{};
  File? result;
  try {
    await Future.wait(
      urls.keys.map((source) async {
        try {
          result = await run(source);
        } catch (error) {
          failures[source] = error;
          if (winner == null && active.length == 1) choose(active.keys.single);
        }
      }),
    );
  } finally {
    timer.cancel();
  }
  checkCancel();
  if (result != null) return result!;
  if (winner == null) throw failures.values.first;
  final fallback = interrupted;
  if (fallback == null) throw failures[winner]!;
  winner = null;
  received.clear();
  choose(fallback);
  return run(fallback);
}
