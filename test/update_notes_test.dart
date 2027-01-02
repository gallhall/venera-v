import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:venera/foundation/update_session.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_caches.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/network/app_dio.dart' show CancelToken, ProgressCallback;
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/app_update.dart';
import 'package:venera/utils/translations.dart';

class _Update extends Fake implements AppUpdate {
  @override
  String get version => '3.4.7';

  late Completer<String?> notes;
  late CancelToken notesToken;
  int downloads = 0;
  File? package;
  Completer<File?>? transfer;
  CancelToken? downloadToken;
  ProgressCallback? report;

  @override
  Future<String?> loadReleaseNotes(CancelToken token) {
    notesToken = token;
    notes = Completer<String?>();
    return notes.future;
  }

  @override
  Future<File?> download({
    required List<String> packageNames,
    required CancelToken cancelToken,
    required ProgressCallback onProgress,
    String preference = 'auto',
    SourceChanged? onSource,
    void Function(String)? onDigest,
  }) async {
    downloads++;
    downloadToken = cancelToken;
    report = onProgress;
    if (transfer != null) return transfer!.future;
    onDigest?.call('digest');
    return package;
  }
}

class _UnavailableUpdate extends _Update {
  @override
  String get version => '99.0.2';

  @override
  Future<List<String>> devicePackages() async => [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);
  setUp(() {
    updateTask.clear();
    addTearDown(updateTask.clear);
    final language = appdata.settings['language'];
    addTearDown(() => appdata.settings['language'] = language);
    appdata.settings['language'] = 'en-US';
  });

