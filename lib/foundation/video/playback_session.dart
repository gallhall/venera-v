import 'playback_event_scope.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/foundation/video/player_service.dart';
import 'package:venera/foundation/video/stream_lease.dart';
import 'package:venera/utils/translations.dart';

abstract interface class PlayInfoLoader {
  Future<Res<VideoPlayInfo>> load();
  /// Downloaded episodes have no links to load again.
  bool get canReload;
}

abstract interface class PlaybackEngines {
  Future<VideoPlayback?> pick(VideoPlaySource source, VideoStreamRequest request);
  /// Why no engine could be loaded, if [pick] returned null.
  String? get error;
}

enum PeerHint { none, searching, switching }

sealed class PlaybackEvent {}

class PlaybackStarted extends PlaybackEvent {
  PlaybackStarted(this.position, this.openTime, this.duration);
  final Duration position;
  final DateTime openTime;
  final Duration duration;
}

/// The current stream advanced or completed after opening.
class PlaybackAdvanced extends PlaybackEvent {}

class PlaybackSwitched extends PlaybackEvent {
  PlaybackSwitched(this.name);
  final String name;
}

class PlaybackResumed extends PlaybackEvent {}

class PlaybackEnded extends PlaybackEvent {}

class PlaybackInterrupted extends PlaybackEvent {
  PlaybackInterrupted(this.position);
  final Duration position;
}

class PlaybackExhausted extends PlaybackEvent {
  PlaybackExhausted(this.reason, this.position);
  final String reason;
  final Duration position;
}

Timer _timer(Duration duration, void Function() callback,
    {bool periodic = false}) => periodic
    ? Timer.periodic(duration, (_) => callback())
    : Timer(duration, callback);

/// Owns the attempts to play one episode. Engines remain owned by the page.
class PlaybackSession extends ChangeNotifier {
  PlaybackSession({
    required this.loader,
    required this.engines,
    required this.autoSwitch,
    required this.startupLimit,
    StreamOpener? opener,
    StreamTimerFactory? timers,
    this.preferredStream,
    // The page kept its last duration across episode loads as well as opens.
    Duration initialDuration = Duration.zero,
  }) : _duration = initialDuration,
        opener = opener ?? StreamOpener(),
        timers = timers ?? _timer;

  final PlayInfoLoader loader;
  final PlaybackEngines engines;
  final bool Function() autoSwitch;
  final Duration Function() startupLimit;
  final String? Function()? preferredStream;
  final StreamOpener opener;
  final StreamTimerFactory timers;
  final _events = StreamController<PlaybackEvent>.broadcast(sync: true);
  Stream<PlaybackEvent> get events => _events.stream;

  VideoPlayInfo? _playInfo;
  VideoPlayInfo? get playInfo => _playInfo;
  int _streamIndex = 0;
  int get streamIndex => _streamIndex;
  bool _isLoading = false;
  bool get isLoading => _isLoading;
  bool _started = false;
  bool get started => _started;
  String? _error;
  String? get error => _error;
  VideoPlayback? _active;
  VideoPlayback? get active => _active;
  StreamLease? _lease;
  StreamLease? get lease => _lease;
  PeerHint _peerHint = PeerHint.none;
  PeerHint get peerHint => _peerHint;
  Timer? _peerHintTimer;
  VoidCallback? _stopPeerHint;

  /// Refresh the swarm in place; playback and cached pieces stay open.
  Future<void> retryPeers() async {
    try {
      await _lease?.retryPeers();
    } catch (e) {
      Log.warning('Torrent', 'Could not refresh peers: $e');
    }
  }
  Duration _openedAt = Duration.zero;
  Duration get openedAt => _openedAt;
  Duration? _lastValidPosition;
  Duration? get lastValidPosition => _lastValidPosition;
  Duration? _pendingSeek;
  Duration? get pendingSeek => _pendingSeek;
  bool _explicitZeroSeek = false;
  bool get explicitZeroSeek => _explicitZeroSeek;
  bool _openingMedia = false;
  bool _startPositionSettled = false;

