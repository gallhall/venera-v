part of 'comic_source.dart';

/// return true if ver1 > ver2
bool compareSemVer(String ver1, String ver2) {
  ver1 = ver1.replaceFirst("-", ".");
  ver2 = ver2.replaceFirst("-", ".");
  List<String> v1 = ver1.split('.');
  List<String> v2 = ver2.split('.');

  for (int i = 0; i < 3; i++) {
    int num1 = int.parse(v1[i]);
    int num2 = int.parse(v2[i]);

    if (num1 > num2) {
      return true;
    } else if (num1 < num2) {
      return false;
    }
  }

  var v14 = v1.elementAtOrNull(3);
  var v24 = v2.elementAtOrNull(3);

  if (v14 != v24) {
    if (v14 == null && v24 != "hotfix") {
      return true;
    } else if (v14 == null) {
      return false;
    }
    if (v24 == null) {
      if (v14 == "hotfix") {
        return true;
      }
      return false;
    }
    return v14.compareTo(v24) > 0;
  }

  return false;
}

class ComicSourceParseException implements Exception {
  final String message;

  ComicSourceParseException(this.message);

  @override
  String toString() {
    return message;
  }
}

class ComicSourceParser {
  /// comic source key
  String? _key;

  String? _name;

  final _prepared =
      'globalThis[${jsonEncode('venera-source-${const Uuid().v4()}')}]';

  Future<ComicSource> parse(
    String js,
    String filePath, {
    String? replacingSyncedKey,
  }) async {
    final prepared = await prepare(
      js,
      filePath,
      replacingKey: replacingSyncedKey,
    );
    try {
      prepared.activate();
      return prepared.source;
    } finally {
      prepared.discard();
    }
  }

  Future<
    ({ComicSource source, void Function() activate, void Function() discard})
  >
  prepare(
    String js,
    String filePath, {
    String? replacingKey,
    String? expectedKey,
  }) async {
    void discard() => JsEngine().runCode('delete $_prepared');
    try {
      final source = await _prepare(js, filePath, replacingKey, expectedKey);
      final hasInit = _checkExists('init');
      return (
        source: source,
        activate: () {
          JsEngine().runCode('ComicSource.sources.$_key = $_prepared');
          if (hasInit) {
            Future.delayed(const Duration(milliseconds: 50), () async {
              if (identical(ComicSource.find(source.key), source)) {
                try {
                  await source.runInit(() => _js.run('init'));
                } catch (e, s) {
                  Log.error(
                    "ComicSource",
                    "Failed to init ${source.key}: $e\n$s",
                  );
                }
              }
            });
          }
        },
        discard: discard,
      );
    } catch (_) {
      discard();
      rethrow;
    }
  }

