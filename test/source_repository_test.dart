import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rhttp/rhttp.dart' show Rhttp;
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/source_repository.dart';
import 'package:venera/foundation/comic_source/source_installation.dart';

void main() {
  final rev = 'a' * 40;
  final bytes = utf8.encode('test script');
  final entry = {
    'revision': rev,
    'name': 'Fixture',
    'key': 'fixture',
    'version': '1.0.0',
    'fileName': 'fixture.js',
    'sha256': sha256.convert(bytes).toString(),
    'url': 'https://example.org/other.js',
  };
  test('recognizes only the original default URLs', () {
    const prefix = 'https://cdn.jsdelivr.net/gh/gallhall/venerav-configs@main';
    expect(SourceRepository.isDefault('$prefix/index.json'), isTrue);
    expect(SourceRepository.isLegacyScript('$prefix/fixture.js'), isTrue);
    expect(
      SourceRepository.isLegacyScript(
        'https://gcore.jsdelivr.net/gh/venera-app/venera-configs@main/file.js',
      ),
      isTrue,
    );
    expect(SourceRepository.isDefault('$prefix/custom/index.json'), isFalse);
    expect(
      SourceRepository.isLegacyScript('https://example.org/other.js'),
      isFalse,
    );
    expect(
      SourceInstallation.repositorySourceUrl(
        'https://example.org/index.json',
        entry,
      ),
      entry['url'],
    );
  });

  test('rejects mixed snapshots and HTML before GitHub fallback', () async {
    final urls = <String>[];
    final repo = SourceRepository(
      fetch: (url, _) async {
        urls.add(url);
        if (urls.length == 1) return utf8.encode('<html>');
        if (urls.length == 2) {
          return utf8.encode(
            jsonEncode([
              entry,
              {...entry, 'key': 'b', 'revision': 'b' * 40},
            ]),
          );
        }
        return utf8.encode(jsonEncode([entry]));
      },
    );
    final item = (await repo.index()).single;
    expect(
      urls.last,
      contains(
        'github.com/gallhall/venerav-configs/releases/download/source-index/',
      ),
    );
    expect(item['url'], '${SourceRepository.base}/$rev/fixture.js');
  });

  test(
    'retry bad bytes at same revision, never follow arbitrary URLs',
    () async {
      final urls = <String>[];
      final repo = SourceRepository(
        fetch: (url, _) async {
          urls.add(url);
          return urls.length == 3 ? bytes : [0];
        },
      );
      expect(await repo.script(entry), 'test script');
      expect(urls, everyElement(endsWith('/$rev/fixture.js')));
      expect(urls.last, startsWith('https://raw.githubusercontent.com/'));
      await expectLater(
        repo.script({...entry, 'fileName': '../other.js'}),
        throwsFormatException,
      );
      await expectLater(repo.script(entry), throwsFormatException);
    },
  );

  test('cancellation stops failover', () async {
    final token = CancelToken();
    int count = 0;
    final repo = SourceRepository(
      fetch: (url, _) async {
        count++;
        token.cancel();
        return bytes;
      },
    );
    await expectLater(
      repo.index(cancelToken: token),
      throwsA(isA<DioException>()),
    );
    expect(count, 1);
  });

  test('BT subscription follows index revision', () async {
    final repo = SourceRepository(
      fetch: (url, _) async {
        if (url.endsWith('/index.json')) {
          return utf8.encode(jsonEncode([entry]));
        }
        expect(url, endsWith('/$rev/animeko_bt.json'));
        return utf8.encode('{"mediaSources":[]}');
      },
    );
    expect(await repo.bt(), contains('mediaSources'));
  });

  test(
    'read production sources through the native client',
    () async {
      await Rhttp.init();
      final items = await SourceInstallation.loadRepoEntries(
        defaultSourceListUrl,
      );
      expect(items, isNotEmpty);
      final js = await SourceInstallation.downloadEntry(
        defaultSourceListUrl,
        items.first,
      );
      expect(js, contains('ComicSource'));
      expect(
        await SourceInstallation.download(SourceRepository.btUrl),
        contains('mediaSources'),
      );
    },
    skip: Platform.environment['VENERA_LIVE_SOURCES'] != '1',
  );
}