  /// Whether the active player's position reflects the opened stream (rather
  /// than an uninitialized 0:00 while opening/seeking after a switch).
  bool get canSaveCurrentPosition =>
      _started &&
      !_openingMedia &&
      (_startPositionSettled || _pendingSeek != null || _explicitZeroSeek);

  Duration get effectivePosition =>
      _pendingSeek ??
      (_explicitZeroSeek
          ? Duration.zero
          : (canSaveCurrentPosition && _active != null
              ? _active!.currentPosition
              : (_lastValidPosition ?? _openedAt)));

  bool get recovering => _recovery != null && !_started;
  bool get hasRecovery => _recovery != null;
  int get openAttempt => _openToken;
  int? get nextUntriedStream => _playInfo == null ? null
      : Iterable.generate(_playInfo!.sources.length)
          .where((i) => i != _streamIndex && !_failedSources.contains(i))
          .firstOrNull;

  int? _failCurrentStream({required bool opening}) {
    final info = _playInfo!;
    _failedSources.add(_streamIndex);
    // A magnet can rescue a failed torrent file download. Once opened,
    // all links for the same swarm would repeat a playback failure.
    if (!opening && info.isTorrent) {
      _failedSources.addAll(Iterable.generate(info.sources.length));
    }
    return nextUntriedStream;
  }

  final _failedSources = <int>{};
  final _retriedSources = <int>{};
  final _playbackEvents = PlaybackEventScope();
  StreamStartupWatch? _startupWatch;
  Timer? _retryTimer;
  (String, int?)? _leaseInput;
  _Recovery? _recovery;
  // The player reports a seek before playing. Require progress beyond
  // the requested start, rather than duration/playing metadata alone.
  bool _playbackAdvanced = false;
  Duration _duration;
  DateTime _openTime = DateTime.now();
  int _openToken = 0;
  int _loadToken = 0;
  int _errorHandledFor = -1;
  bool _disposed = false;
  bool _paused = false;

  void _changed() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _change(void Function() change) {
    change();
    _changed();
  }

  void _emit(PlaybackEvent event) {
    if (!_disposed && !_paused) {
      _events.add(event);
    }
  }

  Future<void> start({Duration? at}) async {
    if (_disposed) {
      return;
    }
    _paused = false;
    _openedAt = at ?? Duration.zero;
    _lastValidPosition = at;
    _pendingSeek = null;
    _explicitZeroSeek = false;
    _openingMedia = false;
    _startPositionSettled = false;
    _started = false;
    var token = ++_loadToken;
    ++_openToken;
    cancelStartupWatch();
    var releasing = _releaseLease();
    var previous = _active;
    _active = null;
    _isLoading = true;
    _error = null;
    _playInfo = null;
    _recovery = null;
    _changed();
    if (_disposed || token != _loadToken) {
      return;
    }
    await previous?.pause();
    await releasing;
    if (_disposed || token != _loadToken) {
      return;
    }
    Res<VideoPlayInfo> res;
    try {
      res = await loader.load();
    } catch (e) {
      res = Res.error('$e');
    }
    if (_disposed || token != _loadToken) {
      return;
    }
    _isLoading = false;
    if (res.error || res.data.sources.isEmpty) {
      _error = res.error ? res.errorMessage! : "Playback failed".tl;
      _changed();
      await _exhaust(_error!, _openedAt);
      return;
    }
    _playInfo = res.data;
    _failedSources.clear();
    _retriedSources.clear();
    final preferred = preferredStream?.call();
    final initialIndex = preferred == null
        ? 0
        : res.data.sources.indexWhere((s) => s.name == preferred);
    unawaited(_openSource(initialIndex >= 0 ? initialIndex : 0, start: at));
  }

