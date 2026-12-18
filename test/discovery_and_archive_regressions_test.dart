import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/bangumi/bangumi.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/network/download.dart';
import 'package:venera/network/download_queue.dart';
import 'package:venera/network/file_transfer.dart';
import 'package:venera/pages/comments/comments.dart';
import 'package:venera/utils/translations.dart';

class _Source implements ComicSource {
  _Source(this.key);
  @override
  final String key;
  @override
  LoadComicPagesFunc? loadComicPages;
  @override
  String get name => key;
  @override
  final explorePages = [
    ExplorePageData(
      'New',
      ExplorePageType.multiPageComicList,
      null,
      null,
      null,
      null,
    ),
  ];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);
  test(
    'legacy discovery titles expand in order and stay independently selectable',
    () {
      final catalog = ExploreCatalog([_Source('a'), _Source('b')]);
      final a = ExploreCatalog.id('a', 'New'),
          b = ExploreCatalog.id('b', 'New');
      expect(catalog.resolve(['New', 'old', a]), [a, b]);
      expect(catalog.resolve([b, a]), [b, a]);
      expect(catalog.resolve([b]), [b]);
      expect(catalog.label(a), isNot(catalog.label(b)));
    },
  );

  test('empty legacy blocking rules never hide comics or comments', () {
    const comic = Comic('Visible', '', 'id', null, null, '', 'src', null, null);
    final comment = Comment.fromJson({'userName': 'A', 'content': 'Visible'});
    for (final key in ['blockedWords', 'blockedCommentWords']) {
      final old = appdata.settings[key];
      addTearDown(() => appdata.settings[key] = old);
      appdata.settings[key] = ['', '  '];
    }
    expect(isBlocked(comic), isNull);
    expect(shouldBlockComment(comment), isFalse);
    appdata.settings['blockedWords'] = ['Vis'];
    appdata.settings['blockedCommentWords'] = ['vis'];
    expect(isBlocked(comic), 'Vis');
    expect(shouldBlockComment(comment), isTrue);
  });

  test(
    'late Bangumi response cannot populate the next account cache',
    () async {
      final manager = BangumiManager();
      void switchTo(String name) {
        appdata.settings['bangumiToken'] = name;
        appdata.settings['bangumiUser'] = {'username': name};
        manager.reloadSyncedSignIn();
      }

      void reply(
        RequestOptions request,
        RequestInterceptorHandler handler,
        int id,
      ) {
        handler.resolve(
          Response(
            requestOptions: request,
            statusCode: 200,
            data: {
              'data': [
                {'subject_id': id},
              ],
            },
          ),
        );
      }

      switchTo('first');
      final pending = Completer<void Function()>();
      manager.api.dio.interceptors.insert(
        0,
        InterceptorsWrapper(
          onRequest: (r, h) {
            pending.complete(() => reply(r, h, 1));
          },
        ),
      );
      final old = manager.watching();
      final finish = await pending.future;
      switchTo('second');
      manager.api.dio.interceptors.insert(
        0,
        InterceptorsWrapper(onRequest: (r, h) => reply(r, h, 2)),
      );
      expect(await manager.watching(), {2});
      finish();
      expect(await old, isEmpty);
      expect(await manager.watching(), {2});
      appdata.settings['bangumiToken'] = '';
      appdata.settings['bangumiUser'] = null;
      manager.reloadSyncedSignIn();
    },
  );

  test('resuming an incomplete chapter list fetches missing chapters before completion', () async {
    final source = _Source('partial');
    ComicSourceManager().add(source);
    addTearDown(() => ComicSourceManager().remove(source.key));
    BackgroundTransfers.instance = const NoBackgroundTransfers();
    final requests = <String?>[];
    final pending = Completer<Res<List<String>>>();
    source.loadComicPages = (_, id) {
      requests.add(id);
      return pending.future;
    };
    final queue = DownloadQueue.custom(
      read: () => null, write: (_) async {}, discard: () {}, decode: (_) => null,
      completed: (_) => fail('completed with an incomplete chapter list'),
    );
    DownloadQueue.instance = queue;
    final task = ImagesDownloadTask.fromJson({
      'type': 'ImagesDownloadTask', 'source': source.key, 'comicId':'1',
      'path':'unused', 'cover':'cover.png', 'chapter':0, 'index':0,
      'images':{'a':['first']}, 'downloadedCount':0, 'totalCount':1,
      'comic':{'comicId':'1','sourceKey':source.key,'title':'Book','cover':'','tags':{},
        'chapters':{'a':'A','b':'B','c':'C'}},
    })!;
    queue.add(task);
    await Future<void>.delayed(Duration.zero);
    expect(requests,['b']);
    queue.pauseTask(task);
    queue.resumeTask(task);
    await Future<void>.delayed(Duration.zero);
    expect(requests,['b','b']);
    final last = Completer<Res<List<String>>>();
    source.loadComicPages = (_, id) {
      requests.add(id);
      return last.future;
    };
    pending.complete(const Res(['second']));
    await Future<void>.delayed(Duration.zero);
    expect(requests,['b','b','c']);
    queue.pauseTask(task);
    last.complete(const Res(['third']));
    await Future<void>.delayed(Duration.zero);
    expect(task.toJson()['images'],{'a':['first'],'b':['second']});
  });

  test(
    'cancelling a restored archive leaves existing chapters intact',
    () async {
      final dir = await Directory.systemTemp.createTemp('venera-archive-');
      addTearDown(() => dir.delete(recursive: true));
      App.dataPath = dir.path;
      final library = await Directory('${dir.path}/library').create();
      final chapter = File('${library.path}/chapter.jpg')
        ..writeAsStringSync('saved');
      ComicSourceManager().add(_Source('demo'));
      addTearDown(() => ComicSourceManager().remove('demo'));
      BackgroundTransfers.instance = const NoBackgroundTransfers();
      final queue = DownloadQueue.custom(
        read: () => null,
        write: (_) async {},
        discard: () {},
        decode: (_) => null,
        completed: (_) => fail('cancelled'),
      );
      DownloadQueue.instance = queue;
      final task = ArchiveDownloadTask.fromJson({
        'type': 'ArchiveDownloadTask',
        'archiveUrl': 'https://example.invalid/a.zip',
        'path': library.path,
        'comic': {
          'comicId': '1',
          'sourceKey': 'demo',
          'title': 'Title',
          'cover': '',
          'tags': {},
        },
      })!;
      final removed = Completer<void>();
      queue.addListener(() => removed.complete());
      task.cancel();
      await removed.future;
      expect(await chapter.readAsString(), 'saved');
    },
  );
}
