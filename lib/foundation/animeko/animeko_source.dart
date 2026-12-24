import 'dart:convert';

import 'package:venera/foundation/source_repository.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/bangumi/release_lines.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/consts.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/foundation/torrent/torrent_id.dart';
import 'package:venera/foundation/video/video_sniffer.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/network/bangumi_network.dart';
import 'package:venera/network/network_error.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/translations.dart';

import 'animeko_json_api_engine.dart';
import 'animeko_rss_engine.dart';
import 'animeko_selector_engine.dart';
import 'animeko_source_config.dart';
import 'mikan.dart';
import 'rss_preferences.dart';
import 'episode_cache.dart';
import 'episode_unavailable.dart';

export 'episode_unavailable.dart';

export 'animeko_source_config.dart';

abstract final class AnimekoSource {
  static final _runtimes = Expando<_AnimekoRuntime>();
  static final _mikanMappings = <String, MikanMapping>{};

  static bool supportsBangumiSubject(ComicSource source) =>
      source.animekoSource != null && isMikanSource(source.animekoSource!);

  static Future<Comic?> findBangumiSubject(ComicSource source, int subjectId,
      List<String> keywords) async {
    if (!supportsBangumiSubject(source)) {
      return null;
    }
    var runtime = _runtimes[source] ??= _AnimekoRuntime(source.animekoSource!);
    var mapping = _mikanMappings.putIfAbsent(runtime.mikanHost, () =>
      MikanMapping(runtime.mikanHost, appdata.implicitData,
        appdata.writeImplicitData));
    var id = await mapping.findBangumiId(subjectId, keywords, (url) =>
      runtime.send(AnimekoRequest(url, headers: {'accept': 'text/html'}),
        interval: 1000));
    if (id == null) {
      return null;
    }
    var title = mapping.titleFor(id) ?? keywords.firstOrNull ?? '$id';
    return Comic(title, '', jsonEncode({
      'keyword': title, 'mikanBangumiId': id,
    }), null, null, '', source.key, null, null);
  }

  static void clearSearchCache(ComicSource source) {
    final runtime = _runtimes[source];
    runtime?._cache.clear();
    runtime?._rssSearches.clear();
    runtime?._mikanFeeds.clear();
  }

  static void forgetEpisodes(ComicSource source, String id) {
    var runtime = _runtimes[source];
    if (runtime == null) {
      return;
    }
    var keys = animekoEpisodeCacheKeys(runtime.entry, id);
    for (var keyword in keys.keywords) {
      runtime._rssSearches.remove(keyword);
    }
    runtime._mikanFeeds.remove(keys.mikanId);
  }

  static bool isRssSource(ComicSource source) =>
      source.animekoSource?.factoryId == 'rss';

  /// Recover the releases actually exposed by these BT chapters, without a
  /// second search or parsing the decorated chapter labels in the UI.
  static Map<String, RssRelease> chapterReleases(ComicDetails details) {
    var releases = <String, RssRelease>{};
    for (var id in details.chapters?.allChapters.keys ?? <String>[]) {
      try {
        var torrent = TorrentId.decode(id);
        releases[id] = RssRelease(title: torrent.title, url: torrent.url,
          infoHash: torrent.hash);
      } on FormatException {
        // Ignore stale/non-torrent chapters in a restored details object.
      } on TypeError {
        // A chapter from another source is not a torrent descriptor.
      }
    }
    return releases;
  }

  /// Batches have one source chapter but require a different file per episode.
  /// Keep single-release IDs unchanged for existing downloads and history.
  static String playbackChapterId(EpisodeReleaseChapter match) {
    var torrent = TorrentId.decode(match.chapterId);
    if (torrent.episode == match.torrentEpisode) {
      return match.chapterId;
    }
    return TorrentId(torrent.url, torrent.title, episode: match.torrentEpisode,
      hash: torrent.hash).encode();
  }

