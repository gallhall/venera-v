import 'dart:convert';

import 'package:venera/foundation/source_repository.dart';
import 'package:venera/foundation/animeko/animeko_source.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/kazumi/kazumi_source.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/translations.dart';

import 'comic_source.dart';

/// Pin a single index for the lifetime of an Update All operation.
class SourceUpdateBatch {
  final String indexUrl = appdata.settings['comicSourceListUrl'] as String;
  late final entries = SourceInstallation.loadRepoEntries(indexUrl);

  Future<bool> update(ComicSource source) =>
      SourceInstallation.update(source, batch: this);
}

/// Prepares source files before publishing them to the installed source list.
abstract final class SourceInstallation {
  static bool isNewer(ComicSource source, String version) {
    if (source.isAnimeko) return version != source.version;
    if (source.isKazumi) return KazumiRule.isNewer(version, source.version);
    try {
      return compareSemVer(version, source.version);
    } on FormatException {
      return false;
    } on RangeError {
      return false;
    }
  }

  static Future<String> download(String url, {CancelToken? cancelToken}) async {
    if (SourceRepository.isBt(url)) {
      return const SourceRepository().bt(cancelToken: cancelToken);
    }
    if (!url.isURL) throw Exception('Invalid url config'.tl);
    final response = await AppDio().get<String>(
      url,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.plain,
        headers: {'cache-time': 'no'},
      ),
    );
    return response.data!;
  }

  static Future<void> installFile(
    String contents,
    String filename, {
    String? expectedKey,
  }) async {
    await appdata.withDataWriteLock(() async {
      if (KazumiSource.isRule(contents)) {
        final prepared = await KazumiSource.prepare(
          contents,
          expectedKey: expectedKey,
        );
        await _save(prepared, contents);
      } else {
        final dir = Directory(FilePath.join(App.dataPath, 'comic_source'));
        final name = filename.split(RegExp(r'[/\\\\]')).last;
        final stem = name.endsWith('.js')
            ? name.substring(0, name.length - 3)
            : name;
        var file = dir.joinFile('$stem.js');
        for (var index = 0; file.existsSync(); index++) {
          file = dir.joinFile('$stem($index).js');
        }
        await _saveScript(contents, file.path, expectedKey: expectedKey);
      }
    });
    await appdata.saveData();
  }

  /// Installs a subscription entry or updates it from the already loaded list.
  static Future<void> installAnimeko(AnimekoSourceConfig entry) async {
    final installed = await appdata.withDataWriteLock(() async {
      final source = ComicSource.find(entry.key);
      final prepared = await AnimekoSource.prepare(entry, replacing: source);
      await _save(prepared.source, prepared.contents, replacing: source);
      return source == null;
    });
    if (installed) await appdata.saveData();
  }

  static Future<bool> update(
    ComicSource source, {
    CancelToken? cancelToken,
    SourceUpdateBatch? batch,
    String? repositoryUrl,
    Map<String, dynamic>? repositoryEntry,
  }) async {
    if (!identical(ComicSource.find(source.key), source)) return false;
    final indexUrl = repositoryUrl ??
        batch?.indexUrl ??
        appdata.settings['comicSourceListUrl'] as String;
    final fromRepository = !source.isSubscriptionSource &&
        (source.url.trim().isEmpty ||
            (SourceRepository.isDefault(indexUrl) &&
                SourceRepository.isLegacyScript(source.url.trim())));
    final url = source.isAnimeko ? _subscriptionUrl(source) : source.url;
    final contents = fromRepository
        ? await downloadEntry(
            indexUrl,
            repositoryEntry ??
                await _findRepositoryUpdate(indexUrl, source, cancelToken, batch),
            cancelToken: cancelToken,
          )
        : await download(url, cancelToken: cancelToken);
    return appdata.withDataWriteLock(() async {
      if (!identical(ComicSource.find(source.key), source) ||
          cancelToken?.isCancelled == true) {
        return false;
      }
      if (source.isAnimeko) {
        final entry = AnimekoSourceConfig.parse(
          contents,
          url,
        ).where((e) => e.key == source.key && e.isSupported).firstOrNull;
        if (entry == null) {
          throw 'Source is missing or unsupported in the subscription'.tl;
        }
        final prepared = await AnimekoSource.prepare(entry, replacing: source);
        await _save(
          prepared.source,
          prepared.contents,
          replacing: source,
          cancelToken: cancelToken,
        );
      } else if (source.isKazumi) {
        final prepared = await KazumiSource.prepare(
          contents,
          replacing: source,
        );
        await _save(
          prepared,
          contents,
          replacing: source,
          cancelToken: cancelToken,
        );
      } else {
        return _saveScript(
          contents,
          source.filePath,
          replacing: source,
          requireNewer: fromRepository,
          cancelToken: cancelToken,
        );
      }
      return true;
    });
  }

  /// Resolve an index entry in the same way for installs and updates.
  static String repositorySourceUrl(
    String indexUrl,
    Map<String, dynamic> entry,
  ) {
    final url = entry['url'];
    if (url is String && url.isURL) return url;
    return Uri.parse(indexUrl).resolve(entry['fileName'] as String).toString();
  }

  static Future<String> downloadEntry(
    String indexUrl,
    Map<String, dynamic> entry, {
    CancelToken? cancelToken,
  }) {
    if (SourceRepository.isDefault(indexUrl)) {
      return const SourceRepository().script(entry, cancelToken: cancelToken);
    }
    return download(repositorySourceUrl(indexUrl, entry), cancelToken: cancelToken);
  }

  static Future<Map<String, dynamic>> _findRepositoryUpdate(
    String indexUrl,
    ComicSource source,
    CancelToken? cancelToken,
    SourceUpdateBatch? batch,
  ) async {
    final entries = await (batch?.entries ??
        loadRepoEntries(indexUrl, cancelToken: cancelToken));
    final entry = entries
        .where((item) => item['key'] == source.key)
        .firstOrNull;
    if (entry == null) throw Exception('Invalid url config'.tl);
    return entry;
  }

  static String _subscriptionUrl(ComicSource source) {
    final url = source.animekoSource!.subscription;
    return url.isEmpty ? AnimekoSource.subscriptionUrl : url;
  }

  static Future<bool> _saveScript(
    String contents,
    String filePath, {
    ComicSource? replacing,
    String? expectedKey,
    bool requireNewer = false,
    CancelToken? cancelToken,
  }) async {
    final prepared = await ComicSourceParser().prepare(
      contents,
      filePath,
      replacingKey: replacing?.key,
      expectedKey: expectedKey,
    );
    try {
      if (requireNewer &&
          replacing != null &&
          !isNewer(replacing, prepared.source.version)) {
        return false;
      }
      await _save(
        prepared.source,
        contents,
        replacing: replacing,
        activate: prepared.activate,
        cancelToken: cancelToken,
      );
      return true;
    } finally {
      prepared.discard();
    }
  }

  static Future<void> _save(
    ComicSource source,
    String contents, {
    ComicSource? replacing,
    void Function()? activate,
    CancelToken? cancelToken,
  }) async {
    final manager = ComicSourceManager();
    final file = File(source.filePath);
    await file.parent.create(recursive: true);
    final staged = File('${file.path}.tmp');
    try {
      await staged.writeAsString(contents, flush: true);
      if (cancelToken?.cancelError case final error?) throw error;
      if (!identical(manager.find(source.key), replacing)) {
        throw StateError('The installed source changed during the operation');
      }
      staged.renameSync(file.path);
      activate?.call();
      if (replacing == null) {
        _includePages(source);
        manager.add(source);
      } else {
        source.data = replacing.data;
        final available = manager.availableUpdates[source.key];
        manager.replaceInstalledSource(
          source,
          remainingUpdate: available != null && isNewer(source, available)
              ? available
              : null,
        );
      }
    } finally {
      await staged.deleteIgnoreError();
    }
  }

  static Future<int>? _pendingCheck;

  static Future<int> checkUpdates() => _pendingCheck ??= _checkUpdates()
      .whenComplete(() => _pendingCheck = null);

  static Future<int> _checkUpdates() async {
    final sources = ComicSource.all();
    final checks = <String, String?>{};
    final scriptVersions = sources.any((s) => !s.isSubscriptionSource)
        ? _repoVersions()
        : null;
    final kazumiVersions = sources.any((s) => s.isKazumi)
        ? _readVersions('Kazumi', KazumiSource.repoVersions)
        : null;
    final subscriptions = <String, Future<Map<String, String>?>>{};
    for (final source in sources) {
      final versions = switch (source) {
        ComicSource(isAnimeko: true) => await subscriptions.putIfAbsent(
          _subscriptionUrl(source),
          () => _readVersions(
            'Animeko',
            () async => {
              for (final entry in await AnimekoSource.loadSubscription(
                _subscriptionUrl(source),
              ))
                if (entry.isSupported) entry.key: entry.version,
            },
          ),
        ),
        ComicSource(isKazumi: true) => await kazumiVersions,
        _ => await scriptVersions,
      };
      if (versions == null ||
          !identical(ComicSource.find(source.key), source)) {
        continue;
      }
      final version = versions[source.key];
      checks[source.key] = version != null && isNewer(source, version)
          ? version
          : null;
    }
    if (sources.isNotEmpty && checks.isEmpty) return -1;
    for (final source in sources) {
      if (!identical(ComicSource.find(source.key), source)) {
        checks.remove(source.key);
      }
    }
    ComicSourceManager().updateAvailableUpdates(checks);
    return checks.values.nonNulls.length;
  }

  static Future<List<Map<String, dynamic>>> loadRepoEntries(
    String url, {
    CancelToken? cancelToken,
  }) async {
    if (SourceRepository.isDefault(url)) {
      return const SourceRepository().index(cancelToken: cancelToken);
    }
    final contents = await download(url, cancelToken: cancelToken);
    return (jsonDecode(contents) as List).cast<Map<String, dynamic>>();
  }

  static Future<Map<String, String>?> _repoVersions() =>
      _readVersions('Comic sources', () async {
        final entries = await loadRepoEntries(
          appdata.settings['comicSourceListUrl'],
        );
        return {
          for (final entry in entries)
            if (entry['key'] case final String key)
              if (entry['version'] case final String version) key: version,
        };
      });

  static Future<Map<String, String>?> _readVersions(
    String label,
    Future<Map<String, String>> Function() read,
  ) async {
    try {
      return await read();
    } catch (error, stack) {
      Log.error(label, error, stack);
      return null;
    }
  }
}

void _includePages(ComicSource source) {
  final explorePages = ExploreCatalog([...ComicSource.all(), source])
      .resolve(appdata.settings['explore_pages'], keepUnknown: true);
  var categoryPages = appdata.settings['categories'];
  var networkFavorites = appdata.settings['favorites'];

  if (source.explorePages.isNotEmpty) {
    for (var page in source.explorePages) {
      explorePages.add(ExploreCatalog.id(source.key, page.title));
    }
  }
  if (source.categoryData != null &&
      !categoryPages.contains(source.categoryData!.key)) {
    categoryPages.add(source.categoryData!.key);
  }
  if (source.favoriteData != null &&
      !networkFavorites.contains(source.favoriteData!.key)) {
    networkFavorites.add(source.favoriteData!.key);
  }
  appdata.settings['explore_pages'] = explorePages.toSet().toList();
  appdata.settings['categories'] = categoryPages.toSet().toList();
  appdata.settings['favorites'] = networkFavorites.toSet().toList();
  if (source.searchPageData != null) {
    appdata.settings.includeSearchSources([source.key]);
  }
}
