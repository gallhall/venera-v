import 'dart:io';

import 'package:path/path.dart' as path;

abstract final class LocalEpisode {
  static const manifestName = 'episode.json';

  static bool exists(String directory) =>
      File(path.join(directory, manifestName)).existsSync();
}