  /// Raw releases for the download sheet. Subject filters belong to that
  /// sheet, so global playback subtitle preferences must not remove lines.
  static Future<List<RssRelease>> downloadReleases(ComicSource source,
      int subjectId, String keyword, {List<String> names = const [],
      bool useSubjectLookup = true}) async {
    if (!isRssSource(source)) {
      return [];
    }
    var runtime = _runtimes[source] ??= _AnimekoRuntime(source.animekoSource!);
    var exact = useSubjectLookup
        ? await findBangumiSubject(source, subjectId, [keyword]) : null;
    var mikan = exact == null ? null : runtime.mikanId(exact.id);
    if (mikan != null) {
      return runtime.mikanReleases(mikan);
    }
    var queries = [keyword];
    var releases = await runtime.rssReleases(keyword);
    if (releases.isEmpty) {
      queries.addAll(AnimekoRssEngine.seriesKeywords([keyword]));
    }
    var id = AnimekoRssEngine.subjectId(keyword, keywords: queries,
      names: names.isEmpty ? [keyword] : names);
    return (await AnimekoRssEngine.subjectGroups(id, runtime.rssReleases,
      includeUnmarked: true))
        .expand((g) => g.releases).toList();
  }

  static Future<List<Comic>> findRssBangumiSubject(ComicSource source,
      List<String> keywords, List<String> names,
      {void Function(bool)? onFiltered}) async {
    var runtime = _runtimes[source] ??= _AnimekoRuntime(source.animekoSource!);
    var queries = keywords.where((k) => k.trim().isNotEmpty).toSet()
        .take(3).toList();
    if (queries.isEmpty) {
      return [];
    }
    var pages = [for (var query in queries) await runtime.rssReleases(query)];
    if (pages.every((page) => page.isEmpty)) {
      var series = AnimekoRssEngine.seriesKeywords(queries);
      if (series.isNotEmpty) {
        queries = series;
        pages = [for (var query in queries) await runtime.rssReleases(query)];
      }
    }
    var items = AnimekoRssEngine.merge(pages, names: names);
    var selection = RssPreferences.fromSettings((key) => appdata.settings[key])
        .selectSubjects(AnimekoRssEngine.subjects(queries.first, items,
          keywords: queries, names: names));
    onFiltered?.call(selection.onlyWithoutChineseSubtitles);
    var subjects = selection.subjects;
    for (var subject in subjects) {
      runtime._subjects[subject.id] = AnimekoSubject(subject.id, subject.title, '');
    }
    while (runtime._subjects.length > 1000) {
      runtime._subjects.remove(runtime._subjects.keys.first);
    }
    return [for (var subject in subjects)
      Comic(subject.title, '', subject.id, null, null, '', source.key, null, null)];
  }

  static const fileExtension = '.animeko.json';
  static const defaultSubscriptionUrl =
      'https://sub.creamycake.org/v1/css1.json';

  static String get subscriptionUrl {
    var value = appdata.settings['animekoSubscriptionUrl'];
    return value is String && value.trim().isNotEmpty
        ? value.trim()
        : defaultSubscriptionUrl;
  }

  static bool isSubscription(String content) {
    try {
      return AnimekoSourceConfig.isSubscription(jsonDecode(content));
    } catch (_) {
      return false;
    }
  }

  /// animeko-subs publishes its BT/RSS sources in a file of their own.
  static const btSubscriptionUrl = 'https://sub.creamycake.org/v1/bt1.json';

  /// More BT/RSS sites, kept with venera-v's own sources.
  static const extraBtSubscriptionUrl = SourceRepository.btUrl;

