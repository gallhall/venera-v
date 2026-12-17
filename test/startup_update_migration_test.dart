import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('upgrading persists the marker before a later manual opt-out', () async {
    final dir = await Directory.systemTemp.createTemp('startup-update-');
    addTearDown(() => dir.delete(recursive: true));
    App.dataPath = dir.path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => dir.path,
        );
    final file = File('${dir.path}/appdata.json');
    await file.writeAsString(
      jsonEncode({
        'settings': {'deviceId': 'existing', 'checkUpdateOnStart': false},
        'searchHistory': ['kept'],
      }),
    );
    await File('${dir.path}/implicitData.json').writeAsString(
      jsonEncode({'btKeepFilesMigrated': true, 'btRawFilterMigrated': true}),
    );

    await appdata.doInit();
    final saved = jsonDecode(await file.readAsString());
    expect(saved['settings']['checkUpdateOnStart'], isTrue);
    expect(saved['settings']['startupUpdateCheckMigrated'], isTrue);
    expect(saved['settings']['deviceId'], 'existing');
    expect(saved['searchHistory'], ['kept']);

    appdata.settings['checkUpdateOnStart'] = false;
    await appdata.saveData(false);
    appdata.settings['checkUpdateOnStart'] = true;
    await appdata.doInit();
    expect(appdata.settings['checkUpdateOnStart'], isFalse);
  });
}
