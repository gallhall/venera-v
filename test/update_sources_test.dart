import 'dart:convert';
import 'dart:ffi';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/utils/app_update.dart';

const mirror = 'https://mirror.example';
const github = 'api.github.com';
const releaseHost = 'github.com';

Map<String, dynamic> release(String version, [String body = 'notes']) {
  final build = version.replaceAll('.', '');
  final app = AppUpdate.fromPubspec('version: $version+$build', '0.0.0')!;
  final names = {
    for (final abi in Abi.values)
      if (abi != Abi.windowsArm64) ...app.packageNames(abi),
    ...app.packageNames(Abi.windowsX64, portable: true),
    ...app.packageNames(Abi.linuxX64, arch: true),
  };
  expect(names, hasLength(11));
  return {
    'tag_name': 'v$version',
    'draft': false,
    'prerelease': false,
    'body': body,
    'assets': [
      for (final name in names)
        <String, dynamic>{
          'name': name,
          'size': 123,
          'state': 'uploaded',
          'digest': 'sha256:${'a' * 64}',
          'browser_download_url':
              'https://github.com/gallhall/venera-v/releases/download/v$version/$name',
        },
    ],
  };
}

void main() {
  late Dio client;
  late Map<String, Object> responses;
  late List<RequestOptions> requests;
  setUp(() {
    responses = {};
    requests = [];
    client = Dio();
    client.interceptors.add(
      InterceptorsWrapper(
        onRequest: (req, handler) {
          requests.add(req);
          final data = responses[req.uri.host];
          if (data == 'timeout') return;
          if (data == null) {
            handler.reject(DioException(requestOptions: req));
            return;
          }
          handler.resolve(
            Response(
              requestOptions: req,
              data: data is String ? data : jsonEncode(data),
              statusCode: 200,
            ),
          );
        },
      ),
    );
  });
  tearDown(() => client.close(force: true));

  Future<AppUpdate?> check({bool manual = false}) => AppUpdate.checkSources(
    client,
    '3.6.9',
    mirror: mirror,
    manual: manual,
    timeout: const Duration(milliseconds: 400),
  );

  test(
    'manual lookup prefers newest complete release and reuses its metadata',
    () async {
      responses = {
        'mirror.example': release('3.6.9'),
        github: release('3.7.0', 'origin'),
        releaseHost: release('3.6.8'),
      };
      final result = (await check(manual: true))!;
      expect(result.version, '3.7.0');
      expect(result.buildNumber, '370');
      expect(requests.map((r) => r.uri.host), unorderedEquals(responses.keys));
      expect(
        requests.every((r) => r.headers['Cache-Control'] == 'no-cache'),
        isTrue,
      );
      expect(
        result.releaseNotes(await result.releaseFor(client, CancelToken())),
        'origin',
      );
      expect(requests, hasLength(3));
    },
  );

  test('validated same-version ARM64 assets fill mirror gaps', () async {
    final origin = release('3.7.0');
    const file = 'Venera-V-3.7.0-windows-arm64-installer.exe';
    origin['assets'].add({
      ...origin['assets'][0] as Map<String, dynamic>,
      'name': file,
      'browser_download_url':
          'https://github.com/gallhall/venera-v/releases/download/v3.7.0/$file',
    });
    responses = {'mirror.example': release('3.7.0', 'mirror'), github: origin};
    final result = (await check())!;
    final snapshot = await result.releaseFor(client, CancelToken());
    expect(result.releaseNotes(snapshot), 'mirror');
    expect(result.selectAsset(snapshot, [file])?.name, file);
    expect(requests, hasLength(3));
  });

  test(
    'mirror wins ties and an unresponsive endpoint cannot block it',
    () async {
      responses = {
        'mirror.example': release('3.7.0', 'mirror'),
        github: release('3.7.0'),
        releaseHost: 'timeout',
      };
      final result = (await check())!;
      expect(
        result.releaseNotes(await result.releaseFor(client, CancelToken())),
        'mirror',
      );
      expect(requests, hasLength(3));
    },
  );

  test(
    'Release attachment works alone despite an invalid response and an outage',
    () async {
      responses = {'mirror.example': '<html>', releaseHost: release('3.7.0')};
      expect((await check())?.version, '3.7.0');
      expect(
        requests.singleWhere((r) => r.uri.host == releaseHost).uri.path,
        '/gallhall/venera-v/releases/latest/download/update.json',
      );
    },
  );

  test(
    'metadata-only Worker works when the custom domain is challenged',
    () async {
      responses = {
        'mirror.example': '<html>',
        'app.example.workers.dev': release('3.7.1'),
      };
      final result = await AppUpdate.checkSources(
        client,
        '3.7.0',
        mirror: mirror,
        metadataOrigin: 'https://app.example.workers.dev',
      );
      expect(result?.version, '3.7.1');
      expect(requests, hasLength(4));
    },
  );

  test('only a complete current version means no update', () async {
    for (final data in [null, '[]', release('3.6.8')]) {
      if (data != null) responses[github] = data;
      await expectLater(check(), throwsFormatException);
    }
    responses[github] = release('3.6.9');
    expect(await check(), isNull);
  });

  test(
    'draft, prerelease, incomplete or invalid installer cannot win',
    () async {
      for (final data in [
        release('3.7.1')..['draft'] = true,
        release('3.7.1')..['prerelease'] = true,
        release('3.7.1')..['assets'].removeLast(),
        release('3.7.1')..['assets'][0]['digest'] = null,
        release(
          '3.7.1',
        )..['assets'][0]['browser_download_url'] = 'https://other.test/app.apk',
      ]) {
        responses = {github: data, releaseHost: release('3.7.0')};
        expect((await check())?.version, '3.7.0');
      }
    },
  );

  for (final manual in [false, true]) {
    for (final fast in ['3.6.9', '3.7.0']) {
      test(
        'slow API beats agreeing caches at $fast (manual=$manual)',
        () async {
          final delayed = Dio();
          addTearDown(() => delayed.close(force: true));
          delayed.interceptors.add(
            InterceptorsWrapper(
              onRequest: (req, handler) async {
                final api = req.uri.host == github;
                if (api) {
                  await Future<void>.delayed(Duration(milliseconds: fast == '3.7.0' ? 1700 : 100));
                }
                handler.resolve(
                  Response(
                    requestOptions: req,
                    data: jsonEncode(release(api ? '3.7.1' : fast)),
                    statusCode: 200,
                  ),
                );
              },
            ),
          );
          final result = await AppUpdate.checkSources(
            delayed,
            '3.6.9',
            mirror: mirror,
            manual: manual,
          );
          expect(result?.version, '3.7.1');
        },
      );
    }
  }

  test('confirmed upgrade cancels stalled secondary sources at deadline', () async {
    responses = {
      github: release('3.7.1'),
      releaseHost: 'timeout',
      'mirror.example': 'timeout',
    };
    final result = await AppUpdate.checkSources(
      client, '3.6.9', mirror: mirror, timeout: const Duration(milliseconds: 400),
    ).timeout(const Duration(seconds: 2));
    expect(result?.version, '3.7.1');
    expect(requests.where((r) => r.cancelToken!.isCancelled), hasLength(2));
  });

  test('a verified mirror upgrade bounds the wait for both GitHub hosts', () async {
    responses = {
      github: 'timeout',
      releaseHost: 'timeout',
      'mirror.example': release('3.7.1'),
    };
    final result = await AppUpdate.checkSources(
      client, '3.6.9', mirror: mirror, timeout: const Duration(milliseconds: 400),
    ).timeout(const Duration(seconds: 3));
    expect(result?.version, '3.7.1');
    expect(requests.where((r) => r.cancelToken!.isCancelled), hasLength(2));
  });

  test('a lone current mirror is usable after both origins time out', () async {
    responses = {
      'mirror.example': release('3.6.9'),
      github: 'timeout',
      releaseHost: 'timeout',
    };
    expect(await check(), isNull);
    expect(requests.where((r) => r.cancelToken!.isCancelled), hasLength(2));
  });
}
