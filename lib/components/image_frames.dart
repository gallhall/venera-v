part of 'components.dart';

/// Shares stream ownership between covers and reader images. Frame rendering,
/// progress and errors stay with the respective widgets.
class AppImageFrames {
  AppImageFrames({required this.changed, this.onError, this.onFirstFrame});
  final VoidCallback changed;
  final void Function(Object, StackTrace?)? onError;
  final void Function(bool synchronous)? onFirstFrame;
  ImageChunkEvent? progress;
  Object? error;
  int? frame;
  bool synchronous = false;

  late final listener = ImageStreamListener(
    (next, sync) {
      if (frame == null) onFirstFrame?.call(sync);
      replace(next);
      progress = null;
      error = null;
      frame = (frame ?? -1) + 1;
      synchronous |= sync;
      changed();
    },
    onChunk: (event) {
      progress = event;
      error = null;
      changed();
    },
    onError: (Object exception, StackTrace? stack) {
      error = exception;
      changed();
      onError?.call(exception, stack);
    },
  );
  ImageStream? stream;
  ImageInfo? info;
  bool _listening = false;
  ImageStreamCompleterHandle? _keepAlive;

  void replace(ImageInfo? next) {
    final previous = info;
    info = next;
    if (previous != null && !identical(previous, next)) {
      SchedulerBinding.instance.addPostFrameCallback((_) => previous.dispose());
    }
  }

  void change(ImageStream next, {required bool gapless}) {
    if (stream?.key == next.key) return;
    final resume = _listening;
    pause();
    _keepAlive?.dispose();
    _keepAlive = null;
    if (!gapless) replace(null);
    progress = null;
    error = null;
    frame = null;
    synchronous = false;
    stream = next;
    if (resume) listen();
  }

  void listen() {
    if (_listening) return;
    _listening = true;
    stream!.addListener(listener);
    _keepAlive?.dispose();
    _keepAlive = null;
  }

  void pause({bool keepStreamAlive = false}) {
    if (!_listening) return;
    if (keepStreamAlive) _keepAlive ??= stream?.completer?.keepAlive();
    stream!.removeListener(listener);
    _listening = false;
  }

  void dispose() {
    pause();
    _keepAlive?.dispose();
    replace(null);
  }
}