  testWidgets('About separates only visible update rows', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: AboutSettings()));
    await tester.pumpAndSettle();

    final dividers = find.byType(Divider);
    void checkSpacing() {
      final lines = List.generate(
        dividers.evaluate().length,
        (i) => tester.getRect(dividers.at(i)),
      );
      for (var i = 1; i < lines.length; i++) {
        expect(lines[i].top, greaterThan(lines[i - 1].bottom));
      }
    }

    checkSpacing();
    final idleCount = dividers.evaluate().length;
    final release = _Update()..transfer = Completer<File?>();
    final download = updateTask.start(release, ['package']);
    await tester.pump();
    expect(dividers, findsNWidgets(idleCount + 1));
    checkSpacing();
    updateTask.clear();
    release.transfer!.complete(null);
    await download;
    await tester.pumpAndSettle();
    expect(dividers, findsNWidgets(idleCount));
    checkSpacing();
  });

  test('an incompatible newer release still checks pending files', () async {
    final temp = Directory.systemTemp.createTempSync('update-recovery-');
    final old = App.isInitialized;
    addTearDown(() {
      App.isInitialized = old;
      temp.deleteSync(recursive: true);
    });
    App.cachePath = temp.path;
    App.isInitialized = true;
    final pending = File('${temp.path}/pending-update.json');
    pending.writeAsStringSync(jsonEncode({'version': '99.0.1+1'}));
    // Missing packages must be pruned even if the latest release lacks
    // an asset for this device.
    await updateTask.recover(latest: _UnavailableUpdate());
    expect(pending.existsSync(), isFalse);
    expect(updateTask.ready, isFalse);
  });

  test('a new transfer replaces the verified task only on success', () async {
    final root = Directory.systemTemp.createTempSync('update-replace-');
    addTearDown(() => root.deleteSync(recursive: true));
    final task = AppUpdateController();
    addTearDown(task.dispose);
    final old = _Update();
    old.package = File('${root.path}/old')..createSync();
    await task.start(old, ['old']);
    final newer = _UnavailableUpdate();
    await task.start(newer, ['new']);
    expect(task.update, old);
    expect(task.file, old.package);
    expect(task.digest, 'digest');
    expect(task.message, contains('v99.0.2'));
    expect(task.message, contains('v3.4.7'));
    newer.transfer = Completer<File?>();
    final download = task.start(newer, ['new']);
    task.clear();
    newer.transfer!.complete(null);
    await download;
    expect(task.update, old);
    expect(task.message, isNull);
    expect(task.packages, ['old']);
    newer.transfer = null;
    newer.package = File('${root.path}/new')..createSync();
    await task.start(newer, ['new']);
    expect(task.update, newer);
    expect(task.file, newer.package);
  });

  test('manual clearing respects transfers and resets a ready task', () async {
    final root = await Directory.systemTemp.createTemp('update-task-cache-');
    addTearDown(() => root.delete(recursive: true));
    final caches = AppCaches(root: root.path);
    final task = AppUpdateController();
    final file = await File('${root.path}/app_updates/venera-v-99.0.0.apk')
        .create(recursive: true);
    final release = _Update()..transfer = Completer<File?>();
    final transfer = task.start(release, ['package']);
    expect(await task.clearPackages(caches), isFalse);
    expect(file.existsSync(), isTrue);
    release.transfer!.complete(file);
    await transfer;
    expect(task.ready, isTrue);
    task.installing = true;
    expect(await task.clearPackages(caches), isFalse);
    task.installing = false;
    expect(await task.clearPackages(caches), isTrue);
    expect(task.ready, isFalse);
    expect(file.existsSync(), isFalse);
    task.dispose();
  });

  test(
    'restore only once on the requested update, never on ordinary launch',
    () async {
      final temp = Directory.systemTemp.createTempSync('update-session-');
      final old = App.isInitialized;
      final enabled = appdata.settings['restoreAfterUpdate'];
      addTearDown(() {
        App.isInitialized = old;
        UpdateSession.snapshot = null;
        appdata.settings['restoreAfterUpdate'] = enabled;
        temp.deleteSync(recursive: true);
      });
      App.cachePath = temp.path;
      App.isInitialized = true;
      final path = File('${temp.path}/pending-update-session.json');
      final state = {
        'index': 1,
        'routes': [
          {'kind': 'search', 'query': 'test'},
          {'kind': 'reader', 'page': 26},
        ],
      };
      UpdateSession.snapshot = () => state;
      await UpdateSession.prepare('9.9.9');
      expect(path.existsSync(), true);
      expect(UpdateSession.take(), isNull);
      expect(path.existsSync(), false);
      void seed() => path.writeAsStringSync(
        jsonEncode({
          'target': App.version,
          'from': '3.0.0',
          'saved': DateTime.now().millisecondsSinceEpoch,
          'state': state,
        }),
      );
      seed();
      expect(UpdateSession.take(), state);
      expect(UpdateSession.take(), isNull);
      seed();
      UpdateSession.discard();
      expect(UpdateSession.take(), isNull);
      appdata.settings['restoreAfterUpdate'] = false;
      await UpdateSession.prepare('9.9.9');
      expect(path.existsSync(), false);
      seed();
      expect(UpdateSession.take(), isNull);
    },
  );

  testWidgets(
    'download dismisses the real dialog, updates Home, cancels and rejects late results',
    (tester) async {
      final release = _Update()..transfer = Completer<File?>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  TextButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) =>
                          AppUpdateDialog(release, const ['package']),
                    ),
                    child: const Text('start'),
                  ),
                  const UpdateTaskCard(),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('start'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('Download update'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(AppUpdateDialog), findsNothing);
      expect(release.notesToken.isCancelled, true);
      expect(release.downloadToken!.isCancelled, false);
      release.report!(5, 0);
      release.report!(10, 10);
      await tester.pump();
      expect(find.textContaining('100%'), findsOneWidget);
      expect(updateTask.ready, false);
      await tester.tap(find.byTooltip('Cancel'));
      await tester.pump();
      expect(release.downloadToken!.isCancelled, true);
      final next = _Update()..transfer = Completer<File?>();
      unawaited(updateTask.start(next, ['package']));
      unawaited(updateTask.start(next, ['package']));
      expect(next.downloads, 1);
      release.transfer!.complete(File('stale.apk'));
      await tester.pump();
      expect(updateTask.update, next);
      expect(updateTask.ready, false);
      next.transfer!.complete(File('verified.apk'));
      await tester.pumpAndSettle();
      expect(updateTask.ready, true);
      expect(find.textContaining('Update ready'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a restored position is used once per page', (tester) async {
    final reads = <Object?>[];
    await tester.pumpWidget(
      RestoredLocation(
        data: const {'listPage': 7, 'fraction': .4},
        child: Builder(
          builder: (context) {
            for (final key in [
              'listPage',
              'fraction',
              'listPage',
              'fraction',
            ]) {
              reads.add(RestoredLocation.takeField(context, key));
            }
            return const SizedBox();
          },
        ),
      ),
    );
    expect(reads, [7, .4, null, null]);
  });

  testWidgets('lock defers the prompt and Later does not reopen it', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    App.mainNavigatorKey = App.rootNavigatorKey;
    var locked = true;
    UpdateSession.unlocked = () => !locked;
    addTearDown(() {
      App.mainNavigatorKey = null;
      UpdateSession.unlocked = null;
    });
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: App.rootNavigatorKey,
        navigatorObservers: [UpdateSession.root],
        home: const Scaffold(body: UpdateTaskCard()),
      ),
    );
    final release = _Update()..package = File('verified.apk');
    await updateTask.start(release, ['package']);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AppUpdateDialog), findsNothing);
    expect(UpdateSession.pendingOffer, isNotNull);
    locked = false;
    UpdateSession.offerWhenReady();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byType(AppUpdateDialog), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AppUpdateDialog), findsNothing);
    expect(UpdateSession.pendingOffer, isNull);
  });

  Widget dialog(_Update update) => MaterialApp(
    home: Scaffold(body: AppUpdateDialog(update, const ['package'])),
  );

  testWidgets('portable download waits for an explicit restart', (
    tester,
  ) async {
    final update = _Update()..package = File('Venera-V-3.4.7-windows.zip');
    await tester.pumpWidget(dialog(update));
    update.notes.complete(null);
    await tester.tap(find.text('Download update'));
    await tester.pumpAndSettle();
    expect(find.text('Restart and update'), findsOneWidget);
    expect(find.text('Open folder'), findsOneWidget);
    expect(update.downloads, 1);
    expect(tester.takeException(), isNull);
  }, skip: !Platform.isWindows);

  testWidgets('notes retry and scroll without hiding download', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(340, 580);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final update = _Update();
    await tester.pumpWidget(dialog(update));
    expect(find.text('Release notes'), findsOneWidget);
    expect(find.textContaining('3.4.7'), findsOneWidget);
    update.notes.completeError(Exception('offline'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    await tester.pump();
    update.notes.complete(
      '## Changes\n${'- New feature\n' * 60}| Platform | File |\n|---|---|\n| Android | `.apk` |',
    );
    await tester.pumpAndSettle();
    final text = tester
        .widget<SelectableText>(find.byType(SelectableText))
        .textSpan!
        .toPlainText();
    expect(text, startsWith('Changes\n• New feature'));
    expect(text, endsWith('• New feature'));
    final close = find.byTooltip('Close');
    final before = tester.getCenter(close);
    final notes = find.text('Release notes');
    final top = tester.getTopLeft(notes).dy;
    await tester.drag(notes, const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(notes).dy, lessThan(top));
    expect(tester.getCenter(close), before);
    await tester.tap(find.text('Download update'));
    await tester.pumpAndSettle();
    expect(update.downloads, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('only the installation table and its empty heading disappear', (
    tester,
  ) async {
    final update = _Update();
    await tester.pumpWidget(dialog(update));
    update.notes.complete(
      '## 新增\r\n- 搜索\r\n\r\n## 安装\r\n\r\n'
      '| 平台 | 文件 |\r\n|---|---|\r\n| Android | .apk |\r\n'
      '| iOS | IPA |\r\n\r\n## 注意事项\r\n| 功能 | 状态 |\r\n|---|---|\r\n| 搜索 | 可用 |',
    );
    await tester.pumpAndSettle();
    final text = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(text.textSpan!.toPlainText(), '新增\n• 搜索\n\n注意事项\n功能　状态\n搜索　可用');
  });

  testWidgets(
    'a pending notes request does not block download and closes with the dialog',
    (tester) async {
      final update = _Update();
      await tester.pumpWidget(dialog(update));
      await tester.tap(find.text('Download update'));
      await tester.pump();
      expect(update.downloads, 1);
      update.notes.complete(null);
      await tester.pumpAndSettle();
      expect(find.text('No release notes for this version.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      expect(update.notesToken.isCancelled, isTrue);
    },
  );
}