  Future<ComicSource> _prepare(
    String js,
    String filePath,
    String? replacingKey,
    String? expectedKey,
  ) async {
    js = js.replaceAll("\r\n", "\n");
    var line1 = js
        .split('\n')
        .firstWhereOrNull((e) => e.trim().startsWith("class "));
    if (line1 == null ||
        !line1.startsWith("class ") ||
        !line1.contains("extends ComicSource")) {
      throw ComicSourceParseException("Invalid Content");
    }
    var className = line1.split("class")[1].split("extends ComicSource").first;
    className = className.trim();
    JsEngine().runCode("""(() => { $js
        $_prepared = new $className()
      }).call()
    """, className);
    _name =
        JsEngine().runCode("$_prepared.name") ??
        (throw ComicSourceParseException('name is required'));
    var key =
        JsEngine().runCode("$_prepared.key") ??
        (throw ComicSourceParseException('key is required'));
    var version =
        JsEngine().runCode("$_prepared.version") ??
        (throw ComicSourceParseException('version is required'));
    var minAppVersion = JsEngine().runCode("$_prepared.minAppVersion");
    var url = JsEngine().runCode("$_prepared.url");
    if (minAppVersion != null && minAppVersion != "") {
      if (compareSemVer(minAppVersion, App.version.split('-').first)) {
        throw ComicSourceParseException(
          "minAppVersion @version is required".tlParams({
            "version": minAppVersion,
          }),
        );
      }
    }
    if ((replacingKey ?? expectedKey) != null &&
        key != (replacingKey ?? expectedKey)) {
      throw ComicSourceParseException("Unexpected source key");
    }
    for (var source in ComicSource.all()) {
      if (source.key == key && key != replacingKey) {
        throw ComicSourceParseException("key($key) already exists");
      }
    }
    _key = key;
    _checkKeyValidation();
    _js = SourceScript(key);
    var mediaType = SourceMediaType.parse(
      JsEngine().runCode("$_prepared.mediaType"),
    );
    if (mediaType == SourceMediaType.video &&
        JsEngine().runCode(
              "typeof $_prepared.video?.loadPlayInfo === 'function'",
            ) !=
            true) {
      throw ComicSourceParseException(
        "video.loadPlayInfo is required for video sources",
      );
    }

    var source = ComicSource(
      _name!,
      key,
      _loadAccountConfig(),
      _loadCategoryData(),
      _loadCategoryComicsData(),
      _loadFavoriteData(),
      _loadExploreData(),
      _loadSearchData(),
      _parseSettings(),
      _parseLoadComicFunc(),
      _parseThumbnailLoader(),
      _parseLoadComicPagesFunc(),
      _parseImageLoadingConfigFunc(),
      _parseThumbnailLoadingConfigFunc(),
      filePath,
      url ?? "",
      version ?? "1.0.0",
      _parseCommentsLoader(),
      _parseSendCommentFunc(),
      _parseChapterCommentsLoader(),
      _parseSendChapterCommentFunc(),
      _parseLikeFunc(),
      _parseVoteCommentFunc(),
      _parseLikeCommentFunc(),
      _parseIdMatch(),
      _parseTranslation(),
      _parseClickTagEvent(),
      _parseTagSuggestionSelectFunc(),
      _parseLinkHandler(),
      _getValue("search.enableTagsSuggestions") ?? false,
      _getValue("comic.enableTagsTranslate") ?? false,
      _parseStarRatingFunc(),
      _parseArchiveDownloader(),
      mediaType,
      mediaType == SourceMediaType.video ? _parseLoadVideoPlayInfoFunc() : null,
    );

    if (_checkExists('comic.loadLikes')) {
      source.cardLikes = CardLikes((id) async {
        final value = await _js.run('comic.loadLikes', [id]);
        return value is int && value >= 0 ? value : null;
      });
    }
    await source.loadData();

    return source;
  }

  /// The source object in the engine, once the key is known.
  late SourceScript _js;

  Future<bool> _relogin() => ComicSource.find(_key!)!.reLogin();

  _checkKeyValidation() {
    // 仅允许数字和字母以及下划线
    if (!_key!.contains(RegExp(r"^[a-zA-Z0-9_]+$"))) {
      throw ComicSourceParseException("key $_key is invalid");
    }
  }

  bool _checkExists(String index) {
    try {
      return JsEngine().runCode(
        "$_prepared.$index !== null "
        "&& $_prepared.$index !== undefined",
      );
    } on JSError {
      // A missing parent, e.g. `search.onTagSuggestionSelected` in a source
      // without `search`.
      return false;
    }
  }

  dynamic _getValue(String index) {
    try {
      return JsEngine().runCode("$_prepared.$index");
    } on JSError {
      // A missing parent, as in [_checkExists].
      return null;
    }
  }

  AccountConfig? _loadAccountConfig() {
    if (!_checkExists("account")) {
      return null;
    }

    Future<Res<bool>> Function(String account, String pwd)? login;

    if (_checkExists("account.login")) {
      login = (account, pwd) async {
        return SourceScript.guard(() async {
          await _js.run("account.login", [account, pwd]);
          var source = ComicSource.find(_key!)!;
          source.data.remove(sourceLoginInputs);
          source.data.remove(sourceLoginNeedsValidation);
          source.data["account"] = <String>[account, pwd];
          source.saveData();
          return const Res(true);
        });
      };
    }

    void logout() {
      _js.run("account.logout");
    }

    bool Function(String url, String title)? checkLoginStatus;

    void Function()? onLoginSuccess;

    if (_checkExists('account.loginWithWebview')) {
      checkLoginStatus = (url, title) {
        return _js.run("account.loginWithWebview.checkStatus", [url, title]);
      };

      if (_checkExists('account.loginWithWebview.onLoginSuccess')) {
        onLoginSuccess = () {
          _js.run("account.loginWithWebview.onLoginSuccess");
        };
      }
    }

    Future<bool> Function(List<String>)? validateCookies;

    if (_checkExists('account.loginWithCookies?.validate')) {
      validateCookies = (cookies) async {
        try {
          var res = await _js.run("account.loginWithCookies.validate", [
            cookies,
          ]);
          return res;
        } catch (e) {
          Log.error("Network", "Cookie validation failed (${e.runtimeType})");
          return false;
        }
      };
    }

    return AccountConfig(
      login,
      _getValue("account.loginWithWebview?.url"),
      _getValue("account.registerWebsite"),
      logout,
      checkLoginStatus,
      onLoginSuccess,
      ListOrNull.from(_getValue("account.loginWithCookies?.fields")),
      validateCookies,
    );
  }