  void _listenTo(VideoPlayback p) {
    final token = _openToken;
    _playbackEvents
      ..follow(() =>
          !_disposed && !_paused && token == _openToken && identical(_active, p))
      ..listen(p.errors, _onPlayerError)
      ..listen(p.interrupted, _onInterrupted)
      ..listen(p.duration, (d) {
        if (_openingMedia) return;
        _duration = d;
        if (d > Duration.zero && !_started && !autoSwitch()) {
          _markStarted();
        }
      })
      ..listen(p.completed, (completed) {
        if (_openingMedia) return;
        // A stream opened near its end may finish before its position
        // is seen to advance; with a known duration it did play.
        if (completed && !_playbackAdvanced && _duration > Duration.zero) {
          _playbackAdvanced = true;
          _startPositionSettled = true;
          _clearPeerHint();
          cancelStartupWatch();
          _markStarted();
          _emit(PlaybackAdvanced());
        }
        if (!completed || !_started || _isLoading) {
          return;
        }
        _recovery = null;
        _emit(PlaybackEnded());
      })
      ..listen(p.position, (position) {
        if (_openingMedia) return;
        final pending = _pendingSeek;
        if (pending != null) {
          if ((position - pending).abs() < const Duration(seconds: 1)) {
            _pendingSeek = null;
            _startPositionSettled = true;
          }
        } else if (!_startPositionSettled) {
          if (_openedAt == Duration.zero) {
            if (position > Duration.zero || _explicitZeroSeek) {
              _startPositionSettled = true;
            }
          } else if (position > _openedAt ||
              (position - _openedAt).abs() <= const Duration(seconds: 2)) {
            _startPositionSettled = true;
          }
        }
        if (_startPositionSettled &&
            _pendingSeek == null &&
            (position > Duration.zero || _explicitZeroSeek)) {
          _lastValidPosition = position;
        }
        if (!_playbackAdvanced &&
            p.isPlaying && !p.isBuffering && position > _openedAt) {
          _playbackAdvanced = true;
          _startPositionSettled = true;
          _clearPeerHint();
          cancelStartupWatch();
          _markStarted();
          _emit(PlaybackAdvanced());
        }
        var r = _recovery;
        // A later break starts over once playback is well past this one.
        if (r != null && r.restored && position > r.position + _recovered) {
          _recovery = null;
        }
      });
  }

  void _markStarted() {
    if (_started) {
      return;
    }
    _started = true;
    _emit(PlaybackStarted(_openedAt, _openTime, _duration));
    var r = _recovery;
    if (r != null && !r.restored) {
      r.restored = true;
      _emit(PlaybackResumed());
    }
    _changed();
  }

  void _clearPeerHint() {
    var changed = _peerHint != PeerHint.none;
    _peerHintTimer?.cancel();
    _stopPeerHint?.call();
    _stopPeerHint = null;
    _peerHint = PeerHint.none;
    if (changed) {
      _changed();
    }
  }

  void _watchPeerHint(StreamLease opening) {
    _clearPeerHint();
    if (!opening.isTorrent) {
      return;
    }
    var status = opening.status;
    var waited = false;
    var received = false;
    void update() {
      if (_disposed || !identical(_lease, opening)) {
        return;
      }
      var hint = _peerHint;
      var value = status?.value;
      received = received || (value?.receiving ?? false);
      // Peers that have sent data are slow rather than useless.
      var connected = (value?.usable ?? false) ||
          received && (value?.peers ?? 0) > 0;
      if (connected || _playbackAdvanced) {
        hint = PeerHint.none;
      } else if (waited && hint != PeerHint.switching && !_paused) {
        hint = PeerHint.searching;
      }
      if (hint != _peerHint) {
        _peerHint = hint;
        _changed();
      }
    }
    status?.addListener(update);
    _stopPeerHint = () => status?.removeListener(update);
    _peerHintTimer = timers(const Duration(seconds: 30), () {
      waited = true;
      update();
    });
  }

