import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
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
  SourceUpdateBatch({this.expectedVersions = const {}});

  final Map<String, String> expectedVersions;
  final String indexUrl = appdata.settings['comicSourceListUrl'] as String;
  late final entries = SourceInstallation.loadRepoEntries(indexUrl);

  Future<bool> update(ComicSource source) => SourceInstallation.update(
    source,
    batch: this,
    expectedVersion: expectedVersions[source.key],
  );

  Future<({List<String> failures, int skipped})> updateAll(
    List<ComicSource> sources,
    void Function(double) progress,
  ) async {
    final failures = <String>[];
    var skipped = 0;
    for (final (index, source) in sources.indexed) {
      try {
        if (!await update(source)) skipped++;
      } catch (error, stack) {
        failures.add(source.name);
        Log.error('Source update', error, stack);
      }
      progress((index + 1) / sources.length);
    }
    return (failures: failures, skipped: skipped);
  }
}

class SourceUpdateCheck {
  SourceUpdateCheck(this.updates, this.failed, this.checked);

  final Map<String, String> updates;
  final List<String> failed;
  final int checked;

  bool get allFailed => checked == 0 && failed.isNotEmpty;
}

/// Prepares source files before publishing them to the installed source list.
abstract final class SourceInstallation {
  static bool isNewer(ComicSource source, String version, {String? than}) {
    final local = than ?? source.version;
    if (source.isAnimeko) return version != local;
    if (source.isKazumi) return KazumiRule.isNewer(version, local);
    try {
      return compareSemVer(version, local);
    } on FormatException {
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
    String? expectedVersion,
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
        await _saveScript(
          contents,
          file.path,
          expectedKey: expectedKey,
          expectedVersion: expectedVersion,
        );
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

  static String _versionMismatch(String actual, String expected) =>
      'Downloaded source version @actual does not match the expected version @expected.'
          .tlParams({'actual': actual, 'expected': expected});

  // A stale mirror must not be reported as "up to date". Animeko versions
  // are content identifiers, so they can only be compared for equality.
  static bool _checkVersion(ComicSource source, String actual, String? expected) {
    final advertised = expected != null && isNewer(source, expected);
    if (actual == source.version && !advertised) return false;
    if (!isNewer(source, actual) ||
        (advertised && isNewer(source, expected, than: actual))) {
      throw _versionMismatch(actual, advertised ? expected : source.version);
    }
    return true;
  }

  /// False means the installed version is already current.
  static Future<bool> update(
    ComicSource source, {
    CancelToken? cancelToken,
    SourceUpdateBatch? batch,
    String? repositoryUrl,
    Map<String, dynamic>? repositoryEntry,
    String? expectedVersion,
  }) async {
    void checkRequest() {
      if (cancelToken?.cancelError case final error?) throw error;
      if (!identical(ComicSource.find(source.key), source)) {
        throw 'The installed source changed during the update. Please check again.'.tl;
      }
    }
    checkRequest();
    final indexUrl = repositoryUrl ??
        batch?.indexUrl ??
        appdata.settings['comicSourceListUrl'] as String;
    final fromRepository = !source.isSubscriptionSource &&
        (source.url.trim().isEmpty ||
            (SourceRepository.isDefault(indexUrl) &&
                SourceRepository.isLegacyScript(source.url.trim())));
    final repository = source.updateRepository(indexUrl);
    final url = switch (source) {
      ComicSource(isAnimeko: true) => repository,
      ComicSource(kazumiRule: final rule?) => KazumiSource.ruleUrl(rule.name, repository: repository),
      _ => source.url,
    };
    final cached = ComicSourceManager().availableVersion(source.key, indexUrl: indexUrl);
    if (fromRepository) {
      repositoryEntry ??=
          await _findRepositoryUpdate(indexUrl, source, cancelToken, batch);
    }
    // A different mirror can be ahead of or behind the confirmed version.
    // Animeko identifiers are opaque, so only the selected identifier matters.
    var expected = source.isAnimeko ? expectedVersion ?? cached : null;
    if (!source.isAnimeko) {
      for (final version in [expectedVersion, cached, repositoryEntry?['version']?.toString()]) {
        if (version != null && isNewer(source, version, than: expected)) {
          expected = version;
        }
      }
    }
    final contents = fromRepository
        ? await downloadEntry(indexUrl, repositoryEntry!, cancelToken: cancelToken)
        : await download(url, cancelToken: cancelToken);
    return appdata.withDataWriteLock(() async {
      checkRequest();
      if (source.updateRepository() != repository) {
        throw 'The installed source changed during the update. Please check again.'.tl;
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
        if (!_checkVersion(source, prepared.source.version, expected)) return false;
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
        if (!_checkVersion(source, prepared.version, expected)) return false;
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
          requireNewer: true,
          expectedVersion: expected,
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

  static Future<void> saveEditedSource(ComicSource source, String contents) {
    if (!source.isSubscriptionSource) return saveEditedScript(source, contents);
    return appdata.withDataWriteLock(() async {
      final edited = source.isAnimeko
          ? await AnimekoSource.parseStored(contents, source.filePath)
          : await KazumiSource.prepare(contents, replacing: source);
      if (edited.key != source.key) throw 'Unexpected source key'.tl;
      await _save(edited, contents, replacing: source);
    });
  }

  static Future<void> saveEditedScript(ComicSource source, String contents) async {
    await appdata.withDataWriteLock(() async {
      await _saveScript(contents, source.filePath, replacing: source);
    });
  }

  static Future<bool> _saveScript(
    String contents,
    String filePath, {
    ComicSource? replacing,
    String? expectedKey,
    bool requireNewer = false,
    String? expectedVersion,
    CancelToken? cancelToken,
  }) async {
    final prepared = await ComicSourceParser().prepare(
      contents,
      filePath,
      replacingKey: replacing?.key,
      expectedKey: expectedKey,
    );
    try {
      if (!requireNewer || replacing == null) {
        parseScriptVersion(prepared.source.version);
        if (expectedVersion != null && isNewer(prepared.source, expectedVersion)) {
          throw _versionMismatch(prepared.source.version, expectedVersion);
        }
      } else if (!_checkVersion(
        replacing,
        prepared.source.version,
        expectedVersion,
      )) {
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
        includePages(source);
        manager.add(source);
      } else {
        source.data = replacing.data;
        // An Animeko hash from an earlier check cannot be ordered against
        // a different entry installed directly from a refreshed subscription.
        final available = source.isAnimeko
            ? null
            : manager.availableVersion(source.key);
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

  static final _pendingChecks = <(String, String, String), Future<SourceUpdateCheck>>{};

  static Future<int> checkUpdates() async {
    final result = await checkDetails();
    return result.allFailed ? -1 : result.updates.length;
  }

  static Future<SourceUpdateCheck> checkDetails() {
    final key = (
      appdata.settings['comicSourceListUrl'] as String,
      KazumiSource.repoUrl,
      AnimekoSource.subscriptionUrl,
    );
    return _pendingChecks.putIfAbsent(
      key,
      () => _checkUpdates().whenComplete(() {
        _pendingChecks.remove(key);
      }),
    );
  }

  static Future<SourceUpdateCheck> _checkUpdates() async {
    final sources = ComicSource.all();
    final repositories = {for (final s in sources) s.key: s.updateRepository()};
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
          repositories[source.key]!,
          () => _readVersions(
            'Animeko',
            () async => {
              for (final entry in await AnimekoSource.loadSubscription(
                repositories[source.key]!,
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
    final failed = <String>[];
    for (final source in sources) {
      if (!identical(ComicSource.find(source.key), source)) {
        checks.remove(source.key);
      } else if (repositories[source.key] != source.updateRepository() ||
          !checks.containsKey(source.key)) {
        checks.remove(source.key);
        failed.add(source.name);
      }
    }
    ComicSourceManager().updateAvailableUpdates(checks);
    return SourceUpdateCheck({
      for (final entry in checks.entries)
        if (entry.value case final version?) entry.key: version,
    }, failed, checks.length);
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

  /// Removes deleted sources' pages from active lists and saved layout orders.
  /// Disabled sources remain installed in [ComicSource.all] and are preserved.
  static void validatePages() {
    final sources = ComicSource.all();
    final catalog = ExploreCatalog(sources);
    final totalCategories = {
      for (final source in sources)
        if (source.categoryData?.key case final key?) key,
    };
    final totalFavorites = {
      for (final source in sources)
        if (source.favoriteData?.key case final key?) key,
    };
    List<String> keep(Object? raw, Set<String> allowed) =>
        (raw is List ? raw : const [])
            .whereType<String>()
            .where(allowed.contains)
            .toSet()
            .toList();

    final installed = sources.map((s) => s.key).toSet();
    appdata.settings.updateLayout({
      if (appdata.settings['searchSources'] is List)
        'searchSources': keep(appdata.settings['searchSources'], installed),
      'searchSourceOrder': keep(appdata.settings['searchSourceOrder'], installed),
      'explore_pages': catalog.resolve(appdata.settings['explore_pages']),
      'explorePageOrder': catalog.resolve(appdata.settings['explorePageOrder']),
      'categories': keep(appdata.settings['categories'], totalCategories),
      'categoryPageOrder': keep(
        appdata.settings['categoryPageOrder'],
        totalCategories,
      ),
      'favorites': keep(appdata.settings['favorites'], totalFavorites),
      'favoritePageOrder': keep(
        appdata.settings['favoritePageOrder'],
        totalFavorites,
      ),
    });
    appdata.saveData();
  }

  /// Appends a newly installed source's pages to active lists and clears any
  /// stale order entries from a previous installation.
  @visibleForTesting
  static void includePages(ComicSource source) {
    final exploreIds = {
      for (final page in source.explorePages)
        ExploreCatalog.id(source.key, page.title),
    };
    final catalog = ExploreCatalog([...ComicSource.all(), source]);
    final explorePages = catalog
        .resolve(appdata.settings['explore_pages'], keepUnknown: true)
        .where((id) => !exploreIds.contains(id))
        .toList()
      ..addAll(exploreIds);
    final exploreOrder = catalog
        .resolve(appdata.settings['explorePageOrder'], keepUnknown: true)
        .where((id) => !exploreIds.contains(id))
        .toList();

    List<String> without(String setting, String? key) =>
        (appdata.settings[setting] as List)
            .whereType<String>()
            .where((id) => id != key)
            .toSet()
            .toList();

    final category = source.categoryData?.key;
    final favorite = source.favoriteData?.key;
    appdata.settings.updateLayout({
      'explore_pages': explorePages.toSet().toList(),
      'explorePageOrder': exploreOrder.toSet().toList(),
      'categories': [...without('categories', category), if (category != null) category],
      'categoryPageOrder': without('categoryPageOrder', category),
      'favorites': [...without('favorites', favorite), if (favorite != null) favorite],
      'favoritePageOrder': without('favoritePageOrder', favorite),
      'searchSourceOrder': without('searchSourceOrder', source.key),
      if (appdata.settings['searchSources'] is List)
        'searchSources': [
          ...without('searchSources', source.key),
          if (source.searchPageData != null) source.key,
        ],
    });
  }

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
