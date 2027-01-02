import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_caches.dart';
import 'package:venera/network/app_dio.dart';
import 'package:yaml/yaml.dart';

import 'io.dart';
import 'update_download.dart';
import 'update_package_cache.dart';

export 'update_package_cache.dart' show compareVersion;
export 'update_download.dart'
    show
        UpdateSource,
        SourceChanged,
        mirrorBaseUrl,
        normalizeUpdateSource,
        validMirror;

const _repository = 'gallhall/venera-v';

const _metadataOrigin = String.fromEnvironment('UPDATE_METADATA_URL');
const _githubLatest =
    'https://api.github.com/repos/$_repository/releases/latest';
const _releaseManifest =
    'https://github.com/$_repository/releases/latest/download/update.json';

class AppUpdate {
  AppUpdate._(this.version, this.buildNumber);

  final String version;
  final String buildNumber;

  Uri get releasePage =>
      Uri.https('github.com', '/$_repository/releases/tag/v$version');

  static AppUpdate? fromPubspec(String pubspec, String currentVersion) {
    final yaml = loadYaml(pubspec);
    final value = yaml is Map ? yaml['version'] : null;
    final match = value is String
        ? RegExp(r'^(\d+\.\d+\.\d+)\+(\d+)$').firstMatch(value)
        : null;
    if (match == null || !compareVersion(match[1]!, currentVersion)) {
      return null;
    }
    return AppUpdate._(match[1]!, match[2]!);
  }

  // A manual check never joins a startup request using cached HTTP responses.
  static final _checks = <bool, Future<AppUpdate?>>{};

  static Future<AppUpdate?> check({bool manual = false}) =>
      _checks.putIfAbsent(manual, () async {
        final client = _client();
        try {
          return await checkSources(
            client,
            App.version,
            manual: manual,
            timeout: Duration(seconds: manual ? 6 : 4),
          );
        } finally {
          client.close(force: true);
          _checks.remove(manual);
        }
      });

  // A release exists before the build jobs finish. Require the same artifacts
  // as check_release_assets.sh, each with its own trusted URL and SHA-256.
  static AppUpdate? _published(Map<String, dynamic> data) {
    final tag = data['tag_name'];
    if (tag is! String || !RegExp(r'^v[1-9]\d{0,6}\.\d\.\d$').hasMatch(tag)) {
      return null;
    }
    final version = tag.substring(1);
    final update = AppUpdate._(version, version.replaceAll('.', ''));
    final names = {
      // ARM64 Windows artifacts are optional in existing releases.
      for (final abi in Abi.values)
        if (abi != Abi.windowsArm64) ...update.packageNames(abi),
      ...update.packageNames(Abi.windowsX64, portable: true),
      ...update.packageNames(Abi.linuxX64, arch: true),
    };
    if (!names.every((name) => update.selectAsset(data, [name]) != null)) {
      return null;
    }
    return update;
  }