  Future<void> _releaseLease() async {
    _clearPeerHint();
    var previous = _lease;
    _lease = null;
    _leaseInput = null;
    await previous?.release();
  }

  Future<void> _openSource(int index, {Duration? start}) async {
    if (_disposed) {
      return;
    }
    _openedAt = start ?? Duration.zero;
    if (start != null) {
      _lastValidPosition = start;
      if (start > Duration.zero) {
        _explicitZeroSeek = false;
      }
    }
    _pendingSeek = null;
    _startPositionSettled = false;
    var info = _playInfo;
    if (info == null) {
      return;
    }
    var token = ++_openToken;
    _openingMedia = true;
    _active = null;
    _change(() {
      _streamIndex = index;
      _error = null;
      _started = false;
    });
    if (_disposed || token != _openToken) {
      return;
    }
    _startupWatch?.cancel();
    _playbackAdvanced = false;
    // A torrent stays open across retries; an HTTP stream is prepared again.
    var input = (info.sources[index].url, info.torrentEpisode);
    if (_lease == null || !info.isTorrent || _leaseInput != input) {
      var previous = _lease;
      var next = opener.open(info, index);
      _lease = next;
      _leaseInput = input;
      _changed();
      await previous?.release();
      if (_disposed || token != _openToken) {
        return;
      }
    }
    var opening = _lease!;
    _watchPeerHint(opening);
    if (autoSwitch()) {
      void timedOut() {
        if (!_disposed && token == _openToken && !_playbackAdvanced &&
            autoSwitch()) {
          if (opening.isTorrent) {
            _peerHint = PeerHint.switching;
            _changed();
          }
          _started = false;
          _onPlayerError("Playback start timed out".tl);
        }
      }
      void arm() => _startupWatch = opening.watchStartup(
            opening.isTorrent ? const Duration(seconds: 45) : startupLimit(),
            timedOut,
          );
      _armStartupWatch = () {
        if (!_disposed && token == _openToken && !_playbackAdvanced) arm();
      };
      arm();
    }
    VideoStreamRequest request;
    try {
      request = await opening.ready;
      if (_disposed || token != _openToken) {
        return;
      }
      _changed();
    } catch (e) {
      if (identical(_lease, opening)) {
        unawaited(_releaseLease());
      }
      if (!_disposed && token == _openToken) {
        // A torrent file that failed to download may still work as a
        // magnet. Otherwise retrying the same release would wait as long
        // again, so go on to the next line or source.
        final next = _failCurrentStream(opening: true);
        if (next != null) {
          Log.warning('Video', 'Torrent failed, trying $next: $e');
          unawaited(_openSource(next, start: start));
        } else {
          await _exhaust('$e', _openedAt);
        }
      }
      return;
    }
    try {
      if (_disposed || token != _openToken) {
        return;
      }
      var next = await engines.pick(info.sources[index], request);
      if (_disposed || token != _openToken) {
        return;
      }
      if (next == null) {
        _startupWatch?.cancel();
        unawaited(_releaseLease());
        _change(() {
          _active = null;
          _error = "${"Failed to load the video engine".tl}\n${engines.error}";
        });
        return;
      }
      _active = next;
      _listenTo(next);
      _changed();
      if (_disposed || token != _openToken) {
        return;
      }
      // Scheme and host only: query strings carry tokens.
      var uri = Uri.tryParse(request.url);
      Log.info('Video', 'Opening source ${index + 1}/${info.sources.length} '
          'with media_kit: '
          '${uri == null ? '?' : uri.isScheme('file') || uri.scheme.isEmpty
              ? 'local file' : '${uri.scheme}://${uri.host}'}');
      _openTime = DateTime.now();
      _openingMedia = true;
      try {
        await next.open(request, start: start);
      } finally {
        if (token == _openToken) {
          _openingMedia = false;
        }
      }
    } catch (e) {
      if (token == _openToken) {
        _openingMedia = false;
      }
      if (!_disposed && token == _openToken) {
        _onPlayerError(e.toString());
      }
    }
  }

