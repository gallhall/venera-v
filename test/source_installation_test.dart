import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rhttp/rhttp.dart' show Rhttp;
import 'package:venera/foundation/animeko/animeko_source.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_source/source_installation.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/foundation/kazumi/kazumi_source.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final manager = ComicSourceManager();
  late Directory directory;
  late HttpServer server;
  late Map<String, FutureOr<String> Function()> resources;
  late Map<String, dynamic> settings;

  setUpAll(() async {
    if (Platform.environment['VENERA_NETWORK_TESTS'] == '1') {
      await Rhttp.init();
      await AppTranslation.init();
    }
  });

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('source-installation-');
    settings = appdata.backupSettingsSnapshot();
    App.dataPath = App.cachePath = directory.path;
    appdata.settings['proxy'] = 'direct';
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    resources = {};
    server.listen((request) async {
      final respond = resources[request.uri.path];
      if (respond == null) {
        request.response.statusCode = HttpStatus.notFound;
      } else {
        request.response.write(await respond());
      }
      await request.response.close();
    });
  });

  tearDown(() async {
    for (final source in manager.all()) {
      manager.remove(source.key);
    }
    appdata.applyBackupSettings(settings);
    await server.close(force: true);
    await directory.delete(recursive: true);
  });

  String url(String path) => 'http://127.0.0.1:${server.port}/$path';
  String js(String version, {String key = 'fixture', String extra = ''}) =>
      '''
class Fixture extends ComicSource {
  name = 'Fixture';
  key = '$key';
  version = '$version';
  url = '${url('fixture.js')}';
  $extra
}
''';

  test('script versions order complete prereleases and legacy hotfixes', () {
    expect(compareSemVer('1.0.1-rc.2', '1.0.1-rc.1'), isTrue);
    expect(compareSemVer('1.0.1-rc.10', '1.0.1.rc.2'), isTrue);
    expect(compareSemVer('1.0.1-rc.2', '1.0.1-rc.10'), isFalse);
    expect(compareSemVer('1.0.1', '1.0.1-rc.10'), isTrue);
    expect(compareSemVer('1.0.1.hotfix', '1.0.1'), isTrue);
    expect(compareSemVer('1.0.1', '1.0.1-hotfix'), isFalse);
    expect(compareSemVer('1.0.1-hotfix', '1.0.1.hotfix'), isFalse);
    expect(compareSemVer('1.0.1+2', '1.0.1+1'), isFalse);
  });

  test('invalid script versions cannot be imported or saved', () async {
    JsEngine.cacheJsInit(File('assets/init.js').readAsBytesSync());
    await JsEngine().init();
    await expectLater(
      SourceInstallation.installFile(js('2.bad.0'), 'fixture.js'),
      throwsFormatException,
    );
    expect(manager.find('fixture'), isNull);
    expect(File('${directory.path}/comic_source/fixture.js').existsSync(), isFalse);
    await SourceInstallation.installFile(js('1.0.0'), 'fixture.js');
    final source = manager.find('fixture')!;
    await expectLater(
      SourceInstallation.saveEditedScript(source, js('1.0.0-rc..2')),
      throwsFormatException,
    );
    expect(manager.find('fixture'), same(source));
    expect(await File(source.filePath).readAsString(), js('1.0.0'));
    expect(JsEngine().runCode('ComicSource.sources.fixture.version'), '1.0.0');
  }, skip: !_jsAvailable());

  test('a stale prerelease cannot satisfy a checked script update', () async {
    JsEngine.cacheJsInit(File('assets/init.js').readAsBytesSync());
    await JsEngine().init();
    await SourceInstallation.installFile(js('1.0.0'), 'fixture.js');
    final source = manager.find('fixture')!;
    manager.updateAvailableUpdates({'fixture': '1.0.1-rc.2'});
    resources['/fixture.js'] = () => js('1.0.1-rc.1');
    await expectLater(
      SourceInstallation.update(source),
      throwsA(contains('1.0.1-rc.2')),
    );
    expect(manager.find('fixture'), same(source));
    expect(await File(source.filePath).readAsString(), js('1.0.0'));
    expect(manager.availableVersion('fixture'), '1.0.1-rc.2');
    resources['/fixture.js'] = () => js('1.0.1-rc.2');
    expect(await SourceUpdateBatch().update(source), isTrue);
    expect(manager.find('fixture')!.version, '1.0.1-rc.2');
    expect(manager.availableUpdates, isEmpty);
  }, skip: !_jsAvailable());

  test('a repository install cannot start behind its advertised version', () async {
    JsEngine.cacheJsInit(File('assets/init.js').readAsBytesSync());
    await JsEngine().init();
    await expectLater(
      SourceInstallation.installFile(
        js('1.0.1-rc.1'),
        'fixture.js',
        expectedKey: 'fixture',
        expectedVersion: '1.0.1-rc.2',
      ),
      throwsA(contains('1.0.1-rc.2')),
    );
    expect(manager.find('fixture'), isNull);
  }, skip: !_jsAvailable());

  test('edited scripts retain working source on failure and activate card likes', () async {
    JsEngine.cacheJsInit(File('assets/init.js').readAsBytesSync());
    await JsEngine().init();
    await SourceInstallation.installFile(js('1.0.0'), 'fixture.js');
    final source = manager.find('fixture')!;
    final file = File(source.filePath);
    final original = await file.readAsString();
    await expectLater(
      SourceInstallation.saveEditedScript(source, 'class Fixture extends ComicSource {'),
      throwsA(anything),
    );
    expect(await file.readAsString(), original);
    expect(manager.find('fixture'), same(source));
    await file.writeAsString('class Fixture extends ComicSource {');
    await expectLater(manager.reloadEdited(source), throwsA(anything));
    expect(manager.find('fixture'), same(source));
    expect(JsEngine().runCode('ComicSource.sources.fixture.version'), '1.0.0');
    await file.writeAsString(js('1.0.1', extra: 'comic = {loadLikes: async (id) => 42}'));
    await manager.reloadEdited(source);
    final updated = manager.find('fixture')!;
    expect(updated.version, '1.0.1');
    final likes = updated.cardLikes!;
    final changed = Completer<void>();
    likes.listen('sample', () => changed.complete());
    likes.request('sample', () => true);
    await changed.future.timeout(const Duration(seconds: 3));
    expect(likes.read('sample'), 42);
    final first = manager.reload(notify: false);
    final second = manager.reload(notify: false);
    await Future.wait([first, second]);
    expect(manager.find('fixture')?.version, '1.0.1');
    manager.remove('fixture');
    expect(JsEngine().runCode('typeof ComicSource.sources.fixture'), 'undefined');
  }, skip: !_jsAvailable());

  test(
    'JS comments retain source emotes for works and chapters',
    () async {
      JsEngine.cacheJsInit(File('assets/init.js').readAsBytesSync());
      await JsEngine().init();
      await SourceInstallation.installFile(
        js(
          '1.0.0',
          extra: '''
      comic = {
        loadComments: async () => ({ comments: [
          new Comment({userName: 'A', content: 'hello [ok]',
            emotes: {'[ok]': {url: 'https://example.org/ok.gif', size: 28}}})
        ] }),
        loadChapterComments: async () => ({ comments: [
          {userName: 'B', content: '[cat]', emotes: {'[cat]': 'https://example.org/cat.png'}}
        ] })
      };
    ''',
        ),
        'fixture.js',
      );
      final source = manager.find('fixture')!;
      final work = await source.commentsLoader!('1', null, 1, null);
      final chapter = await source.chapterCommentsLoader!('1', '2', 1, null);
      expect(work.data.single.emotes['[ok]']?.size, 28);
      expect(
        chapter.data.single.emotes['[cat]']?.url,
        'https://example.org/cat.png',
      );
    },
    skip: !_jsAvailable(),
  );

  test(
    'invalid or cancelled script updates preserve the running source',
    () async {
      JsEngine.cacheJsInit(File('assets/init.js').readAsBytesSync());
      await JsEngine().init();
      await SourceInstallation.installFile(js('1.0.0'), 'fixture.js');
      final source = manager.find('fixture')!;
      final file = File(source.filePath);
      manager.updateAvailableUpdates({'fixture': '2.0.0'});

      resources['/fixture.js'] = () =>
          js('2.0.0', extra: "comic = {idMatch: '['};");
      await expectLater(
        SourceInstallation.update(source),
        throwsA(isA<FormatException>()),
      );
      expect(manager.find(source.key), same(source));
      expect(
        JsEngine().runCode('ComicSource.sources.fixture.version'),
        '1.0.0',
      );
      expect(await file.readAsString(), js('1.0.0'));
      expect(manager.availableUpdates[source.key], '2.0.0');

      for (final version in ['0.9.0', '1.0.0', '1.5.0', '2', '2.bad.0', '2.1.']) {
        resources['/fixture.js'] = () => js(version);
        await expectLater(SourceInstallation.update(source), throwsA(contains(version)));
        expect(manager.find(source.key), same(source));
        expect(await file.readAsString(), js('1.0.0'));
      }

      final requested = Completer<void>();
      final response = Completer<String>();
      resources['/fixture.js'] = () {
        requested.complete();
        return response.future;
      };
      final cancel = CancelToken();
      final update = SourceInstallation.update(source, cancelToken: cancel);
      final failed = expectLater(update, throwsA(isA<DioException>()));
      await requested.future;
      cancel.cancel();
      response.complete(js('2.0.0'));
      await failed;
      expect(manager.find(source.key), same(source));
      expect(await file.readAsString(), js('1.0.0'));

      resources['/fixture.js'] = () => js('2.0.0');
      expect(await SourceInstallation.update(source), isTrue);
      expect(manager.find(source.key)?.version, '2.0.0');
      expect(
        JsEngine().runCode('ComicSource.sources.fixture.version'),
        '2.0.0',
      );
      expect(manager.availableUpdates, isEmpty);
      await expectLater(SourceInstallation.update(source), throwsA(isA<String>()));
      expect(await SourceInstallation.update(manager.find('fixture')!), isFalse);
    },
    skip: !_jsAvailable(),
  );

  test('updates an installed script whose update URL is empty', () async {
    JsEngine.cacheJsInit(File('assets/init.js').readAsBytesSync());
    await JsEngine().init();
    await SourceInstallation.installFile(
      js('2.4.0').replaceFirst("url = '${url('fixture.js')}'", "url = ''"),
      'local-copy.js',
    );
    final source = manager.find('fixture')!;
    appdata.settings['comicSourceListUrl'] = url('catalog/index.json');
    var listed = '2.4.1';
    resources['/catalog/index.json'] = () => jsonEncode([
      {'key': 'fixture', 'version': listed, 'fileName': 'fixture.js'},
    ]);
    resources['/catalog/fixture.js'] = () => js('2.3.9');

    expect(await SourceInstallation.checkUpdates(), 1);
    await expectLater(SourceInstallation.update(source), throwsA(contains('2.3.9')));
    expect((await SourceUpdateBatch().updateAll([source], (_) {})).failures, [source.name]);
    expect(manager.find('fixture'), same(source));
    expect(manager.availableUpdates['fixture'], '2.4.1');

    // The index advanced since checkUpdates, but a mirror still serves 2.4.1.
    listed = '2.4.2';
    resources['/catalog/fixture.js'] = () => js('2.4.1');
    await expectLater(SourceInstallation.update(source), throwsA(contains('2.4.2')));
    expect((await SourceUpdateBatch().updateAll([source], (_) {})).failures, [source.name]);
    expect(manager.find('fixture'), same(source));
    expect(await File(source.filePath).readAsString(), contains('2.4.0'));

    // The user confirmed 2.4.2. A mirror then serves a matching but older
    // index and script. Even a concurrent recheck cannot lower that target.
    final checked = await SourceInstallation.checkDetails();
    expect(checked.updates['fixture'], '2.4.2');
    listed = '2.4.1';
    await expectLater(SourceInstallation.update(source), throwsA(contains('2.4.2')));
    expect((await SourceInstallation.checkDetails()).updates['fixture'], '2.4.1');
    final batch = SourceUpdateBatch(expectedVersions: checked.updates);
    final failed = await batch.updateAll([source], (_) {});
    expect(failed.failures, [source.name]);
    expect(failed.skipped, 0);
    expect(manager.find('fixture'), same(source));
    expect(await File(source.filePath).readAsString(), contains('2.4.0'));

    listed = '2.4.2';
    resources['/catalog/fixture.js'] = () => js('2.4.2');
    expect(await SourceInstallation.update(source), isTrue);
    expect(manager.find('fixture')?.version, '2.4.2');
    expect(manager.find('fixture')?.filePath, source.filePath);
    expect(manager.availableUpdates, isEmpty);
  }, skip: !_jsAvailable());

  test('repository changes isolate cached versions and pending checks', () async {
    JsEngine.cacheJsInit(File('assets/init.js').readAsBytesSync());
    await JsEngine().init();
    await SourceInstallation.installFile(
      js('1.0.0').replaceFirst("url = '${url('fixture.js')}'", "url = ''"),
      'fixture.js',
    );
    final source = manager.find('fixture')!;
    expect(SourceInstallation.isNewer(source, '1.0.0.hotfix'), isTrue);
    expect(SourceInstallation.isNewer(source, '1.0.1-rc.1'), isTrue);
    String index(String version) => jsonEncode([
      {'key': source.key, 'version': version, 'fileName': 'fixture.js'},
    ]);
    appdata.settings['comicSourceListUrl'] = url('a/index.json');
    resources['/a/index.json'] = () => index('3.0.0');
    await SourceInstallation.checkDetails();
    expect(manager.availableVersion(source.key), '3.0.0');

    final started = Completer<void>();
    final delayed = Completer<String>();
    resources['/a/index.json'] = () {
      started.complete();
      return delayed.future;
    };
    final pending = SourceInstallation.checkDetails();
    await started.future;
    appdata.settings['comicSourceListUrl'] = url('b/index.json');
    expect(manager.availableUpdates, isEmpty);
    resources['/b/index.json'] = () => index('2.0.0');
    resources['/b/fixture.js'] = () => js('2.0.0');
    final current = SourceInstallation.checkDetails();
    delayed.complete(index('3.0.0'));
    expect((await pending).updates, isEmpty);
    expect((await current).updates[source.key], '2.0.0');
    expect(manager.availableVersion(source.key), '2.0.0');
    expect(await SourceInstallation.update(source), isTrue);
    expect(manager.find(source.key)?.version, '2.0.0');
    expect(manager.availableUpdates, isEmpty);
  }, skip: !_jsAvailable());

  test('partial checks exclude stale updates and batches continue after errors', () async {
    AnimekoSourceConfig entry(String id, String name) => AnimekoSourceConfig({
      'id': id,
      'factoryId': 'rss',
      'arguments': {'name': name},
    }, url(id));
    final first = entry('first', 'First');
    final second = entry('second', 'Second');
    final next = entry('second', 'New');
    await SourceInstallation.installAnimeko(first);
    await SourceInstallation.installAnimeko(second);
    manager.updateAvailableUpdates({first.key: 'stale'});
    expect((await SourceInstallation.checkDetails()).allFailed, isTrue);
    resources['/second'] = () => jsonEncode({
      'mediaSources': [next.source],
    });
    final check = await SourceInstallation.checkDetails();
    expect(check.allFailed, isFalse);
    expect(check.failed, [manager.find(first.key)!.name]);
    expect(check.updates, {second.key: next.version});
    final progress = <double>[];
    final outcome = await SourceUpdateBatch().updateAll(manager.all(), progress.add);
    expect(outcome.failures, check.failed);
    expect(outcome.skipped, 0);
    expect(progress, [0.5, 1.0]);
    expect(manager.find(second.key)!.version, next.version);
    final current = manager.find(second.key)!;
    final unchanged = await SourceUpdateBatch().updateAll([current], (_) {});
    expect(unchanged.failures, isEmpty);
    expect(unchanged.skipped, 1);
    expect(manager.find(second.key), same(current));
    final original = await File(current.filePath).readAsString();
    await SourceInstallation.saveEditedSource(current, original.replaceFirst('New', 'Edited'));
    expect(manager.find(second.key)!.animekoSource!.name, 'Edited');
  }, skip: Platform.environment['VENERA_NETWORK_TESTS'] != '1');

  test(
    'Kazumi updates validate the rule identity before replacing it',
    () async {
      appdata.settings['kazumiRuleRepoUrl'] = url('');
      String rule(String name, String version) => jsonEncode({
        'api': '1',
        'type': 'anime',
        'name': name,
        'version': version,
        'baseURL': 'https://example.com/',
        'searchURL': 'https://example.com/search?wd=@keyword',
        'searchList': '//div',
        'searchName': '//a',
        'searchResult': '//a',
        'chapterRoads': '//ul',
        'chapterResult': '//li/a',
      });
      const key = 'kazumi_fixture';
      await SourceInstallation.installFile(
        rule('fixture', '1.0'),
        'fixture',
        expectedKey: key,
      );
      final source = manager.find(key)!;
      for (final invalid in ['{', rule('other', '2.0')]) {
        await expectLater(
          SourceInstallation.saveEditedSource(source, invalid),
          throwsA(anything),
        );
        expect(manager.find(key), same(source));
        expect(await File(source.filePath).readAsString(), rule('fixture', '1.0'));
      }
      expect(source.url, KazumiSource.ruleUrl('fixture'));
      expect(source.url, url('fixture.json'));
      manager.updateAvailableUpdates({key: '2.0'});
      resources['/fixture.json'] = () => rule('other', '2.0');
      await expectLater(
        SourceInstallation.update(source),
        throwsA(isA<String>()),
      );
      expect(manager.find(key), same(source));
      expect(
        await File(source.filePath).readAsString(),
        rule('fixture', '1.0'),
      );
      expect(manager.availableUpdates[key], '2.0');

      appdata.settings['kazumiRuleRepoUrl'] = url('other/');
      expect(manager.availableUpdates, isEmpty);
      resources['/other/fixture.json'] = () => rule('fixture', '2.0');
      expect(await SourceInstallation.update(source), isTrue);
      expect(manager.find(key)?.version, '2.0');
      expect(manager.availableUpdates, isEmpty);
    },
    skip: Platform.environment['VENERA_NETWORK_TESTS'] != '1',
  );

  test('direct Animeko refresh invalidates a previous subscription check', () async {
    AnimekoSourceConfig entry(String name) => AnimekoSourceConfig({
      'id': 'fixture',
      'factoryId': 'rss',
      'arguments': {'name': name},
    }, url('subscription'));
    final original = entry('Original');
    final checked = entry('Checked');
    final refreshed = entry('Refreshed');
    await SourceInstallation.installAnimeko(original);
    var remote = checked;
    resources['/subscription'] = () => jsonEncode({
      'mediaSources': [remote.source],
    });
    expect(await SourceInstallation.checkUpdates(), 1);
    expect(manager.availableVersion(original.key), checked.version);
    remote = refreshed;
    await SourceInstallation.installAnimeko(refreshed);
    final current = manager.find(original.key)!;
    expect(current.version, refreshed.version);
    expect(manager.availableUpdates, isEmpty);
    expect(await SourceInstallation.update(current), isFalse);
    remote = entry('Next');
    expect(await SourceInstallation.checkUpdates(), 1);
    expect(manager.availableVersion(current.key), remote.version);
    expect(await SourceUpdateBatch().update(current), isTrue);
    expect(manager.availableUpdates, isEmpty);

    remote = entry('Later');
    expect(await SourceInstallation.checkUpdates(), 1);
    manager.replaceSyncedSource(
      current.key,
      AnimekoSource.create(entry('Synced'), current.filePath),
    );
    expect(manager.availableUpdates, isEmpty);
  }, skip: Platform.environment['VENERA_NETWORK_TESTS'] != '1');

  test(
    'Animeko keeps old contents when a subscription removes an entry',
    () async {
      AnimekoSourceConfig entry(String name) => AnimekoSourceConfig({
        'id': 'fixture',
        'factoryId': 'rss',
        'arguments': {'name': name},
      }, url('subscription'));
      final original = entry('Original');
      final updated = entry('Updated');
      await SourceInstallation.installAnimeko(original);
      final source = manager.find(original.key)!;
      final saved = await File(source.filePath).readAsString();
      for (final invalid in ['{', saved.replaceFirst('fixture', 'other')]) {
        await expectLater(
          SourceInstallation.saveEditedSource(source, invalid),
          throwsA(anything),
        );
        expect(manager.find(source.key), same(source));
        expect(await File(source.filePath).readAsString(), saved);
      }
      manager.updateAvailableUpdates({source.key: updated.version});
      resources['/subscription'] = () => '{"mediaSources":[]}';
      await expectLater(
        SourceInstallation.update(source),
        throwsA(isA<String>()),
      );
      expect(manager.find(source.key), same(source));
      expect(await File(source.filePath).readAsString(), saved);
      expect(manager.availableUpdates[source.key], updated.version);

      await SourceInstallation.installAnimeko(updated);
      expect(manager.find(source.key)?.version, updated.version);
      expect(
        manager.find(source.key)?.animekoSource?.subscription,
        url('subscription'),
      );
      expect(manager.availableUpdates, isEmpty);
    },
    skip: Platform.environment['VENERA_NETWORK_TESTS'] != '1',
  );
}

bool _jsAvailable() {
  if (Platform.environment['VENERA_NETWORK_TESTS'] != '1' ||
      !Platform.isWindows) {
    return false;
  }
  // Opted-in Windows runs must fail if the packaged JS plugin cannot load.
  DynamicLibrary.open('flutter_qjs_plugin.dll');
  return true;
}
