library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:pub_semver/pub_semver.dart' show Version;
import 'package:uuid/uuid.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'source_enablement.dart';
import 'source_script.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/foundation/source_repository.dart';
import 'package:venera/pages/category_comics_page.dart';
import 'package:venera/pages/search_result_page.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/init.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/translations.dart';

import '../js_engine.dart';
import '../kazumi/kazumi_source.dart';
import '../platform/platform_capabilities.dart';
import '../sync/source_vault/login_cookies.dart';
import '../animeko/animeko_source.dart';
import '../log.dart';
import '../video/video_sniffer.dart';

part 'category.dart';

part 'favorites.dart';

part 'parser.dart';

part 'models.dart';
part 'card_likes.dart';

part 'types.dart';

part 'video.dart';

class ComicSourceManager with ChangeNotifier, Init {
  final List<ComicSource> _sources = [];
  final _backupRevision = ValueNotifier(0);

  Listenable get backupChanges => _backupRevision;

  static ComicSourceManager? _instance;

  ComicSourceManager._create();

  factory ComicSourceManager() => _instance ??= ComicSourceManager._create();

  List<ComicSource> all() => List.from(_sources);

  ComicSource? find(String key) =>
      _sources.firstWhereOrNull((element) => element.key == key);

  ComicSource? fromIntKey(int key) =>
      _sources.firstWhereOrNull((element) => element.key.hashCode == key);

  @override
  @protected
  Future<void> doInit() async {
    await JsEngine().ensureInit();
    final path = "${App.dataPath}/comic_source";
    if (!(await Directory(path).exists())) {
      await Directory(path).create();
      return;
    }
    await for (var entity in Directory(path).list()) {
      if (entity is File && entity.path.endsWith(".js")) {
        try {
          var source = await ComicSourceParser().parse(
            await entity.readAsString(),
            entity.absolute.path,
          );
          _sources.add(source);
        } catch (e, s) {
          Log.error("ComicSource", "$e\n$s");
        }
      } else if (entity is File &&
          entity.path.endsWith(AnimekoSource.fileExtension)) {
        try {
          _sources.add(await AnimekoSource.load(entity.absolute));
        } catch (e, s) {
          Log.error('Animeko', '${entity.path}: $e\n$s');
        }
      } else if (entity is File &&
          entity.path.endsWith(KazumiSource.fileExtension)) {
        try {
          _sources.add(await KazumiSource.load(entity.absolute));
        } catch (e, s) {
          Log.error("ComicSource", "${entity.path}: $e\n$s");
        }
      }
    }
  }

  Future<void>? _reloading;
  bool _pendingReloadNotify = false;
  bool _pendingReload = false;

  /// Parse edited JS before replacing its live object. A syntax error leaves
  /// the old source available and is reported to the editor.
  Future<void> reloadEdited(ComicSource source) async {
    if (!source.filePath.endsWith('.js')) {
      await reload();
      if (find(source.key) == null) throw StateError('Failed to reload ${source.name}');
      return;
    }
    while (_reloading != null) {
      await _reloading;
    }
    final current = find(source.key);
    if (current == null || current.filePath != source.filePath) {
      throw StateError('Source changed during editing');
    }
    final prepared = await ComicSourceParser().prepare(
      await File(source.filePath).readAsString(),
      source.filePath,
      replacingKey: source.key,
    );
    try {
      parseScriptVersion(prepared.source.version);
      if (_reloading != null || !identical(current, find(source.key))) {
        throw StateError('Source changed during reload');
      }
      prepared.source.data = current.data;
      prepared.activate();
      replaceInstalledSource(prepared.source, remainingUpdate: availableVersion(source.key));
    } finally {
      prepared.discard();
    }
  }

  Future reload({bool notify = true}) {
    _pendingReload = true;
    if (notify) _pendingReloadNotify = true;
    return _reloading ??= _drainReload();
  }

  Future<void> _drainReload() async {
    try {
      while (true) {
        _pendingReload = false;
        _sources.clear();
        JsEngine().runCode("ComicSource.sources = {};");
        await doInit();
        if (_pendingReload) continue;
        if (_pendingReloadNotify) {
          _pendingReloadNotify = false;
          notifyListeners();
          _backupRevision.value++;
        }
        if (!_pendingReload) break;
      }
    } finally {
      _pendingReloadNotify = false;
      _reloading = null;
    }
  }

  void replaceSyncedSource(String key, ComicSource? source) {
    final index = _sources.indexWhere((s) => s.key == key);
    if (source == null) {
      if (index >= 0) _sources.removeAt(index);
      JsEngine.unregisterSource(key);
      _availableUpdates.remove(key);
    } else if (index < 0) {
      _sources.add(source);
    } else {
      _sources[index] = source;
    }
  }

