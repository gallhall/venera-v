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
  test('iOS persists selection and restores it when native reports dawn', () async {
    messenger.setMockMethodCallHandler(launcher, (call) async {
      calls.add(call);
      if (call.method == 'current') return 'dawn';
      return null;
    });
    final icons = LauncherIcons(isMobile: true, isIOS: true);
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
      expect(
        File('${dir.path}/launcher-icon.txt').readAsStringSync(),
        icon.name.toLowerCase(),
      );
      final restored = LauncherIcons(isMobile: true, isIOS: true);
      await restored.initialize();
      expect(restored.current, icon);
    }
  });
  test('iOS restores saved icon when native query throws or returns null', () async {
    File('${dir.path}/launcher-icon.txt').writeAsStringSync('wovenpolar');
    messenger.setMockMethodCallHandler(launcher, (call) async {
      if (call.method == 'current') throw PlatformException(code: 'failed');
      return null;
    });
    final fromError = LauncherIcons(isMobile: true, isIOS: true);
    await fromError.initialize();
    expect(fromError.current, LauncherIcon.wovenPolar);

    messenger.setMockMethodCallHandler(launcher, (call) async {
      if (call.method == 'current') return null;
      return null;
    });
    final fromNull = LauncherIcons(isMobile: true, isIOS: true);
    await fromNull.initialize();
    expect(fromNull.current, LauncherIcon.wovenPolar);
  });
  test('iOS picker checks actual selection without triggering a change', () async {
    File('${dir.path}/launcher-icon.txt').writeAsStringSync('polar');
    messenger.setMockMethodCallHandler(launcher, (call) async {
      calls.add(call);
      return 'dawn';
    });
    final icons = LauncherIcons(isIOS: true);
    await icons.initialize();
    expect(icons.current, LauncherIcon.polar);
    await icons.confirmSelection();
    expect(File('${dir.path}/launcher-icon.txt').readAsStringSync(), 'dawn');
    expect(icons.current, LauncherIcon.dawn);
    expect(calls.map((call) => call.method), ['current', 'current']);
  });

  test('iOS can reapply an unconfirmed saved icon once', () async {
    File('${dir.path}/launcher-icon.txt').writeAsStringSync('polar');
    messenger.setMockMethodCallHandler(launcher, (call) async {
      calls.add(call);
      return call.method == 'current' ? 'dawn' : null;
    });
    final icons = LauncherIcons(isIOS: true);
    await icons.initialize();
    await icons.select(LauncherIcon.polar);
    await icons.select(LauncherIcon.polar);
    expect(calls.map((c) => c.method), ['current', 'select']);
    expect(calls.last.arguments, 'polar');
  });

  test('iOS backfills local file from non-default native icon', () async {
    messenger.setMockMethodCallHandler(launcher, (call) async {
      if (call.method == 'current') return 'polar';
      return null;
    });
    final icons = LauncherIcons(isMobile: true, isIOS: true);
    await icons.initialize();
    expect(icons.current, LauncherIcon.polar);
    expect(
      File('${dir.path}/launcher-icon.txt').readAsStringSync(),
      'polar',
    );
  });
  test('iOS failed select keeps previous state without rollback call', () async {
    final icons = LauncherIcons(isMobile: true, isIOS: true);
    await icons.select(LauncherIcon.classic);
    calls.clear();
    messenger.setMockMethodCallHandler(launcher, (call) async {
      calls.add(call);
      throw PlatformException(code: 'launcher_icon');
    });
    await expectLater(
      icons.select(LauncherIcon.polar),
      throwsA(isA<PlatformException>()),
    );
    expect(calls.length, 1);
    expect(calls.single.method, 'select');
    expect(calls.single.arguments, 'polar');
    expect(icons.current, LauncherIcon.classic);
    expect(icons.busy, isFalse);
    expect(
      File('${dir.path}/launcher-icon.txt').readAsStringSync(),
      'classic',
    );
  });
  test('Android still relies on native current without local file', () async {
    File('${dir.path}/launcher-icon.txt').writeAsStringSync('polar');
    messenger.setMockMethodCallHandler(launcher, (call) async {
      calls.add(call);
      if (call.method == 'current') return 'classic';
      return null;
    });
    final icons = LauncherIcons(isMobile: true, isIOS: false);
    await icons.initialize();
    expect(icons.current, LauncherIcon.classic);
    await icons.select(LauncherIcon.dawn);
    expect(
      File('${dir.path}/launcher-icon.txt').readAsStringSync(),
      'polar',
    );
  });
}