  List<ExplorePageData> _loadExploreData() {
    if (!_checkExists("explore")) {
      return const [];
    }
    var length = JsEngine().runCode("$_prepared.explore.length");
    var pages = <ExplorePageData>[];
    for (int i = 0; i < length; i++) {
      final String title = _getValue("explore[$i].title");
      final String type = _getValue("explore[$i].type");
      Future<Res<List<ExplorePagePart>>> Function()? loadMultiPart;
      Future<Res<List<Comic>>> Function(int page)? loadPage;
      Future<Res<List<Comic>>> Function(String? next)? loadNext;
      Future<Res<List<Object>>> Function(int index)? loadMixed;
      if (type == "singlePageWithMultiPart") {
        loadMultiPart = () async {
          return SourceScript.guard(() async {
            var res = await _js.run("explore[$i].load");
            return Res(
              List.from(
                res.keys
                    .map(
                      (e) => ExplorePagePart(
                        e,
                        (res[e] as List)
                            .map<Comic>((e) => Comic.fromJson(e, _key!))
                            .toList(),
                        null,
                      ),
                    )
                    .toList(),
              ),
            );
          }, tag: "Data Analysis");
        };
      } else if (type == "multiPageComicList") {
        if (_checkExists("explore[$i].load")) {
          loadPage = (int page) async {
            return SourceScript.guard(() async {
              var res = await _js.run("explore[$i].load", [page]);
              return Res(
                List.generate(
                  res["comics"].length,
                  (index) => Comic.fromJson(res["comics"][index], _key!),
                ),
                subData: res["maxPage"],
              );
            });
          };
        } else {
          loadNext = (next) async {
            return SourceScript.guard(() async {
              var res = await _js.run("explore[$i].loadNext", [next]);
              return Res(
                List.generate(
                  res["comics"].length,
                  (index) => Comic.fromJson(res["comics"][index], _key!),
                ),
                subData: res["next"],
              );
            });
          };
        }
      } else if (type == "multiPartPage") {
        loadMultiPart = () async {
          return SourceScript.guard(() async {
            var res = await _js.run("explore[$i].load");
            return Res(
              List.from(
                (res as List).map((e) {
                  return ExplorePagePart(
                    e['title'],
                    (e['comics'] as List).map((e) {
                      return Comic.fromJson(e, _key!);
                    }).toList(),
                    PageJumpTarget.parse(_key!, e['viewMore']),
                  );
                }),
              ),
            );
          }, tag: "Data Analysis");
        };
      } else if (type == 'mixed') {
        loadMixed = (index) async {
          return SourceScript.guard(() async {
            var res = await _js.run("explore[$i].load", [index]);
            var list = <Object>[];
            for (var data in (res['data'] as List)) {
              if (data is List) {
                list.add(data.map((e) => Comic.fromJson(e, _key!)).toList());
              } else if (data is Map) {
                list.add(
                  ExplorePagePart(
                    data['title'],
                    (data['comics'] as List).map((e) {
                      return Comic.fromJson(e, _key!);
                    }).toList(),
                    data['viewMore'],
                  ),
                );
              }
            }
            return Res(list, subData: res['maxPage']);
          });
        };
      }
      pages.add(
        ExplorePageData(
          title,
          switch (type) {
            "singlePageWithMultiPart" =>
              ExplorePageType.singlePageWithMultiPart,
            "multiPartPage" => ExplorePageType.singlePageWithMultiPart,
            "multiPageComicList" => ExplorePageType.multiPageComicList,
            "mixed" => ExplorePageType.mixed,
            _ => throw ComicSourceParseException(
              "Unknown explore page type $type",
            ),
          },
          loadPage,
          loadNext,
          loadMultiPart,
          loadMixed,
        ),
      );
    }
    return pages;
  }