  void add(ComicSource source) {
    _sources.add(source);
    notifyListeners();
    _backupRevision.value++;
  }

  void remove(String key) {
    replaceSyncedSource(key, null);
    notifyListeners();
    _backupRevision.value++;
  }

  bool get isEmpty => _sources.isEmpty;

  // Independent repositories can have different releases for the same key.
  final _availableUpdates =
      <String, ({String repository, String version, String? animekoBase})>{};

  void updateAvailableUpdates(Map<String, String?> checked) {
    for (final entry in checked.entries) {
      final source = find(entry.key);
      if (source != null && entry.value != null) {
        _availableUpdates[entry.key] = (
          repository: source.updateRepository(),
          version: entry.value!,
          animekoBase: source.isAnimeko ? source.version : null,
        );
      } else {
        _availableUpdates.remove(entry.key);
      }
    }
    notifyListeners();
  }

  void replaceInstalledSource(ComicSource source, {String? remainingUpdate}) {
    replaceSyncedSource(source.key, source);
    updateAvailableUpdates({source.key: remainingUpdate});
    _backupRevision.value++;
  }

  String? availableVersion(String key, {String? indexUrl}) {
    final cached = _availableUpdates[key];
    final source = find(key);
    // A sync or reload can replace the subscription entry without a download.
    if (cached == null ||
        source == null ||
        cached.repository != source.updateRepository(indexUrl) ||
        cached.animekoBase != (source.isAnimeko ? source.version : null)) {
      return null;
    }
    return cached.version;
  }

  // Consumers iterate this snapshot while updates mutate the live map.
  Map<String, String> get availableUpdates => {
    for (final key in _availableUpdates.keys)
      if (availableVersion(key) case final version?) key: version,
  };

  void notifyStateChange() {
    notifyListeners();
  }
}

class ComicSource {
  static List<ComicSource> all() => ComicSourceManager().all();

  static List<ComicSource> enabled() => enabledComicSources(
    all(),
    (source) => source.key,
    appdata.settings['disabledComicSources'],
  );

  /// Enabled search sources in the user's configured order.
  static List<ComicSource> configuredSearchSources({
    SourceMediaType mediaType = SourceMediaType.comic,
  }) {
    final searchable = {
      for (final source in enabled())
        if (mediaType == SourceMediaType.comic
            ? source.supportsGeneralSearch
            : source.isVideoSource && source.searchPageData != null)
          source.key: source,
    };
    final configured = appdata.settings['searchSources'] as List? ?? const [];
    final list = [
      for (final key in configured)
        if (searchable[key] case final source?) source,
    ];
    return list;
  }

  bool get isEnabled =>
      comicSourceIsEnabled(key, appdata.settings['disabledComicSources']);

  set isEnabled(bool value) {
    if (isEnabled == value) return;
    appdata.settings['disabledComicSources'] = withComicSourceEnabled(
      appdata.settings['disabledComicSources'],
      key,
      value,
    );
    appdata.saveData();
    ComicSourceManager().notifyStateChange();
  }

  static ComicSource? find(String key) => ComicSourceManager().find(key);

  static ComicSource? fromIntKey(int key) =>
      ComicSourceManager().fromIntKey(key);

  static bool get isEmpty => ComicSourceManager().isEmpty;

  /// Name of this source.
  final String name;

  /// Identifier of this source.
  final String key;

  int get intKey {
    return key.hashCode;
  }

  /// Account config.
  final AccountConfig? account;

  /// Category data used to build a static category tags page.
  final CategoryData? categoryData;

  /// Category comics data used to build a comics page with a category tag.
  final CategoryComicsData? categoryComicsData;

  /// Favorite data used to build favorite page.
  final FavoriteData? favoriteData;

  /// Explore pages.
  final List<ExplorePageData> explorePages;

  /// Search page.
  final SearchPageData? searchPageData;

  /// Load comic info.
  final LoadComicFunc? loadComicInfo;

  final ComicThumbnailLoader? loadComicThumbnail;

  /// Load comic pages.
  final LoadComicPagesFunc? loadComicPages;

  final GetImageLoadingConfigFunc? getImageLoadingConfig;

  final Map<String, dynamic> Function(String imageKey)?
  getThumbnailLoadingConfig;

  var data = <String, dynamic>{};

  bool get isLogged =>
      data["account"] != null && data[sourceLoginNeedsValidation] != true;

  final String filePath;

  final String url;

  final String version;