  static Future<List<AnimekoSourceConfig>> loadSubscription(String url) async {
    Future<List<AnimekoSourceConfig>> load(String url) async {
      if (SourceRepository.isBt(url)) {
        return AnimekoSourceConfig.parse(await const SourceRepository().bt(), url);
      }
      var response = await AppDio().get<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          headers: {'cache-time': 'no'},
        ),
      );
      return AnimekoSourceConfig.parse(response.data!, url);
    }

    if (url != defaultSubscriptionUrl) {
      return load(url);
    }
    // The default list includes the BT sources; without them the web
    // sources still load.
    var bt = [
      for (var extra in [btSubscriptionUrl, extraBtSubscriptionUrl])
        load(extra).catchError((Object e) {
          Log.warning('Animeko', 'Failed to load $extra: $e');
          return <AnimekoSourceConfig>[];
        }),
    ];
    return [
      ...await load(url),
      for (var list in await Future.wait(bt)) ...list,
    ];
  }

  static String _stored(AnimekoSourceConfig entry, String url) =>
      jsonEncode({'subscription': url, 'source': entry.source});

  static Future<({ComicSource source, String contents})> prepare(
    AnimekoSourceConfig entry, {
    ComicSource? replacing,
  }) async {
    if (!entry.isSupported) {
      throw entry.unsupportedReason!.tl;
    }
    if (replacing != null && (!replacing.isAnimeko || replacing.key != entry.key)) {
      throw 'Invalid Animeko source update'.tl;
    }
    if (replacing == null && ComicSource.find(entry.key) != null) {
      throw 'Source @name is already installed'.tlParams({'name': entry.name});
    }
    final url = replacing?.animekoSource?.subscription ?? entry.subscription;
    final source = create(
      AnimekoSourceConfig(entry.source, url),
      replacing?.filePath ??
          FilePath.join(App.dataPath, 'comic_source', '${entry.key}$fileExtension'),
    );
    await source.loadData();
    return (source: source, contents: _stored(entry, url));
  }

  static Future<ComicSource> load(File file) async =>
      parseStored(await file.readAsString(), file.path);

  static Future<ComicSource> parseStored(String contents, String path) async {
    var json = jsonDecode(contents);
    var entry = AnimekoSourceConfig(
      animekoMap(json['source']),
      json['subscription']?.toString() ?? '',
    );
    var source = create(entry, path);
    await source.loadData();
    return source;
  }

  static ComicSource create(AnimekoSourceConfig entry, String filePath) {
    if (!entry.isSupported) {
      throw entry.unsupportedReason!.tl;
    }
    var runtime = _AnimekoRuntime(entry);
    var source = ComicSource(
      entry.name,
      entry.key,
      null,
      null,
      null,
      null,
      const [],
      SearchPageData(null, (keyword, page, options) async {
        if (page > 1) {
          return const Res([], subData: 1);
        }
        try {
          var result = await runtime.search(keyword);
          return AnimekoSearchResult([
            for (var item in result.items)
              Comic(
                item.name,
                '',
                item.id,
                null,
                null,
                '',
                entry.key,
                null,
                null,
              ),
          ], onlyWithoutChineseSubtitles: result.onlyWithoutChineseSubtitles);
        } catch (e, s) {
          return _error(entry, e, s);
        }
      }, null),
      null,
      (id) async {
        try {
          return Res(await runtime.details(id));
        } catch (e, s) {
          return _error(entry, e, s);
        }
      },
      null,
      null,
      null,
      (url) => {
        'headers': {'User-Agent': runtime.userAgent},
      },
      filePath,
      entry.subscription.isEmpty ? subscriptionUrl : entry.subscription,
      entry.version,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      false,
      false,
      null,
      null,
      SourceMediaType.video,
      (id, epId) async {
        try {
          if (epId == null) {
            throw AnimekoEpisodesUnavailable();
          }
          return Res(await runtime.play(id, epId));
        } catch (e, s) {
          return _error(entry, e, s);
        }
      },
      null,
      entry,
    );
    _runtimes[source] = runtime;
    return source;
  }

  static Res<T> _error<T>(AnimekoSourceConfig entry, Object e, StackTrace s) {
    Log.warning('Animeko', '${entry.name}: $e\n$s');
    return Res.error('${entry.name}: ${describeNetworkError(e)}', errorCause: e);
  }
}

class AnimekoSearchResult extends Res<List<Comic>> {
  final bool onlyWithoutChineseSubtitles;
  const AnimekoSearchResult(super.data,
      {required this.onlyWithoutChineseSubtitles}) : super(subData: 1);
}

class _AnimekoRuntime {
  final AnimekoSourceConfig entry;
  late final web = AnimekoSelectorEngine(entry);
  late final api = AnimekoJsonApiEngine(entry);
  late final rss = AnimekoRssEngine(entry);
  final _rssSearches = <String, List<RssRelease>>{};
  final _mikanFeeds = <int, List<RssRelease>>{};
  String get mikanHost => Uri.parse(entry.searchConfig['searchUrl'] as String).host;

