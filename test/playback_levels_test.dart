import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/pages/video/playback_levels.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const screen = MethodChannel('github.com/aaassseee/screen_brightness');
  const volume = MethodChannel('venera/player_volume');
  late double actual;
  late bool animated;
  late List<String> writes;
  Completer<double>? delayed;

  setUp(() {
    actual = 0.3;
    animated = true;
    delayed = null;
    writes = [];
    messenger.setMockMethodCallHandler(screen, (call) async {
      switch (call.method) {
        case 'getApplicationScreenBrightness':
          return delayed?.future ?? actual;
        case 'isAnimate':
          return animated;
        case 'setAnimate':
          animated = call.arguments['isAnimate'];
          writes.add('animate $animated');
        case 'setApplicationScreenBrightness':
          actual = call.arguments['brightness'];
          writes.add('set $actual');
        case 'resetApplicationScreenBrightness':
          writes.add('reset');
          actual = 0.3;
        default:
          fail(call.method);
      }
      return null;
    });
    messenger.setMockMethodCallHandler(volume, (call) async {
      writes.add('${call.method} ${call.arguments}');
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(screen, null);
    messenger.setMockMethodCallHandler(volume, null);
  });

  test(
    'recreated controls refresh the page level without resetting it',
    () async {
      final levels = PlaybackLevels(isIOS: true);
      await levels.refreshBrightness();
      levels.adjustBrightness(0.5);
      for (var i = 0; i < 3; i++) {
        await levels.refreshBrightness();
        expect(levels.brightness, 0.8);
        expect(actual, 0.8);
      }
      levels.adjustBrightness(0.5);
      levels.dispose();
      expect(writes, [
        'animate false',
        'set 0.8',
        'set 1.0',
        'reset',
        'animate true',
      ]);
    },
  );

  test('early drag updates use the latest external level', () async {
    final levels = PlaybackLevels(isIOS: false);
    await levels.refreshBrightness();
    delayed = Completer<double>();
    final read = levels.refreshBrightness();
    levels.adjustBrightness(-0.1);
    levels.adjustBrightness(-0.2);
    expect(writes, isEmpty);
    delayed!.complete(0.8);
    await read;
    expect(levels.brightness, closeTo(0.5, 0.0001));
    expect(actual, levels.brightness);
    levels.dispose();
    expect(writes, ['set 0.5', 'reset']);
  });

  test('late read cannot change brightness after closing the page', () async {
    final levels = PlaybackLevels(isIOS: false);
    delayed = Completer<double>();
    final read = levels.refreshBrightness();
    levels.adjustBrightness(0.2);
    levels.dispose();
    delayed!.complete(0.4);
    await read;
    expect(writes, isEmpty);
  });

  test('preserves already disabled iOS animations', () async {
    animated = false;
    final levels = PlaybackLevels(isIOS: true);
    await levels.refreshBrightness();
    levels.adjustBrightness(-1);
    levels.dispose();
    expect(writes, ['set 0.0', 'reset']);
  });

  test('iOS swipes share one system slider until page exit', () async {
    final levels = PlaybackLevels(isIOS: true);
    await levels.refreshBrightness();
    levels.prepareVolume();
    levels.setVolume(0.6);
    levels.prepareVolume();
    levels.setVolume(0.7);
    levels.dispose();
    expect(writes, ['attach null', 'set 0.6', 'set 0.7', 'detach null']);
  });
}