  final CommentsLoader? commentsLoader;

  final SendCommentFunc? sendCommentFunc;

  final ChapterCommentsLoader? chapterCommentsLoader;

  final SendChapterCommentFunc? sendChapterCommentFunc;

  final RegExp? idMatcher;

  final LikeOrUnlikeComicFunc? likeOrUnlikeComic;

  final VoteCommentFunc? voteCommentFunc;

  final LikeCommentFunc? likeCommentFunc;

  final Map<String, Map<String, dynamic>>? settings;

  final Map<String, Map<String, String>>? translations;

  final HandleClickTagEvent? handleClickTagEvent;

  /// Callback when a tag suggestion is selected in search.
  final TagSuggestionSelectFunc? onTagSuggestionSelected;

  final LinkHandler? linkHandler;

  final bool enableTagsSuggestions;

  final bool enableTagsTranslate;

  final StarRatingFunc? starRatingFunc;

  final ArchiveDownloader? archiveDownloader;

  /// What this source provides. Video sources reuse the comic list and
  /// details APIs; their chapters are episodes.
  final SourceMediaType mediaType;

  bool get isVideoSource => mediaType == SourceMediaType.video;

  // Hanime1 is searched directly, never as a Bangumi playback candidate.
  bool get usesGeneralSearch => !isVideoSource || key == 'hanime1';

  bool get supportsGeneralSearch =>
      usesGeneralSearch && !isSubscriptionSource && searchPageData != null;

  /// Load the streams of an episode. Only set for video sources.
  final LoadVideoPlayInfoFunc? loadVideoPlayInfo;

  /// The Kazumi rule this source is made from, null for JS sources. See
  /// [KazumiSource].
  final KazumiRule? kazumiRule;

  bool get isKazumi => kazumiRule != null;

  final AnimekoSourceConfig? animekoSource;

  bool get isAnimeko => animekoSource != null;

  bool get needsWebSniffing =>
      isKazumi || (animekoSource?.needsWebSniffing ?? false);

  bool get isPlaybackSupported =>
      !needsWebSniffing || PlatformCapabilities.instance.webSniffing.isSupported;

  bool get isSubscriptionSource => isKazumi || isAnimeko;

  String updateRepository([String? indexUrl]) {
    if (isKazumi) return KazumiSource.repoUrl;
    if (animekoSource case final entry?) {
      return entry.subscription.isEmpty ? AnimekoSource.subscriptionUrl : entry.subscription;
    }
    final url = indexUrl ?? appdata.settings['comicSourceListUrl'] as String;
    return SourceRepository.isDefault(url) ? SourceRepository.indexUrl : url;
  }

  Future<void> loadData() async {
    var file = File("${App.dataPath}/comic_source/$key.data");
    if (await file.exists()) {
      data = Map.from(jsonDecode(await file.readAsString()));
    }
  }

  bool _isSaving = false;
  bool _haveWaitingTask = false;
  bool _pendingSync = false;
  int _activeInitDepth = 0;

  bool get isRunningInit => _activeInitDepth > 0;

  /// Tracks a comic source's startup `init()` run so cache writes do not
  /// trigger an automatic full WebDAV backup on every app launch.
  Future<void> runInit(FutureOr<dynamic> Function() action) async {
    _activeInitDepth++;
    try {
      await action();
    } finally {
      _activeInitDepth--;
    }
  }

  Future<void> saveData({bool sync = true}) async {
    if (sync) _pendingSync = true;
    if (_haveWaitingTask) return;
    while (_isSaving) {
      _haveWaitingTask = true;
      await Future.delayed(const Duration(milliseconds: 20));
      _haveWaitingTask = false;
    }
    _isSaving = true;
    final shouldSync = _pendingSync;
    _pendingSync = false;
    var file = File("${App.dataPath}/comic_source/$key.data");
    try {
      await file.parent.create(recursive: true);
      await writeStringAtomically(file, jsonEncode(data));
    } finally {
      _isSaving = false;
    }
    if (shouldSync) {
      // Uploads only with automatic backup on.
      DataSync().onDataChanged(source: 'source data');
    }
  }

  bool get dataSaveInProgress => _isSaving || _haveWaitingTask;

  Future<bool> reLogin() async {
    if (data["account"] == null) {
      return false;
    }
    final List accountData = data["account"];
    var res = await account!.login!(accountData[0], accountData[1]);
    if (res.error) {
      Log.error("Failed to re-login", res.errorMessage ?? "Error");
    }
    return !res.error;
  }

