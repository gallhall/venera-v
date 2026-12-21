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
export 'update_download.dart'
    show
        UpdateSource,
        SourceChanged,
        mirrorBaseUrl,
        normalizeUpdateSource,
        validMirror;

const _repository = 'gallhall/venera-v';

/// pubspec.yaml of master, through jsDelivr.
///
/// CI writes a version into master only after the installers of its release
/// are uploaded, so the version here can always be installed.
const latestPubspecUrl =
    'https://cdn.jsdelivr.net/gh/$_repository@master/pubspec.yaml';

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

  static Future<AppUpdate?>? _pendingCheck;

  static Future<AppUpdate?> check() =>
      _pendingCheck ??= _check().whenComplete(() => _pendingCheck = null);

  static Future<AppUpdate?> _check() async {
    final client = AppDio(
      BaseOptions(receiveTimeout: const Duration(seconds: 20)),
    );
    try {
      final res = await client.get<String>(latestPubspecUrl);
      return fromPubspec(res.data ?? '', App.version);
    } finally {
      client.close();
    }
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
      return packageNames(abi, portable: !installed);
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

  Dio _client() {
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
    if (useCdn ?? validMirror(origin)) {
      if (_cdnRelease == null) {
        final metadataUrls = [
          if (validMirror(origin)) '$origin/update.json',
          'https://cdn.jsdelivr.net/gh/$_repository@master/update.json',
        ];
        for (final metadataUrl in metadataUrls) {
          try {
            final cached = await client.get<Map<String, dynamic>>(
              metadataUrl,
              options: Options(receiveTimeout: const Duration(seconds: 4)),
              cancelToken: cancelToken,
            );
            final data = cached.data;
            if (data != null &&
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

  Future<({File file, String digest})?> verifiedCache(
    List<String> names,
  ) async {
    final client = _client();
    try {
      final release = await releaseFor(
        client,
        CancelToken(),
        packageNames: names,
      );
      final asset = selectAsset(release, names);
      if (asset == null) return null;
      final cached = File(p.join(App.cachePath, 'app_updates', asset.name));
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

      final cache = Directory(p.join(App.cachePath, 'app_updates'));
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
        final installer = await file.rename(destination.path);
        await _expirePreviousPackages(cache, installer);
        return installer;
      });
    } finally {
      client.close();
    }
  }

  static Future<void> _expirePreviousPackages(
    Directory cache,
    File installer,
  ) async {
    final cutoff = DateTime.now().subtract(const Duration(days: 1));
    try {
      await for (final entry in cache.list(followLinks: false)) {
        if (entry is File &&
            entry.path != installer.path &&
            (await entry.stat()).modified.isBefore(cutoff)) {
          await entry.deleteIgnoreError();
        } else if (entry is Directory &&
            p.basename(entry.path).startsWith('portable-') &&
            (await entry.stat()).modified.isBefore(cutoff) &&
            await File(p.join(entry.path, 'portable-update.exe')).exists()) {
          // The detached helper cannot remove its own executable on Windows.
          await entry.deleteIgnoreError(recursive: true);
        }
      }
    } on FileSystemException {
      // A cache cleanup failure does not affect the verified installer.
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

/// return true if version1 > version2
bool compareVersion(String version1, String version2) {
  var v1 = version1.split(".");
  var v2 = version2.split(".");
  for (var i = 0; i < v1.length || i < v2.length; i++) {
    var a = i < v1.length ? int.tryParse(v1[i]) ?? 0 : 0;
    var b = i < v2.length ? int.tryParse(v2[i]) ?? 0 : 0;
    if (a > b) {
      return true;
    }
    if (a < b) {
      return false;
    }
  }
  return false;
}
