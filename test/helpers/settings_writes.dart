import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/appdata.dart';

/// File IO needs real time, while the queued callbacks run on the test clock.
/// Drain both before opening the destination on Windows or ending a test.
Future<void> waitForSettingsWrites(WidgetTester tester) async {
  var persisted = false;
  appdata.withDataWriteLock(() async {}).then((_) => persisted = true);
  for (var i = 0; i < 200 && !persisted; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 25));
  }
  expect(persisted, isTrue);
}