  /// Get settings dynamically from JavaScript source.
  /// This allows sources to use getters for dynamic settings that can change at runtime.
  Map<String, Map<String, dynamic>>? getSettingsDynamic() {
    if (isSubscriptionSource) {
      return settings;
    }
    try {
      var value = JsEngine().runCode("ComicSource.sources.$key.settings");
      if (value is Map) {
        var newMap = <String, Map<String, dynamic>>{};
        for (var e in value.entries) {
          if (e.key is! String || e.value is! Map) {
            continue;
          }
          var v = <String, dynamic>{};
          for (var e2 in (e.value as Map).entries) {
            if (e2.key is! String) {
              continue;
            }
            var v2 = e2.value;
            if (v2 is JSInvokable) {
              v2 = JSAutoFreeFunction(v2);
            }
            v[e2.key] = v2;
          }
          newMap[e.key] = v;
        }
        return newMap;
      }
      return null;
    } catch (e) {
      Log.error("ComicSource", "Failed to get dynamic settings: $e");
      return settings;
    }
  }

  ComicSource(
    this.name,
    this.key,
    this.account,
    this.categoryData,
    this.categoryComicsData,
    this.favoriteData,
    this.explorePages,
    this.searchPageData,
    this.settings,
    this.loadComicInfo,
    this.loadComicThumbnail,
    this.loadComicPages,
    this.getImageLoadingConfig,
    this.getThumbnailLoadingConfig,
    this.filePath,
    this.url,
    this.version,
    this.commentsLoader,
    this.sendCommentFunc,
    this.chapterCommentsLoader,
    this.sendChapterCommentFunc,
    this.likeOrUnlikeComic,
    this.voteCommentFunc,
    this.likeCommentFunc,
    this.idMatcher,
    this.translations,
    this.handleClickTagEvent,
    this.onTagSuggestionSelected,
    this.linkHandler,
    this.enableTagsSuggestions,
    this.enableTagsTranslate,
    this.starRatingFunc,
    this.archiveDownloader, [
    this.mediaType = SourceMediaType.comic,
    this.loadVideoPlayInfo,
    this.kazumiRule,
    this.animekoSource,
  ]);
}

class AccountConfig {
  final LoginFunction? login;

  final String? loginWebsite;

  final String? registerWebsite;

  final void Function() logout;

  final List<AccountInfoItem> infoItems;

  final bool Function(String url, String title)? checkLoginStatus;

  final void Function()? onLoginWithWebviewSuccess;

  final List<String>? cookieFields;

  final Future<bool> Function(List<String>)? validateCookies;

  const AccountConfig(
    this.login,
    this.loginWebsite,
    this.registerWebsite,
    this.logout,
    this.checkLoginStatus,
    this.onLoginWithWebviewSuccess,
    this.cookieFields,
    this.validateCookies,
  ) : infoItems = const [];
}

class AccountInfoItem {
  final String title;
  final String Function()? data;
  final void Function()? onTap;
  final WidgetBuilder? builder;

  AccountInfoItem({required this.title, this.data, this.onTap, this.builder});
}

class LoadImageRequest {
  String url;

  Map<String, String> headers;

  LoadImageRequest(this.url, this.headers);
}

/// Legacy settings identify a tab by title alone. Resolve them in place,
/// preserving order and expanding a shared title once for each source.
class ExploreCatalog {
  static const trending = '__bangumi_trending__';

  List<String> configured(Settings settings, {bool editing = false}) {
    final saved = resolve(settings['explore_pages'], keepUnknown: editing);
    final show = settings['showBangumiTrendingInExplore'] != false &&
        (editing || ComicSource.enabled().any((s) => s.isVideoSource));
    if (!show) {
      saved.remove(trending);
    } else if (!saved.contains(trending)) {
      saved.insert(0, trending);
    }
    return saved;
  }

  final entries = <String, ({ComicSource source, ExplorePageData page})>{};
  final _titles = <String, List<String>>{};

  static String id(String source, String title) => 'explore:${jsonEncode([source, title])}';

  ExploreCatalog(Iterable<ComicSource> sources) {
    for (final source in sources) {
      for (final page in source.explorePages) {
        final key = id(source.key, page.title);
        entries[key] = (source: source, page: page);
        (_titles[page.title] ??= []).add(key);
      }
    }
  }

  List<String> resolve(Iterable<dynamic> saved, {bool keepUnknown = false}) {
    final keys = <String>{};
    for (final key in saved.whereType<String>()) {
      if (key == trending || entries.containsKey(key)) {
        keys.add(key);
      } else if (_titles.containsKey(key)) {
        keys.addAll(_titles[key]!);
      } else if (keepUnknown && key.isNotEmpty) {
        keys.add(key);
      }
    }
    return keys.toList();
  }