  CategoryData? _loadCategoryData() {
    var doc = _getValue("category");

    if (doc?["title"] == null) {
      return null;
    }

    final String title = doc["title"];
    final bool? enableRankingPage = doc["enableRankingPage"];

    var categoryParts = <BaseCategoryPart>[];

    for (var c in doc["parts"]) {
      if (c["categories"] != null && c["categories"] is! List) {
        continue;
      }
      List? categories = c["categories"];
      if (categories == null || categories[0] is Map) {
        // new format
        final String name = c["name"];
        final String type = c["type"];
        final cs = categories
            ?.map(
              (e) => CategoryItem(
                e['label'],
                PageJumpTarget.parse(_key!, e['target']),
              ),
            )
            .toList();
        if (type != "dynamic" && (cs == null || cs.isEmpty)) {
          continue;
        }
        if (type == "fixed") {
          categoryParts.add(FixedCategoryPart(name, cs!));
        } else if (type == "random") {
          categoryParts.add(
            RandomCategoryPart(name, cs!, c["randomNumber"] ?? 1),
          );
        } else if (type == "dynamic" && categories == null) {
          var loader = c["loader"];
          if (loader is! JSInvokable) {
            throw "DynamicCategoryPart loader must be a function";
          }
          categoryParts.add(
            DynamicCategoryPart(name, JSAutoFreeFunction(loader), _key!),
          );
        }
      } else {
        // old format
        final String name = c["name"];
        final String type = c["type"];
        final List<String> tags = List.from(c["categories"]);
        final String itemType = c["itemType"];
        List<String>? categoryParams = ListOrNull.from(c["categoryParams"]);
        final String? groupParam = c["groupParam"];
        if (groupParam != null) {
          categoryParams = List.filled(tags.length, groupParam);
        }
        var cs = <CategoryItem>[];
        for (int i = 0; i < tags.length; i++) {
          PageJumpTarget target;
          if (itemType == 'category') {
            target = PageJumpTarget(_key!, 'category', {
              "category": tags[i],
              "param": categoryParams?.elementAtOrNull(i),
            });
          } else if (itemType == 'search') {
            target = PageJumpTarget(_key!, 'search', {"keyword": tags[i]});
          } else if (itemType == 'search_with_namespace') {
            target = PageJumpTarget(_key!, 'search', {
              "keyword": "$name:$tags[i]",
            });
          } else {
            target = PageJumpTarget(_key!, itemType, null);
          }
          cs.add(CategoryItem(tags[i], target));
        }
        if (type == "fixed") {
          categoryParts.add(FixedCategoryPart(name, cs));
        } else if (type == "random") {
          categoryParts.add(
            RandomCategoryPart(name, cs, c["randomNumber"] ?? 1),
          );
        }
      }
    }

    return CategoryData(
      title: title,
      categories: categoryParts,
      enableRankingPage: enableRankingPage ?? false,
      key: title,
    );
  }

