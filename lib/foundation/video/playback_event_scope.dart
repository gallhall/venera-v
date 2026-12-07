import 'dart:async';

/// Keeps subscriptions for the stream currently used by a playback consumer.
class PlaybackEventScope {
  final _subscriptions = <StreamSubscription>[];
  var _generation = 0;
  bool Function()? _isCurrent;

  void follow(bool Function() isCurrent) {
    clear();
    _isCurrent = isCurrent;
  }

  void listen<T>(Stream<T> stream, void Function(T) onEvent) {
    final generation = _generation;
    final isCurrent = _isCurrent!;
    _subscriptions.add(
      stream.listen((event) {
        if (generation == _generation && isCurrent()) onEvent(event);
      }),
    );
  }

  void clear() {
    _generation++;
    _isCurrent = null;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
  }
}