  int? mikanId(String id) => isMikanSource(entry)
      ? (jsonDecode(id) as Map)['mikanBangumiId'] as int? : null;
  bool get isRss => entry.factoryId == 'rss';
  _AnimekoRuntime(this.entry);

  static final _gates = <String, _RequestGate>{};
  final _subjects = <String, AnimekoSubject>{};
  final _cache = <String, ({DateTime time, List<AnimekoSubject> items,
    bool showRaw, bool onlyWithoutChineseSubtitles})>{};

  String get userAgent {
    var ua = entry.searchConfig['userAgent']?.toString().trim() ?? '';
    if (ua.isEmpty && !entry.isJsonApi) {
      ua =
          animekoMap(
            web.matchVideo['addHeadersToVideo'],
          )['userAgent']?.toString().trim() ??
          '';
    }
    return ua.isEmpty ? webUA : ua;
  }

  Future<String> send(
    AnimekoRequest request, {
    int? interval,
    bool emptyOnNotFound = true,
  }) async {
    interval ??=
        (entry.searchConfig['requestInterval'] as num?)?.toInt() ??
        (entry.isJsonApi ? 1000 : 3000);
    await (_gates.putIfAbsent(entry.key, _RequestGate.new)).wait(interval);
    var response = await BangumiNetwork.dio().request<String>(
      request.url,
      data: request.body,
      options: Options(
        method: request.method,
        responseType: ResponseType.plain,
        validateStatus: (_) => true,
        headers: {
          for (var header in request.headers.entries)
            header.key.toLowerCase(): header.value,
          'user-agent': userAgent,
          'cache-time': 'no',
        },
      ),
    );
    if (response.statusCode == 404 && emptyOnNotFound) {
      return isRss ? '<rss><channel/></rss>' : entry.isJsonApi ? '[]' : '';
    }
    var status = response.statusCode ?? 0;
    // Cloudflare's own errors: the site behind it is down, not the request.
    if (status >= 520 && status <= 526) {
      throw 'The site is unreachable (HTTP @status), try again later'
          .tlParams({'status': status});
    }
    if (status >= 400) {
      throw 'HTTP error @status'.tlParams({'status': status});
    }
    return response.data ?? '';
  }

  Future<List<RssRelease>> rssReleases(String keyword) async {
    var items = _rssSearches[keyword] ??= await rss.search(keyword,
      (request) => send(request));
    while (_rssSearches.length > 32) {
      _rssSearches.remove(_rssSearches.keys.first);
    }
    return items;
  }

  Future<List<RssSubject>> rssSubjects(String keyword) async =>
      AnimekoRssEngine.subjects(keyword, await rssReleases(keyword));

  Future<({List<AnimekoSubject> items, bool onlyWithoutChineseSubtitles})>
      search(String keyword) async {
    var onlyWithoutChineseSubtitles = false;
    var showRaw = appdata.settings['btShowRaw'] == true;
    var ttl =
        (entry.searchConfig['searchCacheTtl'] as num?)?.toInt() ?? 7200000;
    var cached = _cache[keyword];
    if (ttl > 0 &&
        cached != null && (!isRss || cached.showRaw == showRaw) &&
        DateTime.now().difference(cached.time).inMilliseconds < ttl) {
      return (items: cached.items,
        onlyWithoutChineseSubtitles: cached.onlyWithoutChineseSubtitles);
    }
    List<AnimekoSubject> items;
    if (isRss) {
      // One subject per search (and season), its release groups as
      // channels: a release group alone is not a show, and a Bangumi subject
      // should match the whole feed instead of the group with the closest
      // title.
      _rssSearches.remove(keyword);
      var selection = RssPreferences.fromSettings((key) => appdata.settings[key])
          .selectSubjects(await rssSubjects(keyword));
      onlyWithoutChineseSubtitles = selection.onlyWithoutChineseSubtitles;
      items = [
        for (var subject in selection.subjects)
          AnimekoSubject(subject.id, subject.title, ''),
      ];
    } else {
      items = entry.isJsonApi
        ? api.parseSearch(await send(api.searchRequest(keyword)))
        : web.parseSearch(await send(
            web.searchRequest(keyword),
            emptyOnNotFound: !web.searchReturnsJson,
          ));
    }
    for (var item in items) {
      _subjects[item.id] = item;
    }
    while (_subjects.length > 1000) {
      _subjects.remove(_subjects.keys.first);
    }
    if (ttl > 0) {
      _cache[keyword] = (time: DateTime.now(), items: items, showRaw: showRaw,
        onlyWithoutChineseSubtitles: onlyWithoutChineseSubtitles);
      while (_cache.length > 32) {
        _cache.remove(_cache.keys.first);
      }
    }
    return (items: items, onlyWithoutChineseSubtitles: onlyWithoutChineseSubtitles);
  }