  CategoryComicsData? _loadCategoryComicsData() {
    if (!_checkExists("categoryComics")) return null;

    List<CategoryComicsOptions>? options;
    if (_checkExists("categoryComics.optionList")) {
      options = <CategoryComicsOptions>[];
      for (var element in _getValue("categoryComics.optionList") ?? []) {
        LinkedHashMap<String, String> map = LinkedHashMap<String, String>();
        for (var option in element["options"]) {
          if (option.isEmpty || !option.contains("-")) {
            continue;
          }
          var split = option.split("-");
          var key = split.removeAt(0);
          var value = split.join("-");
          map[key] = value;
        }
        options.add(
          CategoryComicsOptions(
            element["label"] ?? "",
            map,
            List.from(element["notShowWhen"] ?? []),
            element["showWhen"] == null ? null : List.from(element["showWhen"]),
          ),
        );
      }
    }

    CategoryOptionsLoader? optionLoader;
    if (_checkExists("categoryComics.optionLoader")) {
      optionLoader = (category, param) async {
        try {
          dynamic res = _js.run("categoryComics.optionLoader", [
            category,
            param,
          ]);
          if (res is Future) {
            res = await res;
          }
          if (res is! List) {
            return Res.error(
              "Invalid data:\nExpected: List\nGot: ${res.runtimeType}",
            );
          }
          var options = <CategoryComicsOptions>[];
          for (var element in res) {
            if (element is! Map) {
              return Res.error(
                "Invalid option data:\nExpected: Map\nGot: ${element.runtimeType}",
              );
            }
            LinkedHashMap<String, String> map = LinkedHashMap<String, String>();
            for (var option in element["options"] ?? []) {
              if (option.isEmpty || !option.contains("-")) {
                continue;
              }
              var split = option.split("-");
              var key = split.removeAt(0);
              var value = split.join("-");
              map[key] = value;
            }
            options.add(
              CategoryComicsOptions(
                element["label"] ?? "",
                map,
                List.from(element["notShowWhen"] ?? []),
                element["showWhen"] == null
                    ? null
                    : List.from(element["showWhen"]),
              ),
            );
          }
          return Res(options);
        } catch (e) {
          Log.error("Data Analysis", "Failed to load category options.\n$e");
          return Res.error(e.toString());
        }
      };
    }

    RankingData? rankingData;
    if (_checkExists("categoryComics.ranking")) {
      var options = <String, String>{};
      for (var option in _getValue("categoryComics.ranking.options")) {
        if (option.isEmpty || !option.contains("-")) {
          continue;
        }
        var split = option.split("-");
        var key = split.removeAt(0);
        var value = split.join("-");
        options[key] = value;
      }
      Future<Res<List<Comic>>> Function(String option, int page)? load;
      Future<Res<List<Comic>>> Function(String option, String? next)?
      loadWithNext;
      if (_checkExists("categoryComics.ranking.load")) {
        load = (option, page) async {
          return SourceScript.guard(() async {
            var res = await _js.run("categoryComics.ranking.load", [
              option,
              page,
            ]);
            return Res(
              List.generate(
                res["comics"].length,
                (index) => Comic.fromJson(res["comics"][index], _key!),
              ),
              subData: res["maxPage"],
            );
          });
        };
      } else {
        loadWithNext = (option, next) async {
          return SourceScript.guard(() async {
            var res = await _js.run("categoryComics.ranking.loadWithNext", [
              option,
              next,
            ]);
            return Res(
              List.generate(
                res["comics"].length,
                (index) => Comic.fromJson(res["comics"][index], _key!),
              ),
              subData: res["next"],
            );
          });
        };
      }
      rankingData = RankingData(options, load, loadWithNext);
    }

    if (options == null && optionLoader == null) {
      options = [];
    }

    return CategoryComicsData(
      options: options,
      optionsLoader: optionLoader,
      load: (category, param, options, page) async {
        return SourceScript.guard(() async {
          var res = await _js.run("categoryComics.load", [
            category,
            param,
            options,
            page,
          ]);
          return Res(
            List.generate(
              res["comics"].length,
              (index) => Comic.fromJson(res["comics"][index], _key!),
            ),
            subData: res["maxPage"],
          );
        });
      },
      rankingData: rankingData,
    );
  }

  SearchPageData? _loadSearchData() {
    if (!_checkExists("search")) return null;
    var options = <SearchOptions>[];
    for (var element in _getValue("search.optionList") ?? []) {
      LinkedHashMap<String, String> map = LinkedHashMap<String, String>();
      for (var option in element["options"]) {
        if (option.isEmpty || !option.contains("-")) {
          continue;
        }
        var split = option.split("-");
        var key = split.removeAt(0);
        var value = split.join("-");
        map[key] = value;
      }
      options.add(
        SearchOptions(
          map,
          element["label"],
          element['type'] ?? 'select',
          SearchOptions.encodeDefault(element['default']),
        ),
      );
    }

    SearchFunction? loadPage;

    SearchNextFunction? loadNext;

    if (_checkExists('search.load')) {
      loadPage = (keyword, page, searchOption) async {
        return SourceScript.guard(() async {
          var res = await _js.run("search.load", [keyword, searchOption, page]);
          return Res(
            List.generate(
              res["comics"].length,
              (index) => Comic.fromJson(res["comics"][index], _key!),
            ),
            subData: res["maxPage"],
          );
        });
      };
    } else {
      loadNext = (keyword, next, searchOption) async {
        return SourceScript.guard(() async {
          var res = await _js.run("search.loadNext", [
            keyword,
            searchOption,
            next,
          ]);
          return Res(
            List.generate(
              res["comics"].length,
              (index) => Comic.fromJson(res["comics"][index], _key!),
            ),
            subData: res["next"],
          );
        });
      };
    }

    return SearchPageData(options, loadPage, loadNext);
  }