  @visibleForTesting
  static Future<AppUpdate?> checkSources(
    Dio client,
    String current, {
    bool manual = false,
    String mirror = mirrorBaseUrl,
    String metadataOrigin = _metadataOrigin,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    Future<AppUpdate?> probe(String url) async {
      final token = CancelToken();
      try {
        final response = await client
            .get<String>(
              url,
              cancelToken: token,
              options: Options(
                responseType: ResponseType.plain,
                receiveTimeout: timeout,
                headers: {
                  'Accept': 'application/json',
                  if (manual) 'Cache-Control': 'no-cache',
                },
              ),
            )
            .timeout(timeout);
        final data = jsonDecode(response.data ?? '');
        if (data is! Map<String, dynamic>) return null;
        final update = _published(data);
        if (update == null) return null;
        // Keep the verified snapshot for notes and download, even when the
        // provider that was tried first is behind or becomes unavailable.
        if (url == _githubLatest) {
          update._githubRelease = data;
        } else {
          update._cdnRelease = data;
        }
        return update;
      } on TimeoutException {
        token.cancel();
        return null;
      } on DioException {
        return null;
      } on FormatException {
        return null;
      }
    }

    // Each parallel request has the same deadline. A fast, valid release
    // may still be stale, even when two mirrors agree.
    final endpoints = [
      if (validMirror(mirror)) '$mirror/update.json',
      if (validMirror(metadataOrigin) && metadataOrigin != mirror)
        '$metadataOrigin/update.json',
      _githubLatest,
      _releaseManifest,
    ];
    final results = await Future.wait(endpoints.map(probe));
    AppUpdate? best;
    for (final candidate in results) {
      if (candidate != null &&
          (best == null || compareVersion(candidate.version, best.version))) {
        best = candidate;
      }
    }
    if (best == null || compareVersion(current, best.version)) {
      throw const FormatException('No current, complete release metadata');
    }
    if (best.version == current) return null;
    // A mirror may publish the required assets before the optional ARM64
    // builds arrive. Keep its notes and fill only verified same-tag gaps.
    final release = best._githubRelease ?? best._cdnRelease!;
    for (final portable in [false, true]) {
      final names = best.packageNames(Abi.windowsArm64, portable: portable);
      if (best.selectAsset(release, names) != null) continue;
      for (final candidate in results.whereType<AppUpdate>()) {
        if (candidate.version != best.version) continue;
        final other = candidate._githubRelease ?? candidate._cdnRelease!;
        final asset = best.selectAsset(other, names);
        if (asset == null) continue;
        (release['assets'] as List).add({
          'name': asset.name,
          'size': asset.size,
          'state': 'uploaded',
          'digest': 'sha256:${asset._sha256}',
          'browser_download_url': asset.url.toString(),
        });
        break;
      }
    }
    return best;
  }

  /// Matches the installer names checked by CI before publishing a release.
  List<String> packageNames(
    Abi abi, {
    bool portable = false,
    bool arch = false,
  }) {
    final android = 'venera-v-$version';
    return switch (abi) {
      Abi.androidArm64 => ['$android-arm64-v8a.apk', '$android.apk'],
      Abi.androidArm => ['$android-armeabi-v7a.apk', '$android.apk'],
      Abi.androidX64 => ['$android-x86_64.apk', '$android.apk'],
      Abi.androidIA32 || Abi.androidRiscv64 => ['$android.apk'],
      Abi.iosArm64 => ['venera-v-ios-$version+$buildNumber.ipa'],
      Abi.macosArm64 || Abi.macosX64 => ['venera-v-$version+$buildNumber.dmg'],
      Abi.windowsArm64 => [
        portable
            ? 'Venera-V-$version-windows-arm64.zip'
            : 'Venera-V-$version-windows-arm64-installer.exe',
      ],
      Abi.windowsX64 => [
        portable
            ? 'Venera-V-$version-windows.zip'
            : 'Venera-V-$version-windows-installer.exe',
      ],
      Abi.linuxX64 when arch => [
        'venera-v-$version-$buildNumber-x86_64.pkg.tar.zst',
      ],
      Abi.linuxX64 => ['venera-v_${version}_amd64.deb'],
      Abi.linuxArm64 when !arch => ['venera-v_${version}_arm64.deb'],
      _ => [],
    };
  }

  Future<List<String>> devicePackages() async {
    final abi = Abi.current();
    if (Platform.isWindows) {
      final installed = await isWindowsInstallerBuild();
      final names = packageNames(abi, portable: !installed);
      final snapshot = _githubRelease ?? _cdnRelease;
      if (abi == Abi.windowsArm64 && snapshot != null &&
          selectAsset(snapshot, names) == null) {
        return [];
      }
      return names;
    }
    if (Platform.isLinux) {
      final osRelease = File('/etc/os-release');
      if (!await osRelease.exists()) return [];
      final ids = (await osRelease.readAsLines())
          .where(
            (line) => line.startsWith('ID=') || line.startsWith('ID_LIKE='),
          )
          .expand((line) => line.split(RegExp(r'[=\s"\u0027]+')).skip(1))
          .toSet();
      if (ids.contains('arch')) return packageNames(abi, arch: true);
      if (ids.contains('debian') || ids.contains('ubuntu')) {
        return packageNames(abi);
      }
      return [];
    }
    return packageNames(abi);
  }

  AppUpdateAsset? selectAsset(
    Map<String, dynamic> release,
    List<String> names,
  ) {
    if (!_matchesRelease(release) || release['assets'] is! List) {
      return null;
    }
    final assets = <String, AppUpdateAsset>{};
    for (final item in release['assets'] as List) {
      if (item is! Map || item['state'] != 'uploaded') continue;
      final name = item['name'];
      final size = item['size'];
      final digest = item['digest'];
      final download = item['browser_download_url'];
      if (name is! String ||
          !names.contains(name) ||
          size is! int ||
          size <= 0 ||
          digest is! String ||
          !RegExp(r'^sha256:[a-fA-F0-9]{64}$').hasMatch(digest) ||
          download is! String) {
        continue;
      }
      final url = Uri.tryParse(download);
      if (url == null ||
          url.scheme != 'https' ||
          url.host != 'github.com' ||
          url.port != 443 ||
          url.userInfo.isNotEmpty ||
          url.hasQuery ||
          url.hasFragment ||
          url.pathSegments.join('/') !=
              '$_repository/releases/download/v$version/$name') {
        continue;
      }
      assets[name] = AppUpdateAsset._(
        name,
        url,
        size,
        digest.substring(7).toLowerCase(),
      );
    }
    for (final name in names) {
      if (assets[name] case final asset?) return asset;
    }
    return null;
  }

  bool _matchesRelease(Map<String, dynamic> release) =>
      release['tag_name'] == 'v$version' &&
      release['draft'] == false &&
      release['prerelease'] == false;

  String? releaseNotes(Map<String, dynamic> release) {
    final body = release['body'];
    if (!_matchesRelease(release) || body is! String) return null;
    final notes = body.trim();
    return notes.isEmpty ? null : notes;
  }

  // Keep origin and CDN results separate: notes can be usable even when
  // the cached asset list is incomplete. A late CDN reply cannot replace GitHub.
  Map<String, dynamic>? _githubRelease;
  Map<String, dynamic>? _cdnRelease;

  static Dio _client() {
    // The app's optional insecure TLS setting must never apply to installers.
    const timeout = Duration(seconds: 15);
    return Dio(BaseOptions(receiveTimeout: timeout))
      ..httpClientAdapter = RHttpAdapter(
        // Use the per-request receive timeout for CDN and installer requests.
        requireValidCertificate: true,
      );
  }

  @visibleForTesting
  Future<Map<String, dynamic>> releaseFor(
    Dio client,
    CancelToken cancelToken, {
    List<String>? packageNames,
    bool? useCdn,
    String? mirrorOrigin,
  }) async {
    if (cancelToken.cancelError case final error?) throw error;
    if (_githubRelease case final release?) return release;
    final origin = mirrorOrigin ?? mirrorBaseUrl;
    if (useCdn ?? (validMirror(origin) || _cdnRelease != null)) {
      if (_cdnRelease == null) {
        final metadataUrls = [
          if (validMirror(origin)) '$origin/update.json',
          if (validMirror(_metadataOrigin) && _metadataOrigin != origin)
            '$_metadataOrigin/update.json',
          _releaseManifest,
        ];
        for (final metadataUrl in metadataUrls) {
          try {
            final cached = await client.get<dynamic>(
              metadataUrl,
              options: Options(receiveTimeout: const Duration(seconds: 4)),
              cancelToken: cancelToken,
            );
            final raw = cached.data;
            final data = raw is String ? jsonDecode(raw) : raw;
            if (data is Map<String, dynamic> &&
                _matchesRelease(data) &&
                data['assets'] is List &&
                (data['assets'] as List).isNotEmpty) {
              _cdnRelease = data;
              break;
            }
          } catch (_) {
            if (cancelToken.cancelError case final error?) throw error;
          }
        }
      }
      if (_githubRelease case final release?) return release;
      final cdn = _cdnRelease;
      if (cdn != null &&
          (packageNames == null || selectAsset(cdn, packageNames) != null)) {
        return cdn;
      }
    }
    if (cancelToken.cancelError case final error?) throw error;
    final response = await client.get<Map<String, dynamic>>(
      'https://api.github.com/repos/$_repository/releases/tags/v$version',
      options: Options(headers: {'Accept': 'application/vnd.github+json'}),
      cancelToken: cancelToken,
    );
    final release = response.data;
    if (release == null || !_matchesRelease(release)) {
      throw const FormatException('Unexpected release');
    }
    if (release['assets'] is List && (release['assets'] as List).isNotEmpty) {
      _githubRelease = release;
    }
    return release;
  }

  Future<String?> loadReleaseNotes(CancelToken token) async {
    final client = _client();
    try {
      return releaseNotes(await releaseFor(client, token));
    } finally {
      client.close();
    }
  }

  // Recovery only has a version on disk. Race exact-version metadata
  // under one deadline instead of paying a separate timeout per source.
  Future<({File file, String digest})?> verifiedCache(
    List<String> names,
  ) async {
    final client = _client();
    final token = CancelToken();
    try {
      var release = _githubRelease ?? _cdnRelease;
      if (release == null) {
        final urls = {
          'https://api.github.com/repos/$_repository/releases/tags/v$version',
          if (validMirror(mirrorBaseUrl)) '$mirrorBaseUrl/update.json',
          if (validMirror(_metadataOrigin)) '$_metadataOrigin/update.json',
          _releaseManifest,
        };
        final found = Completer<Map<String, dynamic>?>();
        var remaining = urls.length;
        Future<void> lookup(String url) async {
          try {
            final response = await client.get<String>(
              url,
              cancelToken: token,
              options: Options(responseType: ResponseType.plain),
            );
            final data = jsonDecode(response.data ?? '');
            if (data is Map<String, dynamic> && !found.isCompleted &&
                selectAsset(data, names) != null) {
              if (url.startsWith('https://api.github.com/')) {
                _githubRelease = data;
              } else {
                _cdnRelease = data;
              }
              found.complete(data);
            }
          } on DioException {
            // Other sources can still validate the package.
          } on FormatException {
            // Ignore a non-JSON mirror response.
          } finally {
            if (--remaining == 0 && !found.isCompleted) found.complete(null);
          }
        }
        for (final url in urls) {
          unawaited(lookup(url));
        }
        release = await found.future.timeout(
          const Duration(seconds: 4), onTimeout: () => null,
        );
        token.cancel();
        if (release == null) return null;
      }
      final asset = selectAsset(release, names);
      if (asset == null) return null;
      final cached = File(
        p.join(App.cachePath, UpdatePackageCache.folder, asset.name),
      );
      if (!await cached.exists() || !await asset.matches(cached)) return null;
      return (file: cached, digest: asset._sha256);
    } finally {
      client.close(force: true);
    }
  }

  Future<File?> download({
    required List<String> packageNames,
    required CancelToken cancelToken,
    required ProgressCallback onProgress,
    String preference = 'auto',
    SourceChanged? onSource,
    void Function(String)? onDigest,
  }) async {
    final client = _client();
    try {
      final release = await releaseFor(
        client,
        cancelToken,
        packageNames: packageNames,
      );
      final asset = selectAsset(release, packageNames);
      if (asset == null) return null;
      onDigest?.call(asset._sha256);

      final cache = Directory(p.join(App.cachePath, UpdatePackageCache.folder));
      await cache.create(recursive: true);
      final destination = File(p.join(cache.path, asset.name));
      if (await destination.exists() && await asset.matches(destination)) {
        return destination;
      }

      return await AppCaches().withTemporaryDirectory((staging) async {
        final urls = {
          UpdateSource.github: asset.url,
          if (validMirror(mirrorBaseUrl))
            UpdateSource.cloudflare: mirrorUrl(
              mirrorBaseUrl,
              version,
              asset.name,
            ),
        };
        final selected = normalizeUpdateSource(preference);
        if (urls.keys.any((s) => s.name == selected)) {
          urls.removeWhere((s, _) => s.name != selected);
        }
        final file = await downloadInstaller(
          client: client,
          staging: staging,
          urls: urls,
          size: asset.size,
          verify: asset.matches,
          cancel: cancelToken,
          progress: onProgress,
          changed: onSource ?? (_) {},
        );
        if (cancelToken.cancelError case final error?) throw error;
        return file.rename(destination.path);
      });
    } finally {
      client.close();
    }
  }
}

class AppUpdateAsset {
  const AppUpdateAsset._(this.name, this.url, this.size, this._sha256);

  final String name;
  final Uri url;
  final int size;
  final String _sha256;

  Future<bool> matches(File file) async =>
      await file.length() == size &&
      (await sha256.bind(file.openRead()).first).toString() == _sha256;
}

const appUpdateChannel = MethodChannel('venera/app_update');
