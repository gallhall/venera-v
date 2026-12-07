import 'dart:async';

/// Coordinates one lookup from startup through platform cleanup.
class VideoSniffOperation<T> {
  VideoSniffOperation(this._onCleanupError);

  final void Function(Object, StackTrace) _onCleanupError;
  final _result = Completer<T>();
  final _cleanup = <FutureOr<void> Function()>[];

  bool get finished => _result.isCompleted;

  void onClose(FutureOr<void> Function() close) => _cleanup.add(close);

  void found(T result) {
    if (!finished) _result.complete(result);
  }

  Future<T> run({
    required Duration timeout,
    required Future<void> Function() start,
    required Object Function() timeoutError,
  }) async {
    final timer = Timer(timeout, () {
      if (!finished) _result.completeError(timeoutError());
    });
    unawaited(
      Future<void>.sync(start).then<void>(
        (_) {},
        onError: (Object error, StackTrace stack) {
          if (!finished) _result.completeError(error, stack);
        },
      ),
    );
    try {
      return await _result.future;
    } finally {
      timer.cancel();
      await Future.wait(
        _cleanup.map((close) async {
          try {
            await Future<void>.sync(close).timeout(const Duration(seconds: 2));
          } catch (error, stack) {
            _onCleanupError(error, stack);
          }
        }),
      );
      _cleanup.clear();
    }
  }
}