  LoadComicFunc? _parseLoadComicFunc() {
    return (id) async {
      return SourceScript.guard(() async {
        var res = await _js.run("comic.loadInfo", [id]);
        if (res is! Map<String, dynamic>) throw "Invalid data";
        res['comicId'] = id;
        res['sourceKey'] = _key;
        return Res(ComicDetails.fromJson(res));
      });
    };
  }

  LoadComicPagesFunc? _parseLoadComicPagesFunc() {
    return (id, ep) async {
      return SourceScript.guard(() async {
        var res = await _js.run("comic.loadEp", [id, ep]);
        return Res(List.from(res["images"]));
      });
    };
  }

  LoadVideoPlayInfoFunc _parseLoadVideoPlayInfoFunc() {
    return (id, epId) async {
      return SourceScript.guard(() async {
        var res = await _js.run("video.loadPlayInfo", [id, epId]);
        var info = VideoPlayInfo.fromJson(res);
        info = await info.resolveWebSources((url, headers) async {
          var r = await VideoSniffer.sniff(url, headers: headers);
          return (url: r.url, headers: r.headers, type: r.type);
        });
        return Res(info);
      }, describeError: WebSniffingUnsupportedException.describe);
    };
  }

  FavoriteData? _loadFavoriteData() {
    if (!_checkExists("favorites")) return null;

    final bool multiFolder = _getValue("favorites.multiFolder");
    final bool? isOldToNewSort = _getValue("favorites.isOldToNewSort");
    final bool? singleFolderForSingleComic = _getValue(
      "favorites.singleFolderForSingleComic",
    );

    Future<Res<T>> retryZone<T>(Future<Res<T>> Function() func) async {
      if (!ComicSource.find(_key!)!.isLogged) {
        return const Res.error("Not login");
      }
      return SourceScript.withRelogin(func, _relogin);
    }

    Future<Res<bool>> addOrDelFavFunc(
      String comicId,
      String folderId,
      bool isAdding,
      String? favId,
    ) async {
      func() async {
        return SourceScript.guard(() async {
          await _js.run("favorites.addOrDelFavorite", [
            comicId,
            folderId,
            isAdding,
          ]);
          return const Res(true);
        });
      }

      return retryZone(func);
    }

    Future<Res<List<Comic>>> Function(int page, [String? folder])? loadComic;

    Future<Res<List<Comic>>> Function(String? next, [String? folder])? loadNext;

    if (_checkExists("favorites.loadComics")) {
      loadComic = (int page, [String? folder]) async {
        Future<Res<List<Comic>>> func() async {
          return SourceScript.guard(() async {
            var res = await _js.run("favorites.loadComics", [page, folder]);
            return Res(
              List.generate(
                res["comics"].length,
                (index) => Comic.fromJson(res["comics"][index], _key!),
              ),
              subData: res["maxPage"],
            );
          });
        }

        return retryZone(func);
      };
    }

    if (_checkExists("favorites.loadNext")) {
      loadNext = (String? next, [String? folder]) async {
        Future<Res<List<Comic>>> func() async {
          return SourceScript.guard(() async {
            var res = await _js.run("favorites.loadNext", [next, folder]);
            return Res(
              List.generate(
                res["comics"].length,
                (index) => Comic.fromJson(res["comics"][index], _key!),
              ),
              subData: res["next"],
            );
          });
        }

        return retryZone(func);
      };
    }

    Future<Res<Map<String, String>>> Function([String? comicId])? loadFolders;

    Future<Res<bool>> Function(String name)? addFolder;

    Future<Res<bool>> Function(String key)? deleteFolder;

    if (multiFolder) {
      loadFolders = ([String? comicId]) async {
        Future<Res<Map<String, String>>> func() async {
          return SourceScript.guard(() async {
            var res = await _js.run("favorites.loadFolders", [comicId]);
            List<String>? subData;
            if (res["favorited"] != null) {
              subData = List.from(res["favorited"]);
            }
            return Res(Map.from(res["folders"]), subData: subData);
          });
        }

        return retryZone(func);
      };
      if (_checkExists("favorites.addFolder")) {
        addFolder = (name) async {
          return SourceScript.guard(() async {
            await _js.run("favorites.addFolder", [name]);
            return const Res(true);
          });
        };
      }
      if (_checkExists("favorites.deleteFolder")) {
        deleteFolder = (key) async {
          return SourceScript.guard(() async {
            await _js.run("favorites.deleteFolder", [key]);
            return const Res(true);
          });
        };
      }
    }

    return FavoriteData(
      key: _key!,
      title: _name!,
      multiFolder: multiFolder,
      loadComic: loadComic,
      loadNext: loadNext,
      loadFolders: loadFolders,
      addFolder: addFolder,
      deleteFolder: deleteFolder,
      addOrDelFavorite: addOrDelFavFunc,
      isOldToNewSort: isOldToNewSort,
      singleFolderForSingleComic: singleFolderForSingleComic ?? false,
    );
  }