  void _onPlayerError(String message) {
    Log.warning('Video', message);
    var info = _playInfo;
    if (_disposed || info == null || _started || _isLoading) return;
    if (_errorHandledFor == _openToken) return;
    _errorHandledFor = _openToken;
    _startupWatch?.cancel();
    // Playback is being brought back: the attempts go on there.
    if (_recovery != null) {
      _recover();
      return;
    }
    // Opening a stream takes several requests (a DASH stream fetches every
    // quality's init segment), so a single dropped one fails it: try the
    // same source again once first. A local BT stream has no such requests,
    // and opening it again would wait as long again.
    if (!info.isTorrent && _retriedSources.add(_streamIndex)) {
      var token = ++_openToken;
      var index = _streamIndex;
      _active?.pause();
      _active = null;
      _changed();
      if (_disposed || token != _openToken) {
        return;
      }
      _retryTimer?.cancel();
      _retryTimer = timers(const Duration(seconds: 1), () {
        if (!_disposed && token == _openToken && !_isLoading) {
          _openSource(index, start: _openedAt == Duration.zero ? null : _openedAt);
        }
      });
      return;
    }
    final next = _failCurrentStream(opening: false);
    if (next != null) {
      _emit(PlaybackSwitched(info.sources[next].name));
      _openSource(next, start: _openedAt);
    } else {
      _exhaust(message, _openedAt);
    }
  }

  /// How far playback goes on after it was brought back for that to be
  /// done.
  static const _recovered = Duration(seconds: 10);

  /// The stream broke off while it played: it is opened again where it
  /// stopped, rather than taken as played to the end.
  void _onInterrupted(String reason) {
    Log.warning('Video', 'Playback interrupted: $reason');
    var p = _active;
    if (_disposed || p == null || _playInfo == null || _isLoading) return;
    // It never played: it failed to open.
    if (!_started) return _onPlayerError(reason);
    var position = effectivePosition;
    _emit(PlaybackInterrupted(position));
    var r = _recovery;
    // Broke off again right after it came back: the attempts go on.
    if (r == null || position > r.position + _recovered) {
      _recovery = _Recovery(position, reason);
    }
    _recover();
  }

  /// The next attempt to play on where the stream broke off: the same
  /// stream again, as the connection may only have dropped; then the links
  /// loaded again from the source, as links expire; then the other
  /// sources. Shows the error once none plays.
  Future<void> _recover() async {
    var r = _recovery;
    var info = _playInfo;
    if (_disposed || r == null || info == null) return;
    var start = r.position == Duration.zero ? null : r.position;
    var attempt = r.attempts++;
    _change(() => r.restored = false);
    if (_disposed) {
      return;
    }
    if (attempt == 0) return _openSource(_streamIndex, start: start);
    // Not for a downloaded episode, which has no links.
    if (attempt == 1 && loader.canReload) {
      var token = _loadToken;
      var opening = _openToken;
      var name = info.sources[_streamIndex].name;
      Res<VideoPlayInfo> res;
      try {
        res = await loader.load();
      } catch (e) {
        res = Res.error('$e');
      }
      if (_disposed ||
          token != _loadToken ||
          opening != _openToken ||
          _recovery != r) {
        return;
      }
      if (!res.error && res.data.sources.isNotEmpty) {
        var sources = res.data.sources;
        var index = sources.indexWhere((s) => s.name == name);
        _change(() {
          _playInfo = res.data;
          _failedSources.clear();
          _retriedSources.clear();
        });
        return _openSource(index < 0 ? 0 : index, start: start);
      }
      Log.warning(
        'Video',
        'Could not load the links again: ${res.errorMessage}',
      );
      info = _playInfo!;
    }
    final next = _failCurrentStream(opening: false);
    if (next == null) {
      await _exhaust(r.reason, r.position);
      return;
    }
    _emit(PlaybackSwitched(info.sources[next].name));
    return _openSource(next, start: start);
  }