  String knownTitle(String id) {
    var known = _subjects[id];
    if (known != null) {
      return known.name;
    }
    var type = ComicType(entry.key.hashCode);
    var history = HistoryManager().find(id, type);
    if (history != null) {
      return history.title;
    }
    var folders = LocalFavoritesManager().find(id, type);
    if (folders.isNotEmpty) {
      return LocalFavoritesManager().getComic(folders.first, id, type).name;
    }
    return id;
  }

  Future<List<RssRelease>> mikanReleases(int id) async {
    var releases = _mikanFeeds[id] ??= AnimekoRssEngine.parse(await send(
      AnimekoRequest(Uri.https(mikanHost, '/RSS/Bangumi',
        {'bangumiId': '$id'}).toString())));
    while (_mikanFeeds.length > 32) {
      _mikanFeeds.remove(_mikanFeeds.keys.first);
    }
    return releases;
  }

  Future<List<AnimekoChannel>> channels(String id, String title) async {
    if (isRss) {
      var exact = mikanId(id);
      if (exact != null) {
        var releases = await mikanReleases(exact);
        var groups = RssPreferences.fromSettings((key) => appdata.settings[key])
            .order(AnimekoRssEngine.subjectKeyword(id),
              AnimekoRssEngine.group(releases));
        return [for (var group in groups)
          AnimekoChannel(group.name.displayName, group.episodes)];
      }
      var keyword = AnimekoRssEngine.subjectKeyword(id);
      var groups = await AnimekoRssEngine.subjectGroups(id, rssReleases);
      return [for (var group in RssPreferences.fromSettings((key) => appdata.settings[key])
          .order(keyword, groups))
        AnimekoChannel(group.name.displayName, group.episodes)];
    }
    return entry.isJsonApi
        ? api.parseChannels(
            await send(
              api.prepareRequest(api.subject, api.subjectVariables(id, title)),
            ),
            id,
            title,
          )
        : web.parseChannels(
            await send(AnimekoRequest(id, headers: {'Accept': 'text/html'})),
            id,
          );
  }

  Future<ComicDetails> details(String id) async {
    var title = isRss
        ? _subjects[id]?.name ?? AnimekoRssEngine.subjectKeyword(id)
        : knownTitle(id);
    var groups = await channels(id, title);
    if (!isRss) {
      groups = entry.orderChannels(groups, (g) => g.name);
    }
    groups = groups.where((g) => g.episodes.isNotEmpty).toList();
    if (groups.isEmpty) {
      throw AnimekoEpisodesUnavailable();
    }
    var chapters = <String, Map<String, String>>{};
    for (var i = 0; i < groups.length; i++) {
      var group = groups[i];
      var base = group.name ?? 'Line @n'.tlParams({'n': i + 1});
      var name = base;
      for (var n = 2; chapters.containsKey(name); n++) {
        name = '$base ($n)';
      }
      chapters[name] = {for (var e in group.episodes) e.id: e.name};
    }
    return ComicDetails.fromJson({
      'title': title,
      'cover': '',
      'description': entry.description,
      'tags': <String, List<String>>{},
      'chapters': chapters,
      'sourceKey': entry.key,
      'comicId': id,
      'url': isRss
          ? mikanId(id) != null
              ? Uri.https(mikanHost, '/Home/Bangumi/${mikanId(id)}').toString()
              : rss.searchRequest(AnimekoRssEngine.subjectKeyword(id)).url
          : entry.isJsonApi ? api.subjectUrl(id) : id,
    });
  }