  CommentsLoader? _parseCommentsLoader() {
    if (!_checkExists("comic.loadComments")) return null;
    return (id, subId, page, replyTo) async {
      return SourceScript.guard(() async {
        var res = await _js.run("comic.loadComments", [
          id,
          subId,
          page,
          replyTo,
        ]);
        return Res(
          (res["comments"] as List).map((e) => Comment.fromJson(e)).toList(),
          subData: res["maxPage"],
        );
      });
    };
  }

  SendCommentFunc? _parseSendCommentFunc() {
    if (!_checkExists("comic.sendComment")) return null;
    return (id, subId, content, replyTo) async {
      Future<Res<bool>> func() async {
        return SourceScript.guard(() async {
          await _js.run("comic.sendComment", [id, subId, content, replyTo]);
          return const Res(true);
        });
      }

      return SourceScript.withRelogin(func, _relogin);
    };
  }

  ChapterCommentsLoader? _parseChapterCommentsLoader() {
    if (!_checkExists("comic.loadChapterComments")) return null;
    return (comicId, epId, page, replyTo) async {
      return SourceScript.guard(() async {
        var res = await _js.run("comic.loadChapterComments", [
          comicId,
          epId,
          page,
          replyTo,
        ]);
        return Res(
          (res["comments"] as List).map((e) => Comment.fromJson(e)).toList(),
          subData: res["maxPage"],
        );
      });
    };
  }

  SendChapterCommentFunc? _parseSendChapterCommentFunc() {
    if (!_checkExists("comic.sendChapterComment")) return null;
    return (comicId, epId, content, replyTo) async {
      Future<Res<bool>> func() async {
        return SourceScript.guard(() async {
          await _js.run("comic.sendChapterComment", [
            comicId,
            epId,
            content,
            replyTo,
          ]);
          return const Res(true);
        });
      }

      return SourceScript.withRelogin(func, _relogin);
    };
  }

  GetImageLoadingConfigFunc? _parseImageLoadingConfigFunc() {
    if (!_checkExists("comic.onImageLoad")) {
      return null;
    }
    return (imageKey, comicId, ep) async {
      var res = _js.run("comic.onImageLoad", [imageKey, comicId, ep]);
      if (res is Future) {
        return await res;
      }
      return res;
    };
  }

  GetThumbnailLoadingConfigFunc? _parseThumbnailLoadingConfigFunc() {
    if (!_checkExists("comic.onThumbnailLoad")) {
      return null;
    }
    return (imageKey) {
      var res = _js.run("comic.onThumbnailLoad", [imageKey]);
      if (res is! Map) {
        Log.error("Network", "function onThumbnailLoad return invalid data");
        throw "function onThumbnailLoad return invalid data";
      }
      return res as Map<String, dynamic>;
    };
  }

  ComicThumbnailLoader? _parseThumbnailLoader() {
    if (!_checkExists("comic.loadThumbnails")) {
      return null;
    }
    return (id, next) async {
      return SourceScript.guard(() async {
        var res = await _js.run("comic.loadThumbnails", [id, next]);
        return Res(List<String>.from(res['thumbnails']), subData: res['next']);
      });
    };
  }

