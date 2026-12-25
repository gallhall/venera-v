import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/bangumi/bangumi.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/video/video_episode.dart';
import 'package:venera/foundation/video/watch_progress.dart';
import 'package:venera/utils/translations.dart';

class _NumericDetails with HistoryMixin {
  @override
  String get id => '3432';
  @override
  String get title => '3432';
  @override
  String? get subTitle => null;
  @override
  String get cover => '';
  @override
  ComicType get historyType => ComicType.fromKey('xifan');
}

class _MapStore implements WatchHistoryStore {
  final saved = <(String, int), History>{};

  @override
  History? find(String id, ComicType type) => saved[(id, type.value)];

  @override
  void add(History history, {bool notifyLater = false}) {
    saved[(history.id, history.type.value)] = history;
  }

  @override
  void addAsync(History history) => add(history);

  @override
  void remove(String id, ComicType type) => saved.remove((id, type.value));
}

void main() {
  late Directory tempDir;
  late HistoryManager manager;

  setUpAll(AppTranslation.init);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('venera_title_repair_');
    App.dataPath = tempDir.path;
    HistoryManager.cache = null;
    HistoryManager.titleResolverForTest = null;
    manager = HistoryManager();
    await manager.init();
  });

  tearDown(() async {
    HistoryManager.titleResolverForTest = null;
    manager.close();
    HistoryManager.cache = null;
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('isInvalidWorkTitle rejects empty, matching ID, and bare digits', () {
    expect(isInvalidWorkTitle(null), isTrue);
    expect(isInvalidWorkTitle('  '), isTrue);
    expect(isInvalidWorkTitle('3432', ids: ['3432']), isTrue);
    expect(isInvalidWorkTitle('3432'), isTrue);
    expect(isInvalidWorkTitle('bangumi:554779', ids: ['bangumi:554779']), isTrue);
    expect(isInvalidWorkTitle('学生会也有洞！', ids: ['3432']), isFalse);
  });

  test('addHistory resolves invalid title and never overwrites a valid stored title', () {
    final type = ComicType.fromKey('xifan');
    final t1 = DateTime(2026, 12, 25, 22, 0).millisecondsSinceEpoch;
    final good = History.fromMap({
      'type': type.value,
      'id': '3432',
      'title': '学生会也有洞！',
      'subtitle': '',
      'cover': 'https://img.example/cover.jpg',
      'ep': 2,
      'group': 1,
      'page': 120,
      'max_page': 1420,
      'time': t1,
      'readEpisode': ['1-1'],
    });
    manager.addHistory(good);

    // Later save with bad title '3432' must keep the valid title.
    final badUpdate = History.fromMap({
      'type': type.value,
      'id': '3432',
      'title': '3432',
      'subtitle': '',
      'cover': '',
      'ep': 2,
      'group': 1,
      'page': 240,
      'max_page': 1420,
      'time': t1 + 5000,
      'readEpisode': ['1-1'],
    });
    manager.addHistory(badUpdate);

    final reloaded = manager.find('3432', type)!;
    expect(reloaded.title, '学生会也有洞！');
    expect(reloaded.page, 240);
  });

  test('repairInvalidTitles fixes existing bad row without changing id, time, ep, group, page, or max_page', () {
    final type = ComicType.fromKey('xifan');
    final origTime = DateTime(2026, 12, 25, 20, 30, 15).millisecondsSinceEpoch;
    // Insert a corrupted legacy row directly into SQLite (bypassing addHistory).
    manager.database.execute(
      'INSERT INTO history (id, title, subtitle, cover, time, type, ep, page, readEpisode, max_page, chapter_group) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      ['3432', '3432', '', '', origTime, type.value, 2, 12, '1-1', 1420, 1],
    );
    manager.updateCache();

    HistoryManager.titleResolverForTest = (item) =>
        item.id == '3432' ? '学生会也有洞！' : null;

    expect(manager.repairInvalidTitles(), 1);
    final fixed = manager.find('3432', type)!;
    expect(fixed.title, '学生会也有洞！');
    expect(fixed.id, '3432');
    expect(fixed.time.millisecondsSinceEpoch, origTime);
    expect(fixed.ep, 2);
    expect(fixed.group, 1);
    expect(fixed.page, 12);
    expect(fixed.maxPage, 1420);
    expect(fixed.readEpisode, {'1-1'});

    // Also verify getAll() and getRecent() return the repaired title.
    expect(manager.getAll().single.title, '学生会也有洞！');
    expect(manager.getRecent().single.title, '学生会也有洞！');
  });

  test('SourceWatchProgress replaces numeric source title using titleOverride', () {
    final store = _MapStore();
    final progress = SourceWatchProgress(
      sourceKey: () => 'xifan',
      details: () => _NumericDetails(),
      episodes: () => const [VideoEpisode('ep-2', '第2话', '主线')],
      current: () => 0,
      store: store,
      titleOverride: () => '学生会也有洞！',
      sync: ({
        required sourceKey,
        required id,
        required title,
        required position,
      }) async => const BangumiSyncSkipped(),
    );
    progress.save(
      currentPosition: const Duration(seconds: 12),
      duration: const Duration(seconds: 1420),
      started: true,
      sync: true,
    );
    final saved = store.saved[('3432', ComicType.fromKey('xifan').value)]!;
    expect(saved.title, '学生会也有洞！');
    expect(saved.page, 12);
    expect(saved.maxPage, 1420);
  });

  testWidgets('ComicTile never prefixes video history duration as [1420P]', (tester) async {
    final videoHistory = History.fromMap({
      'type': ComicType.bangumi.value,
      'id': 'bangumi:554779',
      'title': '学生会也有洞！',
      'subtitle': '',
      'cover': 'https://img.example/cover.jpg',
      'ep': 2,
      'page': 12,
      'max_page': 1420,
      'time': DateTime(2026, 12, 25, 22, 0).millisecondsSinceEpoch,
      'readEpisode': <String>[],
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ComicTile(
            comic: videoHistory,
            onTap: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('[1420P]'), findsNothing);
    expect(find.text('学生会也有洞！'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(seconds: 10));
    }
  });
}
