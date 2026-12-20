import 'dart:async';
import 'dart:io';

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
    onDigest?.call('digest');
    return package;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);
  setUp(() {
    final language = appdata.settings['language'];
    addTearDown(() => appdata.settings['language'] = language);
    appdata.settings['language'] = 'en-US';
  });

  Widget dialog(_Update update) => MaterialApp(
    home: Scaffold(body: AppUpdateDialog(update, const ['package'])),
  );

  testWidgets('portable download waits for an explicit restart', (tester) async {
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
