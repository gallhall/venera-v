import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/pages/source_repo_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  test('install candidates include only supported, uninstalled entries', () {
    var states = {
      'installed': const SourceRepoStatus(isInstalled: true),
      'new': const SourceRepoStatus(),
      'unsupported': const SourceRepoStatus(isSupported: false),
      'update': const SourceRepoStatus(isInstalled: true, hasUpdate: true),
      'other': const SourceRepoStatus(),
    };
    var displayed = ['installed', 'new', 'unsupported', 'update'];
    var candidates = sourceRepoCandidates(displayed, (key) => states[key]!);
    expect(candidates, ['new']);
    // A later change to the displayed list must not change a pending batch.
    displayed.add('other');
    expect(candidates, ['new']);
  });

  test('updates require support, installation and a newer version', () {
    var states = [
      const SourceRepoStatus(hasUpdate: true),
      const SourceRepoStatus(isInstalled: true),
      const SourceRepoStatus(isInstalled: true, hasUpdate: true),
      const SourceRepoStatus(
        isSupported: false,
        isInstalled: true,
        hasUpdate: true,
      ),
    ];
    expect(sourceRepoCandidates(states, (state) => state, update: true), [
      states[2],
    ]);
    expect(sourceRepoCandidates<SourceRepoStatus>([], (s) => s), isEmpty);
  });

  test('batch runs sequentially and counts successes and failures', () async {
    var first = Completer<void>();
    var started = <int>[];
    var future = runSourceRepoBatch([1, 2, 3], (int entry) async {
      started.add(entry);
      if (entry == 1) {
        await first.future;
      }
      if (entry == 2) {
        throw StateError('download failed');
      }
    }, shouldContinue: () => true);
    expect(started, [1]);
    first.complete();
    var result = await future;
    expect(started, [1, 2, 3]);
    expect(result.succeeded, 2);
    expect(result.failed, 1);
  });

  test('leaving the page stops after the in-flight entry', () async {
    var active = true;
    var started = <int>[];
    var result = await runSourceRepoBatch([1, 2, 3], (int entry) async {
      started.add(entry);
      active = false;
    }, shouldContinue: () => active);
    expect(started, [1]);
    expect(result.succeeded, 1);
    expect(result.failed, 0);
    expect(result.skipped, 0);
  });

  test('unchanged sources count as neither updates nor failures', () async {
    final result = await runSourceRepoBatch([1, 2, 3], (int entry) async {
      if (entry == 1) throw const SourceUnchanged();
      if (entry == 2) throw StateError('download failed');
    }, shouldContinue: () => true);
    expect(result, (succeeded: 1, failed: 1, skipped: 1));
  });

  test('empty batches have zero successes and failures', () async {
    var result = await runSourceRepoBatch<int>(
      [],
      (_) async => fail('No entries should run'),
      shouldContinue: () => true,
    );
    expect(result.succeeded, 0);
    expect(result.failed, 0);
    expect(result.skipped, 0);
  });

  test(
    'prefetches three at a time, preserving successes when a rule fails',
    () async {
      final keys = ['a', 'b', 'c', 'd'];
      final requested = <String>[];
      final failed = <String>[];
      final responses = {for (final key in keys) key: Completer<String>()};
      final result = prefetchSourceRepoFiles(
        keys,
        (key) {
          requested.add(key);
          return responses[key]!.future;
        },
        shouldContinue: () => true,
        onFailure: (key, _, _) => failed.add(key),
      );
      expect(requested, ['a', 'b', 'c']);
      responses['b']!.completeError(StateError('unavailable'));
      responses['c']!.complete('rule c');
      expect(requested, ['a', 'b', 'c']);
      responses['a']!.complete('rule a');
      responses['d']!.complete('rule d');
      expect(await result, {'a': 'rule a', 'c': 'rule c', 'd': 'rule d'});
      expect(requested, keys);
      expect(failed, ['b']);
    },
  );

  test('an obsolete repository load does not download more files', () async {
    final activeDownloads = Completer<String>();
    final requested = <int>[];
    var active = true;
    final result = prefetchSourceRepoFiles(
      [1, 2, 3, 4],
      (entry) {
        requested.add(entry);
        return activeDownloads.future;
      },
      shouldContinue: () => active,
      onFailure: (_, error, _) => fail('$error'),
    );
    active = false;
    activeDownloads.complete('config');
    await result;
    expect(requested, [1, 2, 3]);
  });

  SourceRepoPage page(
    TextEditingController controller,
    List<SourceRepoEntry> entries, {
    bool showInstallAll = true,
  }) => SourceRepoPage(
    title: 'Test repository',
    icon: Icons.source,
    urlLabel: 'Test URL',
    controller: controller,
    defaultUrl: '',
    helpUrl: '',
    explanation: '',
    entries: entries,
    load: () async {},
    showInstallAll: showInstallAll,
  );

  testWidgets(
    'ordinary repositories can hide Install all and keep Add and Update all',
    (tester) async {
      appdata.settings['language'] = 'en-US';
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: page(controller, [
            SourceRepoEntry(
              key: 'new',
              name: 'New',
              icon: Icons.source,
              badges: const [],
              status: () => const SourceRepoStatus(),
              perform: () async {},
            ),
            SourceRepoEntry(
              key: 'installed',
              name: 'Installed fixture',
              icon: Icons.source,
              badges: const [],
              status: () =>
                  const SourceRepoStatus(isInstalled: true, hasUpdate: true),
              perform: () async {},
            ),
          ], showInstallAll: false),
        ),
      );
      expect(find.text('Install all'), findsNothing);
      expect(find.text('Add'), findsOneWidget);
      expect(find.text('Update all'), findsOneWidget);
    },
  );

  testWidgets(
    'Install all can use prefetched rules without a linear animation',
    (tester) async {
      appdata.settings['language'] = 'en-US';
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final firstInstall = Completer<void>();
      final installed = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: page(controller, [
            for (final key in ['a', 'b'])
              SourceRepoEntry(
                key: key,
                name: key,
                icon: Icons.source,
                badges: const [],
                status: () =>
                    SourceRepoStatus(isInstalled: installed.contains(key)),
                perform: () async =>
                    fail('Batch should use the prefetched content'),
                performBatchInstall: () async {
                  if (key == 'a') await firstInstall.future;
                  installed.add(key);
                },
              ),
          ]),
        ),
      );
      await tester.tap(find.text('Install all'));
      await tester.pump();
      expect(installed, isEmpty);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      firstInstall.complete();
      await tester.pumpAndSettle();
      expect(installed, ['a', 'b']);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    },
  );
}
