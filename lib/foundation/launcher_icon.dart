import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';
import 'package:venera/utils/io.dart'
    show isWindowsInstallerBuild, writeStringAtomically;
import 'platform/app_channel.dart';
import 'app.dart';
import 'log.dart';

enum LauncherIcon {
  dawn('Dawn', 'assets/app_icon'),
  polar('Polar', 'assets/icons/polar'),
  wovenDawn('Woven Dawn', 'assets/icons/woven_dawn'),
  wovenPolar('Woven Polar', 'assets/icons/woven_polar'),
  classic('Classic', 'assets/icons/classic');

  const LauncherIcon(this.label, this.asset);
  final String label;
  final String asset;
  String get preview => '$asset.png';
  String get desktopAsset => Platform.isWindows ? '$asset.ico' : preview;
}

final launcherIcons = LauncherIcons();

/// Keep a local preference outside backup settings. Desktop windows need to
/// reapply it each launch, and iOS alternateIconName can report nil on cold
/// launch even when the home screen icon stays changed.
class LauncherIcons extends ChangeNotifier {
  LauncherIcons({bool? isMobile, bool? isIOS})
    : _isMobile = isMobile ?? (isIOS == true ? true : null),
      _isIOS = isIOS;

  static const _channel = MethodChannel('venera/launcher_icon');
  final bool? _isMobile;
  final bool? _isIOS;

  bool get _mobile => _isMobile ?? App.isMobile;
  bool get _ios => _isIOS ?? App.isIOS;
  bool get _desktop => !_mobile;
  bool get _persistsLocally => _desktop || _ios;

  LauncherIcon _current = LauncherIcon.dawn;
  LauncherIcon get current => _current;
  bool _busy = false;
  bool _unconfirmed = false;
  bool get busy => _busy;

  File get _file => File('${App.dataPath}/launcher-icon.txt');

  LauncherIcon? _parse(String? name) {
    final normalized = name?.trim().toLowerCase();
    return LauncherIcon.values
        .where((i) => i.name.toLowerCase() == normalized)
        .firstOrNull;
  }

  Future<LauncherIcon?> _readSaved() async {
    try {
      if (!await _file.exists()) return null;
      return _parse(await _file.readAsString());
    } catch (e) {
      Log.warning('Launcher icon', 'Could not read saved icon: $e');
      return null;
    }
  }

  Future<void> _writeSaved(LauncherIcon icon) =>
      writeStringAtomically(_file, icon.name.toLowerCase());

  Future<void> _tryWriteSaved(LauncherIcon icon) async {
    try {
      await _writeSaved(icon);
    } catch (e) {
      Log.warning('Launcher icon', 'Could not save icon preference: $e');
    }
  }

  Future<void> initialize() async {
    final saved = _persistsLocally ? await _readSaved() : null;
    try {
      LauncherIcon icon;
      if (_desktop) {
        icon = saved ?? LauncherIcon.dawn;
        await _apply(icon);
      } else {
        String? raw;
        Object? nativeError;
        try {
          raw = await _channel.invokeMethod<String>('current');
        } catch (e) {
          nativeError = e;
          Log.warning('Launcher icon', 'Could not query native icon: $e');
        }
        final native = _parse(raw);
        if (_ios) {
          _unconfirmed = native == null ||
              (native == LauncherIcon.dawn && saved != null && saved != native);
          if (native != null && native != LauncherIcon.dawn) {
            icon = native;
            if (saved != native) await _tryWriteSaved(native);
          } else if (saved != null) {
            icon = saved;
            if (nativeError == null && saved != LauncherIcon.dawn) {
              Log.info(
                'Launcher icon',
                'Native icon returned "$raw"; restoring saved "${saved.name}"',
              );
            }
          } else {
            icon = LauncherIcon.dawn;
            if (nativeError == null && raw != null && native == null) {
              Log.warning(
                'Launcher icon',
                'Unrecognized native icon "$raw"; defaulting to Dawn',
              );
            }
          }
        } else {
          if (nativeError != null) return;
          icon = native ?? LauncherIcon.dawn;
        }
      }
      _current = icon;
      notifyListeners();
    } catch (e) {
      Log.warning('Launcher icon', 'Could not restore icon: $e');
    }
  }

  // Query again after cold launch, when the picker is actually opened.
  // Never invoke the system icon change dialog just to reconcile state.
  Future<void> confirmSelection() async {
    if (!_ios || !_unconfirmed || _busy) return;
    try {
      final native = _parse(await _channel.invokeMethod<String>('current'));
      if (native == null || !_unconfirmed || _busy) return;
      _unconfirmed = false;
      _current = native;
      _busy = true;
      notifyListeners();
      try {
        await _tryWriteSaved(native);
      } finally {
        _busy = false;
        notifyListeners();
      }
    } catch (error) {
      Log.warning('Launcher icon', 'Could not confirm icon: $error');
    }
  }

  Future<void> _apply(LauncherIcon icon) async {
    if (_mobile) {
      await _channel.invokeMethod<void>('select', icon.name.toLowerCase());
    } else if (App.isMacOS) {
      final data = await rootBundle.load(icon.preview);
      await _channel.invokeMethod<void>('select', Uint8List.sublistView(data));
    } else {
      final installed = Platform.isWindows && await isWindowsInstallerBuild();
      if (installed) await AppChannel.setTaskbarIcon(icon.desktopAsset);
      await windowManager.setIcon(icon.desktopAsset);
    }
  }

  Future<void> select(LauncherIcon icon) async {
    if (_busy || (icon == _current && !_unconfirmed)) return;
    _busy = true;
    notifyListeners();
    try {
      await _apply(icon);
      _unconfirmed = false;
      if (_desktop) {
        await _writeSaved(icon);
      } else if (_ios) {
        // Avoid rolling back the native icon (and re-triggering the iOS alert)
        // if writing the local mirror fails after the OS already switched it.
        await _tryWriteSaved(icon);
      }
      _current = icon;
    } catch (_) {
      if (_desktop) await _apply(_current);
      rethrow;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}
