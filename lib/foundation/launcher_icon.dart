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

/// Mobile launchers own the preference. Desktop windows need to reapply it
/// each time, so keep it local and outside the backup settings.
class LauncherIcons extends ChangeNotifier {
  static const _channel = MethodChannel('venera/launcher_icon');
  LauncherIcon _current = LauncherIcon.dawn;
  LauncherIcon get current => _current;
  bool _busy = false;
  bool get busy => _busy;

  File get _file => File('${App.dataPath}/launcher-icon.txt');

  Future<void> initialize() async {
    try {
      final name = App.isMobile
          ? await _channel.invokeMethod<String>('current')
          : await _file.exists()
          ? (await _file.readAsString()).trim()
          : null;
      final icon =
          LauncherIcon.values
              .where((i) => i.name.toLowerCase() == name)
              .firstOrNull ??
          LauncherIcon.dawn;
      if (App.isDesktop) await _apply(icon);
      _current = icon;
      notifyListeners();
    } catch (e) {
      Log.warning('Launcher icon', 'Could not restore icon: $e');
    }
  }

  Future<void> _apply(LauncherIcon icon) async {
    if (App.isMobile) {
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
    if (_busy || icon == _current) return;
    _busy = true;
    notifyListeners();
    try {
      await _apply(icon);
      if (App.isDesktop) {
        await writeStringAtomically(_file, icon.name.toLowerCase());
      }
      _current = icon;
    } catch (_) {
      if (App.isDesktop) await _apply(_current);
      rethrow;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}