  String label(String key) {
    final entry = entries[key]!;
    final title = entry.page.title.ts(entry.source.key);
    return _titles[entry.page.title]!.length > 1 ? '$title · ${entry.source.name}' : title;
  }
}

class ExplorePageData {
  final String title;

  final ExplorePageType type;

  final ComicListBuilder? loadPage;

  final ComicListBuilderWithNext? loadNext;

  final Future<Res<List<ExplorePagePart>>> Function()? loadMultiPart;

  /// return a `List` contains `List<Comic>` or `ExplorePagePart`
  final Future<Res<List<Object>>> Function(int index)? loadMixed;

  ExplorePageData(
    this.title,
    this.type,
    this.loadPage,
    this.loadNext,
    this.loadMultiPart,
    this.loadMixed,
  );
}

class ExplorePagePart {
  final String title;

  final List<Comic> comics;

  /// If this is not null, the [ExplorePagePart] will show a button to jump to new page.
  ///
  /// Value of this field should match the following format:
  ///   - search:keyword
  ///   - category:categoryName
  ///
  /// End with `@`+`param` if the category has a parameter.
  final PageJumpTarget? viewMore;

  const ExplorePagePart(this.title, this.comics, this.viewMore);
}

enum ExplorePageType {
  multiPageComicList,
  singlePageWithMultiPart,
  mixed,
  override,
}

typedef SearchFunction =
    Future<Res<List<Comic>>> Function(
      String keyword,
      int page,
      List<String> searchOption,
    );

typedef SearchNextFunction =
    Future<Res<List<Comic>>> Function(
      String keyword,
      String? next,
      List<String> searchOption,
    );

class SearchPageData {
  /// If this is not null, the default value of search options will be first element.
  final List<SearchOptions>? searchOptions;

  final SearchFunction? loadPage;

  final SearchNextFunction? loadNext;

  const SearchPageData(this.searchOptions, this.loadPage, this.loadNext);
}

class SearchOptions {
  final LinkedHashMap<String, String> options;

  final String label;

  final String type;

  final String? defaultVal;

  const SearchOptions(this.options, this.label, this.type, this.defaultVal);

  // Single choices are already option keys. Multi-select uses a JSON list.
  static String? encodeDefault(dynamic value) =>
      value == null || value is String ? value : jsonEncode(value);

  String get defaultValue => defaultVal ?? options.keys.firstOrNull ?? "";
}

typedef CategoryComicsLoader =
    Future<Res<List<Comic>>> Function(
      String category,
      String? param,
      List<String> options,
      int page,
    );

typedef CategoryOptionsLoader =
    Future<Res<List<CategoryComicsOptions>>> Function(
      String category,
      String? param,
    );

class CategoryComicsData {
  /// options
  final List<CategoryComicsOptions>? options;

  final CategoryOptionsLoader? optionsLoader;

  /// [category] is the one clicked by the user on the category page.
  ///
  /// if [BaseCategoryPart.categoryParams] is not null, [param] will be not null.
  ///
  /// [Res.subData] should be maxPage or null if there is no limit.
  final CategoryComicsLoader load;

  final RankingData? rankingData;

  const CategoryComicsData({
    this.options,
    this.optionsLoader,
    required this.load,
    this.rankingData,
  });
}

class RankingData {
  final Map<String, String> options;

  final Future<Res<List<Comic>>> Function(String option, int page)? load;

  final Future<Res<List<Comic>>> Function(String option, String? next)?
  loadWithNext;

  const RankingData(this.options, this.load, this.loadWithNext);
}

class CategoryComicsOptions {
  // The label will not be displayed if it is empty.
  final String label;

  /// Use a [LinkedHashMap] to describe an option list.
  /// key is for loading comics, value is the name displayed on screen.
  /// Default value will be the first of the Map.
  final LinkedHashMap<String, String> options;

  /// If [notShowWhen] contains category's name, the option will not be shown.
  final List<String> notShowWhen;

  final List<String>? showWhen;

  const CategoryComicsOptions(
    this.label,
    this.options,
    this.notShowWhen,
    this.showWhen,
  );
}

class LinkHandler {
  final List<String> domains;

  final String? Function(String url) linkToId;

  const LinkHandler(this.domains, this.linkToId);
}

class ArchiveDownloader {
  final Future<Res<List<ArchiveInfo>>> Function(String cid) getArchives;

  final Future<Res<String>> Function(String cid, String aid) getDownloadUrl;

  const ArchiveDownloader(this.getArchives, this.getDownloadUrl);
}
