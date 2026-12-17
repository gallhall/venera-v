import 'dart:async';

import 'package:flutter/services.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:venera/foundation/log.dart';
import 'package:volume_controller/volume_controller.dart';

/// Owned by the page because fullscreen replaces the controls mid-playback.
class PlaybackLevels {
  PlaybackLevels({required this.isIOS});

  final bool isIOS;
  static const _iosVolume = MethodChannel('venera/player_volume');
  final _screen = ScreenBrightness.instance;
  double brightness = 0.5;
  bool _changed = false;
  bool _disposed = false;
  bool? _originalAnimation;
  bool _volumeAttached = false;
  Future<void>? _reading;
  double _pendingDelta = 0;

  Future<void> refreshBrightness() => _reading ??= _read().whenComplete(() {
    _reading = null;
  });

  Future<void> _read() async {
    if (isIOS && _originalAnimation == null) {
      try {
        _originalAnimation = await _screen.isAnimate;
      } catch (_) {
        _originalAnimation = true;
      }
      if (_disposed) return;
    }
    try {
      final value = await _screen.application;
      if (_disposed) return;
      brightness = value;
    } catch (e) {
      Log.warning('Video', 'Failed to read brightness: $e');
    }
    if (_disposed) return;
    if (_pendingDelta != 0) {
      final delta = _pendingDelta;
      _pendingDelta = 0;
      _apply(delta);
    }
  }

  void adjustBrightness(double delta) {
    // The first drag update can precede the platform's reply. Apply it to
    // the real starting level instead of overwriting it with a stale value.
    if (_reading != null) {
      _pendingDelta += delta;
      return;
    }
    _apply(delta);
  }

  void _apply(double delta) {
    brightness = (brightness + delta).clamp(0.0, 1.0);
    if (_originalAnimation == true && !_changed) {
      unawaited(_animate(false));
    }
    _changed = true;
    _screen.setApplicationScreenBrightness(brightness).catchError((Object e) {
      Log.warning('Video', 'Failed to set brightness: $e');
    });
  }

  Future<void> _animate(bool enabled) async {
    try {
      await _screen.setAnimate(enabled);
    } catch (e) {
      Log.warning('Video', 'Failed to configure brightness animation: $e');
    }
  }

  void prepareVolume() {
    if (!isIOS || _volumeAttached) return;
    _volumeAttached = true;
    unawaited(_volumeCall('attach'));
  }

  Future<void> _volumeCall(String method, [double? value]) async {
    try {
      await _iosVolume.invokeMethod<void>(method, value);
    } catch (e) {
      Log.warning('Video', 'Failed to $method player volume: $e');
    }
  }

  void setVolume(double value) {
    if (isIOS) {
      prepareVolume();
      unawaited(_volumeCall('set', value));
    } else {
      VolumeController.instance.setVolume(value).catchError((Object e) {});
    }
  }

  void dispose() {
    _disposed = true;
    if (_volumeAttached) unawaited(_volumeCall('detach'));
    if (_changed) {
      _screen.resetApplicationScreenBrightness().catchError((Object e) {
        Log.warning('Video', 'Failed to reset brightness: $e');
      });
    }
    if (_changed && _originalAnimation == true) unawaited(_animate(true));
  }
}
