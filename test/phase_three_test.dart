import 'dart:async';
import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/source_health_page.dart';
import 'package:venera/pages/video/video_controls.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  test(
    'source check uses defaults and accepts a successful empty page',
    () async {
      final source = SearchPageData(
        [
          SearchOptions(
            LinkedHashMap.of({'a': 'A', 'b': 'B'}),
            'Mode',
            'select',
            'b',
          ),
        ],
        (query, page, options) async {
          expect(query, 'demo');
          expect(page, 1);
          expect(options, ['b']);
          return const Res([]);
        },
        null,
      );
      final check = await checkSourceSearch(source, 'demo');
      expect(check.count, 0);
      expect(check.error, isNull);
    },
  );

  test('cursor sources use the first page and timeouts are reported', () async {
    final source = SearchPageData(null, null, (query, next, options) async {
      expect(next, isNull);
      return const Res([]);
    });
    expect((await checkSourceSearch(source, 'demo')).count, 0);
    final hanging = SearchPageData(
      null,
      null,
      (_, _, _) => Completer<Never>().future,
    );
    final result = await checkSourceSearch(
      hanging,
      'demo',
      timeout: Duration.zero,
    );
    expect(result.error, isNotNull);
    expect(result.count, isNull);
  });

  test(
    'player settings retain defaults and discard unsupported imported choices',
    () {
      final settings = appdata.settings;
      final snapshot = appdata.backupSettingsSnapshot();
      addTearDown(() => appdata.applyBackupSettings(snapshot));
      expect(settings['followUpdateReminders'], false);
      expect(PlaybackPreferences.seekSeconds, 10);
      expect(PlaybackPreferences.holdSpeed, 2);
      expect(PlaybackPreferences.hideSeconds, 3);
      settings['videoSeekSeconds'] = 30;
      settings['videoHideSeconds'] = 8;
      settings['videoHoldSpeed'] = 3;
      expect(PlaybackPreferences.seekSeconds, 30);
      expect(PlaybackPreferences.hideSeconds, 8);
      expect(PlaybackPreferences.holdSpeed, 3.0);
      settings['videoHoldSpeed'] = 'bad';
      settings['videoSeekSeconds'] = -5;
      expect(PlaybackPreferences.holdSpeed, 2);
      expect(PlaybackPreferences.seekSeconds, 10);
    },
  );
}
