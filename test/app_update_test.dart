import 'dart:ffi';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/init.dart' show startupUpdateChecks;
import 'package:venera/utils/app_update.dart';

String pubspec(String version) =>
    '''
name: venera
description: "A comic app."
publish_to: 'none'
version: $version

environment:
  sdk: '>=3.8.0 <4.0.0'
''';

void main() {
  test('only source checks wait 24 hours between cold starts', () {
    final data = appdata.implicitData;
    final enabled = appdata.settings['checkUpdateOnStart'];
    addTearDown(() {
      appdata.implicitData = data;
      appdata.settings['checkUpdateOnStart'] = enabled;
    });
    const now = 1800000000000;
    appdata.implicitData = {};
    appdata.settings['checkUpdateOnStart'] = true;
    expect(startupUpdateChecks(now), (app: true, sources: true));
    appdata.implicitData['lastCheckUpdate'] = now;
    expect(startupUpdateChecks(now + 1000), (app: true, sources: false));
    appdata.settings['checkUpdateOnStart'] = false;
    expect(startupUpdateChecks(now + 1000), (app: false, sources: false));
    expect(startupUpdateChecks(now + Duration.millisecondsPerDay), (
      app: false,
      sources: true,
    ));
  });

  test('notes only come from the matching published version', () {
    final update = AppUpdate.fromPubspec(pubspec('3.4.5+345'), '3.4.4')!;
    final release = <String, dynamic>{
      'tag_name': 'v3.4.5',
      'draft': false,
      'prerelease': false,
      'body': '  ## Changes\n- Refresh  ',
    };
    expect(update.releaseNotes(release), '## Changes\n- Refresh');
    for (final invalid in [
      {'body': null},
      {'body': '  '},
      {'body': 10},
      {'draft': true},
      {'prerelease': true},
      {'tag_name': 'v3.4.6'},
    ]) {
      expect(update.releaseNotes({...release, ...invalid}), isNull);
    }
  });

  test('newer version', () {
    expect(
      AppUpdate.fromPubspec(pubspec("2.0.1+201"), "2.0.0")?.version,
      "2.0.1",
    );
    expect(
      AppUpdate.fromPubspec(pubspec("3.0.0+300"), "2.0.0")?.version,
      "3.0.0",
    );
  });

  test('same or older version', () {
    expect(AppUpdate.fromPubspec(pubspec("2.0.0+200"), "2.0.0"), isNull);
    expect(AppUpdate.fromPubspec(pubspec("1.9.9+199"), "2.0.0"), isNull);
  });

  test('pubspec without a version', () {
    expect(AppUpdate.fromPubspec("name: venera\n", "2.0.0"), isNull);
    expect(AppUpdate.fromPubspec("", "2.0.0"), isNull);
  });

  test('versions of different lengths', () {
    expect(compareVersion("2.0.0.1", "2.0.0"), isTrue);
    expect(compareVersion("2.0", "2.0.0"), isFalse);
    expect(compareVersion("2.1", "2.0.9"), isTrue);
  });

  group('published update packages', () {
    final update = AppUpdate.fromPubspec(pubspec('3.4.4+344'), '3.4.3')!;

    Map<String, dynamic> asset(String name) => {
      'name': name,
      'state': 'uploaded',
      'size': 3,
      'digest':
          'sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      'browser_download_url':
          'https://github.com/gallhall/venera-v/releases/download/v3.4.4/'
          '${Uri.encodeComponent(name)}',
    };

    Map<String, dynamic> release(List<Map<String, dynamic>> assets) => {
      'tag_name': 'v3.4.4',
      'draft': false,
      'prerelease': false,
      'assets': assets,
    };

    test('package names match the CI artifacts and the installation type', () {
      expect(update.packageNames(Abi.androidArm64), [
        'venera-v-3.4.4-arm64-v8a.apk',
        'venera-v-3.4.4.apk',
      ]);
      expect(update.packageNames(Abi.iosArm64), ['venera-v-ios-3.4.4+344.ipa']);
      expect(update.packageNames(Abi.macosX64), ['venera-v-3.4.4+344.dmg']);
      expect(update.packageNames(Abi.windowsArm64), [
        'Venera-V-3.4.4-windows-arm64-installer.exe',
      ]);
      expect(update.packageNames(Abi.windowsArm64, portable: true), [
        'Venera-V-3.4.4-windows-arm64.zip',
      ]);
      expect(update.packageNames(Abi.windowsX64), [
        'Venera-V-3.4.4-windows-installer.exe',
      ]);
      expect(update.packageNames(Abi.windowsX64, portable: true), [
        'Venera-V-3.4.4-windows.zip',
      ]);
      expect(update.packageNames(Abi.linuxArm64), ['venera-v_3.4.4_arm64.deb']);
      expect(update.packageNames(Abi.linuxX64, arch: true), [
        'venera-v-3.4.4-344-x86_64.pkg.tar.zst',
      ]);
      expect(update.packageNames(Abi.linuxArm64, arch: true), isEmpty);
    });

    for (final mode in [
      'missing',
      'bad digest',
      'direct',
      'valid',
      'both missing',
    ]) {
      test('CDN asset resolution: $mode', () async {
        final target = AppUpdate.fromPubspec(pubspec('3.4.4+344'), '3.4.3')!;
        final names = target.packageNames(Abi.windowsX64);
        final official = asset(names.single);
        final other = asset('other.apk');
        final cdn = release([
          switch (mode) {
            'bad digest' => {...official, 'digest': null},
            'valid' => official,
            _ => other,
          },
        ]);
        final sources = <String>[];
        final dio = Dio();
        addTearDown(() => dio.close(force: true));
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              sources.add(options.uri.host);
              final data = options.uri.host == 'github.com'
                  ? cdn
                  : release([mode == 'both missing' ? other : official]);
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  data: data,
                  statusCode: 200,
                ),
              );
            },
          ),
        );
        final token = CancelToken();
        if (mode != 'direct') {
          await target.releaseFor(dio, token, useCdn: true);
        }
        for (var i = 0; i < 2; i++) {
          final data = await target.releaseFor(
            dio,
            token,
            packageNames: names,
            useCdn: true,
          );
          expect(
            target.selectAsset(data, names)?.name,
            mode == 'both missing' ? isNull : names.single,
          );
        }
        expect(sources, [
          'github.com',
          if (mode != 'valid') 'api.github.com',
        ]);
      });
    }

    test('prefers mirror origin update.json and falls back to release attachment', () async {
      final target = AppUpdate.fromPubspec(pubspec('3.4.4+344'), '3.4.3')!;
      final names = target.packageNames(Abi.windowsX64);
      final official = asset(names.single);
      final hosts = <String>[];
      final dio = Dio();
      addTearDown(() => dio.close(force: true));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            hosts.add(options.uri.host);
            if (options.uri.host == 'github.ggmorning.top') {
              handler.reject(
                DioException(
                  requestOptions: options,
                  response: Response(requestOptions: options, statusCode: 404),
                ),
              );
              return;
            }
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: release([official]),
                statusCode: 200,
              ),
            );
          },
        ),
      );
      final data = await target.releaseFor(
        dio,
        CancelToken(),
        packageNames: names,
        useCdn: true,
        mirrorOrigin: 'https://github.ggmorning.top',
      );
      expect(target.selectAsset(data, names)?.name, names.single);
      expect(hosts, ['github.ggmorning.top', 'github.com']);
    });

    test('uses the split APK before falling back to the universal APK', () {
      final names = update.packageNames(Abi.androidArm64);
      expect(
        update
            .selectAsset(
              release([asset(names.last), asset(names.first)]),
              names,
            )
            ?.name,
        names.first,
      );
      expect(
        update.selectAsset(release([asset(names.last)]), names)?.name,
        names.last,
      );
    });

    test('rejects unverified, mismatched and prerelease assets', () {
      final names = update.packageNames(Abi.iosArm64);
      final official = asset(names.single);
      expect(
        update.selectAsset(release([official]), names)?.name,
        names.single,
      );
      expect(
        update.selectAsset(
          release([
            {...official, 'digest': null},
          ]),
          names,
        ),
        isNull,
      );
      expect(
        update.selectAsset(
          release([
            {
              ...official,
              'browser_download_url': 'https://example.com/file.ipa',
            },
          ]),
          names,
        ),
        isNull,
      );
      expect(
        update.selectAsset({
          ...release([official]),
          'prerelease': true,
        }, names),
        isNull,
      );
      expect(
        update.selectAsset({
          ...release([official]),
          'tag_name': 'v3.4.5',
        }, names),
        isNull,
      );
    });

    test(
      'checks both installer size and SHA-256 before handing it off',
      () async {
        final names = update.packageNames(Abi.windowsX64);
        final package = update.selectAsset(
          release([asset(names.single)]),
          names,
        )!;
        final directory = await Directory.systemTemp.createTemp(
          'venera-update-test',
        );
        addTearDown(() => directory.delete(recursive: true));
        final file = File('${directory.path}/${package.name}');
        await file.writeAsString('ab');
        expect(await package.matches(file), isFalse);
        await file.writeAsString('xyz');
        expect(await package.matches(file), isFalse);
        await file.writeAsString('abc');
        expect(await package.matches(file), isTrue);
      },
    );
  });
}