  Future<void> _exhaust(String message, Duration position) async {
    if (_disposed) {
      return;
    }
    cancelStartupWatch();
    if (!autoSwitch()) {
      unawaited(_releaseLease());
      _error = message;
      _changed();
      _emit(PlaybackExhausted(message, position));
      return;
    }
    var token = ++_openToken;
    var previous = _active;
    _active = null;
    _started = false;
    _changed();
    await previous?.pause();
    if (_disposed || token != _openToken) {
      return;
    }
    _emit(PlaybackExhausted(message, position));
  }

  /// Tracks the user's latest explicit seek target so recovery, stream
  /// switching and history saving never revert to a stale position.
  void notifySeek(Duration target) {
    if (_disposed) return;
    if (target < Duration.zero) target = Duration.zero;
    _pendingSeek = target;
    _lastValidPosition = target;
    _openedAt = target;
    _explicitZeroSeek = target == Duration.zero;
    _startPositionSettled = true;
    _recovery = null;
  }

  /// Clears a failed pending seek so subsequent operations fall back to the
  /// player's actual position rather than the rejected target.
  void cancelPendingSeek(Duration target) {
    if (_disposed || _pendingSeek != target) return;
    _pendingSeek = null;
    if (target == Duration.zero) {
      _explicitZeroSeek = false;
    }
    final p = _active;
    if (p != null && !_openingMedia && p.currentPosition > Duration.zero) {
      _lastValidPosition = p.currentPosition;
      _openedAt = p.currentPosition;
      _explicitZeroSeek = false;
    }
  }

  void pickStream(int index, {Duration? at}) {
    if (_disposed) {
      return;
    }
    _paused = false;
    _loadToken++;
    _isLoading = false;
    _failedSources.remove(index);
    _recovery = null;
    var start = at ?? effectivePosition;
    _openSource(index, start: start == Duration.zero ? null : start);
  }

  void cancelStartupWatch() => _startupWatch?.cancel();

  /// Arms the startup watch of the stream opening again, with its full time.
  void Function()? _armStartupWatch;

  /// Whether [holdStartupWatch] stopped a startup watch.
  bool _startupHeld = false;

  /// Stops the startup watch while playback is paused on purpose, e.g. in
  /// the background: no progress then is no failure of the stream.
  void holdStartupWatch() {
    if (_playbackAdvanced || _armStartupWatch == null) return;
    _startupWatch?.cancel();
    _startupHeld = true;
  }

  /// Playback goes on after [holdStartupWatch]: the stream has its full
  /// startup time again.
  void resumeStartupWatch() {
    if (!_startupHeld) return;
    _startupHeld = false;
    _armStartupWatch?.call();
  }

  /// The page found no further line or work to try.
  Future<void> finishFailure(String reason) async {
    if (_disposed) {
      return;
    }
    _isLoading = false;
    _error = reason;
    _changed();
    await _releaseLease();
  }

  Future<void> pause() async {
    if (_disposed) {
      return;
    }
    _paused = true;
    ++_openToken;
    ++_loadToken;
    _isLoading = false;
    cancelStartupWatch();
    _retryTimer?.cancel();
    _peerHintTimer?.cancel();
    await _active?.pause();
  }

  /// Reattach after a page-level target lookup failed.
  void resume() {
    if (!_disposed) {
      _paused = false;
      var p = _active;
      if (p != null) {
        _listenTo(p);
      }
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    ++_openToken;
    ++_loadToken;
    cancelStartupWatch();
    _retryTimer?.cancel();
    _playbackEvents.clear();
    super.dispose();
    await _releaseLease();
    await _events.close();
  }
}

class _Recovery {
  _Recovery(this.position, this.reason);
  final Duration position;
  final String reason;
  int attempts = 0;
  bool restored = false;
}