  Future<VideoPlayInfo> play(String id, String episodeId) async {
    if (isRss) {
      var torrent = TorrentId.decode(episodeId);
      var magnet = torrent.fallbackMagnet;
      return VideoPlayInfo(
        sources: [
          VideoPlaySource(url: torrent.url, name: entry.name),
          if (magnet != null) VideoPlaySource(url: magnet, name: 'Magnet'),
        ],
        isTorrent: true,
        torrentEpisode: torrent.episode,
      );
    }
    String url;
    VideoStreamType? sniffedType;
    var headers = <String, String>{'User-Agent': userAgent};
    if (entry.isJsonApi) {
      var variables = Map<String, String>.from(jsonDecode(episodeId));
      var directPath =
          animekoMap(api.subject['episodes'])['selectVideoUrl']?.toString() ??
          '';
      String? direct;
      if (directPath.isNotEmpty) {
        // Signed list URLs must be refreshed at playback time.
        for (var group in await channels(
          id,
          variables['subjectName'] ?? knownTitle(id),
        )) {
          for (var episode in group.episodes) {
            var fresh = Map<String, String>.from(jsonDecode(episode.id));
            if (fresh['id'] == variables['id'] &&
                fresh['channelMatch'] == variables['channelMatch']) {
              direct = episode.videoUrl;
            }
          }
        }
      }
      var result =
          direct ??
          api.parseVideo(
            await send(api.prepareRequest(api.play, variables)),
            variables['channelMatch'],
          );
      if (result == null) {
        throw 'No video candidate for this channel'.tl;
      }
      url = result;
      var referer = api.play['referer']?.toString().trim() ?? '';
      if (referer.isNotEmpty) {
        headers['Referer'] = referer;
      }
      for (var header in AnimekoJsonApiEngine.headerLines(
        api.play['videoHeaders']?.toString() ?? '',
      ).entries) {
        var value = AnimekoJsonApiEngine.fill(header.value, variables);
        if (!value.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
          headers.removeWhere((key, _) => key.toLowerCase() == header.key);
          headers[header.key] = value;
        }
      }
    } else {
      headers.addAll({
        'Sec-Ch-Ua-Mobile': '?0',
        'Sec-Ch-Ua-Platform': 'macOS',
        'Sec-Fetch-Dest': 'video',
        'Sec-Fetch-Mode': 'no-cors',
        'Sec-Fetch-Site': 'cross-site',
      });
      var referer =
          animekoMap(
            web.matchVideo['addHeadersToVideo'],
          )['referer']?.toString() ??
          '';
      if (referer.trim().isNotEmpty) {
        headers['Referer'] = referer;
      }
      var direct = web.matchVideoUrl(episodeId);
      if (direct != null) {
        url = direct;
      } else {
        final initialCookies = <String, String>{};
        for (final line in const LineSplitter().convert(
          web.matchVideo['cookies']?.toString() ?? '',
        )) {
          final equals = line.indexOf('=');
          if (equals > 0) {
            final name = line.substring(0, equals).trim();
            if (name.isNotEmpty) {
              initialCookies[name] = line.substring(equals + 1).trim();
            }
          }
        }
        final result = await VideoSniffer.sniff(
          episodeId,
          // An unusable pattern falls back to the default stream detection
          // rather than matching nothing.
          match: web.videoRegex,
          nested: web.nestedRegex,
          userAgent: userAgent,
          initialCookies: initialCookies,
        );
        url = result.url;
        sniffedType = result.type;
        if (App.isLinux) {
          headers = {...result.headersWithObservedReferrer, ...headers};
        }
      }
    }
    return VideoPlayInfo(
      sources: [
        VideoPlaySource(
          url: url,
          name: entry.name,
          type: sniffedType ?? VideoSniffer.typeOf(url),
        ),
      ],
      headers: headers,
    );
  }
}

/// Serializes request start times, including concurrent searches and playback.
class _RequestGate {
  Future<void> _tail = Future.value();
  DateTime? _last;
  Future<void> wait(int interval) {
    var next = _tail.then((_) async {
      var remaining =
          interval -
          (_last == null
              ? interval
              : DateTime.now().difference(_last!).inMilliseconds);
      if (remaining > 0) {
        await Future<void>.delayed(Duration(milliseconds: remaining));
      }
      _last = DateTime.now();
    });
    _tail = next;
    return next;
  }
}