  LikeOrUnlikeComicFunc? _parseLikeFunc() {
    if (!_checkExists("comic.likeComic")) {
      return null;
    }
    return (id, isLiking) async {
      return SourceScript.guard(() async {
        await _js.run("comic.likeComic", [id, isLiking]);
        return const Res(true);
      });
    };
  }

  VoteCommentFunc? _parseVoteCommentFunc() {
    if (!_checkExists("comic.voteComment")) {
      return null;
    }
    return (id, subId, commentId, isUp, isCancel) async {
      return SourceScript.guard(() async {
        var res = await _js.run("comic.voteComment", [
          id,
          subId,
          commentId,
          isUp,
          isCancel,
        ]);
        return Res(res is num ? res.toInt() : 0);
      });
    };
  }

  LikeCommentFunc? _parseLikeCommentFunc() {
    if (!_checkExists("comic.likeComment")) {
      return null;
    }
    return (id, subId, commentId, isLiking) async {
      return SourceScript.guard(() async {
        var res = await _js.run("comic.likeComment", [
          id,
          subId,
          commentId,
          isLiking,
        ]);
        return Res(res is num ? res.toInt() : 0);
      });
    };
  }

  Map<String, Map<String, dynamic>> _parseSettings() {
    var value = _getValue("settings");
    if (value is Map) {
      var newMap = <String, Map<String, dynamic>>{};
      for (var e in value.entries) {
        if (e.key is! String) {
          continue;
        }
        var v = <String, dynamic>{};
        for (var e2 in e.value.entries) {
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
    return {};
  }

  RegExp? _parseIdMatch() {
    if (!_checkExists("comic.idMatch")) {
      return null;
    }
    return RegExp(_getValue("comic.idMatch"));
  }

  Map<String, Map<String, String>>? _parseTranslation() {
    if (!_checkExists("translation")) {
      return null;
    }
    var data = _getValue("translation");
    var res = <String, Map<String, String>>{};
    for (var e in data.entries) {
      res[e.key] = Map<String, String>.from(e.value);
    }
    return res;
  }

  HandleClickTagEvent? _parseClickTagEvent() {
    if (!_checkExists("comic.onClickTag")) {
      return null;
    }
    return (namespace, tag) {
      var res = _js.run("comic.onClickTag", [namespace, tag]);
      if (res is! Map) {
        return null;
      }
      var r = Map<String, dynamic>.from(res);
      r.removeWhere((key, value) => value == null);
      return PageJumpTarget.parse(_key!, r);
    };
  }

  TagSuggestionSelectFunc? _parseTagSuggestionSelectFunc() {
    if (!_checkExists("search.onTagSuggestionSelected")) {
      return null;
    }
    return (namespace, tag) {
      var res = _js.run("search.onTagSuggestionSelected", [namespace, tag]);
      return res is String ? res : "$namespace:$tag";
    };
  }

  LinkHandler? _parseLinkHandler() {
    if (!_checkExists("comic.link")) {
      return null;
    }
    List<String> domains = List.from(_getValue("comic.link.domains"));
    linkToId(String link) {
      var res = _js.run("comic.link.linkToId", [link]);
      return res as String?;
    }

    return LinkHandler(domains, linkToId);
  }

  StarRatingFunc? _parseStarRatingFunc() {
    if (!_checkExists("comic.starRating")) {
      return null;
    }
    return (id, rating) async {
      return SourceScript.guard(() async {
        await _js.run("comic.starRating", [id, rating]);
        return const Res(true);
      });
    };
  }

  ArchiveDownloader? _parseArchiveDownloader() {
    if (!_checkExists("comic.archive")) {
      return null;
    }
    return ArchiveDownloader(
      (cid) async {
        return SourceScript.guard(() async {
          var res = await _js.run("comic.archive.getArchives", [cid]);
          return Res(
            (res as List).map((e) => ArchiveInfo.fromJson(e)).toList(),
          );
        });
      },
      (cid, aid) async {
        return SourceScript.guard(() async {
          var res = await _js.run("comic.archive.getDownloadUrl", [cid, aid]);
          return Res(res as String);
        });
      },
    );
  }
}
