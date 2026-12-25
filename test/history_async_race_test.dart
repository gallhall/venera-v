import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/history.dart';

History _history(String id, int page, {int maxPage = 1200, DateTime? time}) =>
    History.fromMap({
      'type': ComicType.local.value,
      'id': id,
      'title': 'Video',
      'subtitle': '',
      'cover': '',
      'ep': 1,
      'page': page,
      'max_page': maxPage,
      'time': (time ?? DateTime(2026, 1, 1, 12, 0)).millisecondsSinceEpoch,
      'readEpisode': <String>[],
    });

void main() {
  late Directory tempDir;
  late HistoryManager manager;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('venera_history_race_');
    App.dataPath = tempDir.path;
    HistoryManager.cache = null;
    HistoryManager.asyncWriterForTest = null;
    manager = HistoryManager();
    await manager.init();
  });

  tearDown(() async {
    HistoryManager.asyncWriterForTest = null;
    manager.close();
    HistoryManager.cache = null;
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('in-flight stale async write cannot overwrite newer sync write or cache', () async {
    final started = Completer<void>();
    final release = Completer<void>();
    final writes = <(int page, int timeMs)>[];

    HistoryManager.asyncWriterForTest = (dbPath, item) async {
      started.complete();
      await release.future;
      writes.add((item.page, item.time.millisecondsSinceEpoch));
      // Mirror the real conditional SQL upsert behavior.
      manager.database.execute(
        '''
        insert into history (id, title, subtitle, cover, time, type, ep, page, readEpisode, max_page, chapter_group)
        values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        on conflict(id) do update set
          title = excluded.title,
          subtitle = excluded.subtitle,
          cover = excluded.cover,
          time = excluded.time,
          type = excluded.type,
          ep = excluded.ep,
          page = excluded.page,
          readEpisode = excluded.readEpisode,
          max_page = excluded.max_page,
          chapter_group = excluded.chapter_group
        where excluded.time > history.time;
        ''',
        [
          item.id,
          item.title,
          item.subtitle,
          item.cover,
          item.time.millisecondsSinceEpoch,
          item.type.value,
          item.ep,
          item.page,
          item.readEpisode.join(','),
          item.maxPage,
          item.group,
        ],
      );
    };

    final model = _history('vid-1', 100);
    final asyncFuture = manager.addHistoryAsync(model);
    await started.future;

    // While the async write (page=100) is blocked (e.g. backup lock), a newer
    // sync write (page=500) commits immediately on the main isolate.
    model.page = 500;
    model.time = DateTime(2026, 1, 1, 12, 0);
    manager.addHistory(model);

    release.complete();
    await asyncFuture;

    // Stale async write ran with its captured snapshot (100), not mutated 500.
    expect(writes.single.$1, 100);
    // In-memory cache still holds 500.
    expect(manager.find('vid-1', ComicType.local)?.page, 500);
    // Reloading from disk (e.g. after two-way sync) MUST still show 500.
    manager.reload();
    expect(manager.find('vid-1', ComicType.local)?.page, 500);
  });

  test('rapid queued async writes preserve FIFO order and latest snapshot wins', () async {
    final first = _history('vid-2', 10);
    final f1 = manager.addHistoryAsync(first);
    first.page = 200;
    final f2 = manager.addHistoryAsync(first);
    first.page = 350;
    final f3 = manager.addHistoryAsync(first);

    await Future.wait([f1, f2, f3]);

    expect(manager.find('vid-2', ComicType.local)?.page, 350);
    manager.reload();
    expect(manager.find('vid-2', ComicType.local)?.page, 350);
  });

  test('remove during in-flight async write does not resurrect cache entry', () async {
    final started = Completer<void>();
    final release = Completer<void>();
    HistoryManager.asyncWriterForTest = (dbPath, item) async {
      started.complete();
      await release.future;
    };

    final item = _history('vid-3', 80);
    final f = manager.addHistoryAsync(item);
    await started.future;
    manager.remove('vid-3', ComicType.local);
    release.complete();
    await f;

    expect(manager.find('vid-3', ComicType.local), isNull);
  });
}
