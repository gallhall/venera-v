import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/launcher_icon.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const window = MethodChannel('window_manager');
  const launcher = MethodChannel('venera/launcher_icon');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('launcher-icons-');
    App.dataPath = dir.path;
    calls.clear();
    for (final channel in [window, launcher]) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
    }
  });
  tearDown(() async {
    for (final channel in [window, launcher]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
    await dir.delete(recursive: true);
  });
  test('all icon choices have bundled PNG and Windows assets', () async {
    for (final icon in LauncherIcon.values) {
      expect((await rootBundle.load(icon.preview)).getUint32(0), 0x89504e47);
      expect(
        (await rootBundle.load('${icon.asset}.ico')).getUint32(0),
        0x00000100,
      );
    }
  });
  test(
    'desktop restores a local preference and can reset to Dawn',
    () async {
      final icons = LauncherIcons();
      await icons.initialize();
      expect(icons.current, LauncherIcon.dawn);
      for (final icon in [
        LauncherIcon.polar,
        LauncherIcon.wovenDawn,
        LauncherIcon.wovenPolar,
        LauncherIcon.classic,
        LauncherIcon.dawn,
      ]) {
        await icons.select(icon);
        final restored = LauncherIcons();
        await restored.initialize();
        expect(restored.current, icon);
      }
      expect(calls.length, 11);
      expect(dir.listSync().single.path, endsWith('launcher-icon.txt'));
    },
    skip: !App.isDesktop,
  );
  test(
    'failed platform switch preserves the current icon and unlocks the picker',
    () async {
      final icons = LauncherIcons();
      await icons.select(LauncherIcon.classic);
      messenger.setMockMethodCallHandler(
        App.isMacOS ? launcher : window,
        (_) async => throw PlatformException(code: 'failed'),
      );
      await expectLater(
        icons.select(LauncherIcon.polar),
        throwsA(isA<PlatformException>()),
      );
      expect(icons.current, LauncherIcon.classic);
      expect(icons.busy, isFalse);
      expect(
        File('${dir.path}/launcher-icon.txt').readAsStringSync(),
        'classic',
      );
    },
    skip: !App.isDesktop,
  );
}
