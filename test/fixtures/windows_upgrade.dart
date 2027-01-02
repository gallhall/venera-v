// Only the old-version CI fixture uses this entry point. Run the real app and
// invoke the same portable update action as the download dialog after startup.
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:venera/main.dart' as app;
import 'package:venera/utils/portable_update.dart';

Future<void> main(List<String> args) async {
  app.main(args);
  final env = Platform.environment;
  final package = env['VENERA_TEST_ZIP'];
  if (package == null || env['RUNNER_ENVIRONMENT'] != 'github-hosted') return;
  await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
  try {
    await restartPortable(
      File(package),
      env['VENERA_TEST_DIGEST']!,
      env['VENERA_TEST_VERSION']!,
    );
    // Successful handoff exits the process from restartPortable.
    exit(2);
  } catch (error, stack) {
    stderr.writeln('$error\n$stack');
    exit(3);
  }
}
