import 'dart:async';
import 'dart:collection';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/platform/platform_capabilities.dart';
import 'package:venera/pages/webview.dart';

import 'web_sniffing_unsupported_exception.dart';
import 'linux_video_sniff_session.dart';
import 'video_sniff_operation.dart';

export 'web_sniffing_unsupported_exception.dart';

/// A stream found by [VideoSniffer], with the headers the page used.
class VideoSniffResult {
  final String url;

  /// `Referer`, `Origin`, `User-Agent` and `Cookie` of the page's request,
  /// for the player and downloads to fetch the stream the same way. No
  /// `Referer` if the page's referrer policy sends none.
  final Map<String, String> headers;

  final VideoStreamType type;

  /// Whether the native backend observed the stream request's referrer.
  /// An absent Referer in that case means the browser omitted it.
  final bool hasObservedReferrer;

  const VideoSniffResult(
    this.url,
    this.headers,
    this.type, {
    this.hasObservedReferrer = false,
  });

  /// Replay headers for rules that supply their own referrer fallback.
  Map<String, String> get headersWithObservedReferrer =>
      hasObservedReferrer ? headers : (Map.of(headers)..remove('Referer'));

  /// A `VideoPlaySource`-like object for video sources.
  Map<String, dynamic> toJson() => {
    "url": url,
    "headers": headers,
    "type": type.name,
  };
}

/// Native observations for one page. An empty map means that the request
/// was observed without replayable headers. Null means we do not know.
class SniffRequestHeaders {
  final _entries = <String, Map<String, String>>{};

  void record(String url, Map<String, String>? headers) {
    _entries.remove(url);
    if (headers == null) return;
    if (_entries.length >= 1000) _entries.remove(_entries.keys.first);
    _entries[url] = VideoSniffer.replayHeaders(headers);
  }

  Map<String, String>? resolve(String url, Map<String, String>? direct) =>
      direct ?? _entries[url];
}

/// Opens a web page in a hidden webview and waits for the video stream it
/// requests, for sites whose player builds the stream url in the page.
///
/// Requests are intercepted natively on Android, Linux and Windows, frames
/// included. On iOS and macOS, and as a fallback, a script in each frame
/// reports `fetch`, `XMLHttpRequest` and media element urls. The script
/// also reports HLS playlists by their content, for urls without an
/// extension. Videos in the page are started muted, as many players load
/// the stream on play.
///
/// Android and Linux can report the intercepted `Referer` the page sent.
/// Otherwise it follows the frame's referrer policy, see [refererFor]: CDNs
/// often reject a foreign referer, which players avoid with
/// `<meta name="referrer" content="never">`.
class VideoSniffer {
  static bool get isSupported =>
      PlatformCapabilities.instance.webSniffing.isSupported;

  /// Stream urls, by extension: HLS, DASH and common files. Segments
  /// (`.ts`, `.m4s`) are not streams.
  static final defaultPattern = RegExp(
    r'\.(m3u8|mpd|mp4|m4v|webm|mkv|mov|flv)$',
    caseSensitive: false,
  );

  /// Whether [url] is a stream: [match] (a regular expression on the
  /// whole url) or [defaultPattern] (on the path), and not [exclude].
  /// Without [match], [confirmed] urls, known to be streams by their
  /// content or a media element, need not match [defaultPattern].
  static bool isStream(
    String url, {
    RegExp? match,
    RegExp? exclude,
    bool confirmed = false,
  }) {
    var uri = Uri.tryParse(url);
    if (uri == null || !uri.isScheme('http') && !uri.isScheme('https')) {
      return false;
    }
    if (exclude != null && exclude.hasMatch(url)) return false;
    if (match != null) return match.hasMatch(url);
    return confirmed || defaultPattern.hasMatch(uri.path);
  }

  /// A stream url in the query of [url], as iframe players take them,
  /// e.g. `https://player.com/?url=https://cdn.com/a.m3u8`.
  static String? embeddedStream(String url, {RegExp? exclude}) {
    var uri = Uri.tryParse(url);
    if (uri == null || !uri.hasQuery) return null;
    Map<String, String> query;
    try {
      query = uri.queryParameters;
    } catch (_) {
      return null;
    }
    for (var value in query.values) {
      if (isStream(value.trim(), exclude: exclude)) return value.trim();
    }
    return null;
  }

  /// Prefers the reported stream; an embedded query stream is only a
  /// deferred fallback when the reported url is not itself a stream.
  static ({String url, bool deferred})? streamCandidate(
    String url, {
    RegExp? match,
    RegExp? exclude,
    String kind = 'request',
    bool embedded = false,
    RegExp? nested,
  }) {
    if (nested?.hasMatch(url) ?? false) {
      return null;
    }
    if (isStream(
      url,
      match: match,
      exclude: exclude,
      confirmed:
          kind == 'm3u8' ||
          kind == 'mpd' ||
          kind == 'media' ||
          kind == 'embedded',
    )) {
      var found = match?.firstMatch(url);
      var extracted = found != null && found.groupNames.contains('v')
          ? found.namedGroup('v') ?? url
          : url;
      var uri = Uri.tryParse(extracted);
      if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
        return null;
      }
      // A stream url found inside another url, e.g. in the query of a
      // player page, that the pattern did not single out with a prefix
      // such as `url=`: the player usually plays a signed url made from
      // it, so that one is waited for first.
      var inner =
          kind != 'embedded' &&
          found != null &&
          found.start > 0 &&
          found[0] == extracted;
      return (url: extracted, deferred: inner);
    }
    if (embedded && kind != 'embedded') {
      var inner = embeddedStream(url, exclude: exclude);
      if (inner != null) {
        return (url: inner, deferred: true);
      }
    }
    return null;
  }

  static VideoStreamType typeOf(String url) {
    var path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    if (path.endsWith('.m3u8')) return VideoStreamType.hls;
    if (path.endsWith('.mpd')) return VideoStreamType.dash;
    if (path.endsWith('.mp4')) return VideoStreamType.mp4;
    return VideoStreamType.auto;
  }

  /// The headers of [request] worth replaying for the stream.
  static Map<String, String> replayHeaders(Map<String, String>? request) {
    const names = {'referer', 'origin', 'user-agent', 'cookie'};
    return {
      for (var MapEntry(:key, :value) in (request ?? const {}).entries)
        if (names.contains(key.toLowerCase())) _headerName(key): value,
    };
  }

  /// Referrer policies by the values `<meta name="referrer">` accepts,
  /// legacy ones included.
  static const _referrerPolicies = {
    'no-referrer': 'no-referrer',
    'never': 'no-referrer',
    'no-referrer-when-downgrade': 'no-referrer-when-downgrade',
    'same-origin': 'same-origin',
    'origin': 'origin',
    'strict-origin': 'strict-origin',
    'origin-when-cross-origin': 'origin-when-cross-origin',
    'origin-when-crossorigin': 'origin-when-cross-origin',
    'strict-origin-when-cross-origin': 'strict-origin-when-cross-origin',
    'default': 'strict-origin-when-cross-origin',
    'unsafe-url': 'unsafe-url',
    'always': 'unsafe-url',
  };

  /// The referrer policy [value] sets, a comma-separated list of policies
  /// where the last valid one wins, as browsers read `<meta name="referrer">`
  /// and `Referrer-Policy`. Null if there is none.
  static String? referrerPolicy(String? value) {
    if (value == null) return null;
    return value
        .split(',')
        .map((e) => _referrerPolicies[e.trim().toLowerCase()])
        .lastWhere((e) => e != null, orElse: () => null);
  }

  /// The `Referer` a page at [pageUrl] sends with a request for
  /// [streamUrl] under [policy] (see [referrerPolicy]): none, its origin
  /// or its url. Without a policy, its url: the page may have one in a
  /// `Referrer-Policy` response header, which scripts cannot read, and CDNs
  /// that check the referer check its site.
  static String? refererFor(
    String pageUrl,
    String streamUrl, [
    String? policy,
  ]) {
    var page = Uri.tryParse(pageUrl);
    var pageOrigin = _origin(page);
    if (pageOrigin == null) return null;
    var url = page!.removeFragment().replace(userInfo: '').toString();
    var origin = '$pageOrigin/';
    var stream = Uri.tryParse(streamUrl);
    var sameOrigin = _origin(stream) == pageOrigin;
    var downgrade = page.isScheme('https') && stream?.isScheme('https') != true;
    return switch (referrerPolicy(policy)) {
      'no-referrer' => null,
      'no-referrer-when-downgrade' => downgrade ? null : url,
      'same-origin' => sameOrigin ? url : null,
      'origin' => origin,
      'strict-origin' => downgrade ? null : origin,
      'origin-when-cross-origin' => sameOrigin ? url : origin,
      'strict-origin-when-cross-origin' =>
        sameOrigin ? url : (downgrade ? null : origin),
      _ => url,
    };
  }

  static String? _origin(Uri? uri) =>
      uri != null &&
          (uri.isScheme('http') || uri.isScheme('https')) &&
          uri.host.isNotEmpty
      ? uri.origin
      : null;

  static String _headerName(String name) => name
      .split('-')
      .map(
        (e) =>
            e.isEmpty ? e : e[0].toUpperCase() + e.substring(1).toLowerCase(),
      )
      .join('-');

  static const _handlerName = 'veneraSniff';

  /// Reports the urls of the frame it runs in, and starts its videos
  /// muted. The kind of a url is `frame` (the frame's own), `request`,
  /// `m3u8` (a response that is an HLS playlist) or `media` (the source of
  /// a media element). Each report has the referrer policy of the request:
  /// the frame's `<meta name="referrer">` values, then the one of a `fetch`
  /// call, see [referrerPolicy].
  static const _frameScript = r'''
(function () {
  if (window.__veneraSniff) return;
  window.__veneraSniff = true;
  var native = window.webkit && window.webkit.messageHandlers &&
      window.webkit.messageHandlers.veneraSniff;
  function policy(own) {
    var values = [];
    var metas = document.querySelectorAll('meta[name="referrer" i]');
    for (var i = 0; i < metas.length; i++) values.push(metas[i].content || '');
    if (own) values.push(own);
    return values.join(',');
  }
  function report(url, kind, own) {
    try {
      if (!url || typeof url !== 'string' || url.startsWith('blob:')) return;
      url = new URL(url, location.href).href;
      var bridge = window.flutter_inappwebview;
      if (native) native.postMessage(JSON.stringify([url, location.href, kind || 'request', policy(own)]));
      else if (bridge && bridge.callHandler) bridge.callHandler('veneraSniff', url, location.href, kind || 'request', policy(own));
    } catch (e) {}
  }
  function isPlaylist(text) {
    return typeof text === 'string' && text.trim().startsWith('#EXTM3U');
  }
  function fetchPolicy(options) {
    if (!options) return '';
    return options.referrer === '' ? 'no-referrer' : options.referrerPolicy || '';
  }
  report(location.href, 'frame');
  var fetch = window.fetch;
  if (fetch) {
    window.fetch = function (input, init) {
      var request = typeof input === 'string' ? null : input;
      report(request ? request.url : input, 'request',
          fetchPolicy(init) || fetchPolicy(request));
      return fetch.apply(this, arguments);
    };
  }
  var text = window.Response && Response.prototype.text;
  if (text) {
    Response.prototype.text = function () {
      var response = this;
      return text.call(this).then(function (body) {
        if (isPlaylist(body)) report(response.url, 'm3u8');
        return body;
      });
    };
  }
  var open = XMLHttpRequest.prototype.open;
  XMLHttpRequest.prototype.open = function (method, url) {
    var xhr = this;
    report(String(url));
    xhr.addEventListener('load', function () {
      try {
        if ((xhr.responseType === '' || xhr.responseType === 'text') &&
            isPlaylist(xhr.responseText)) {
          report(xhr.responseURL || String(url), 'm3u8');
        }
      } catch (e) {}
    });
    return open.apply(this, arguments);
  };
  var started = Date.now();
  var timer = setInterval(function () {
    var videos = document.querySelectorAll('video, video source');
    for (var i = 0; i < videos.length; i++) {
      var v = videos[i];
      var src = v.currentSrc || v.src;
      // Some players assign an HTML wrapper to src. Require media evidence
      // for those URLs while allowing extensionless streams used by CDNs.
      var page = native && src && /\.x?html?$/i.test(new URL(src, location.href).pathname);
      if (!page || (v.tagName === 'VIDEO' && v.readyState >= 1)) {
        report(src, 'media');
      }
      if (v.tagName === 'VIDEO' && v.paused) {
        v.muted = true;
        var p = v.play();
        if (p && p.catch) p.catch(function () {});
      }
    }
    if (Date.now() - started > 60000) clearInterval(timer);
  }, 1000);
})();
''';

  /// How long a stream url in the query of a frame waits for the stream the
  /// player in that frame plays, see [sniff].
  static const embeddedDelay = Duration(seconds: 8);

  /// Loads [url] and returns the first stream it requests, see [isStream].
  ///
  /// [headers] and [userAgent] are used to load the page. [script] runs in
  /// the page after it loads, e.g. to click a play button. If [embedded],
  /// a stream url in the query of a request or frame (see [embeddedStream])
  /// is taken if the page plays no other stream within [embeddedDelay]:
  /// players often play a signed url made from it. Throws if no stream
  /// shows up within [timeout]. [nested] identifies player pages to load
  /// before matching streams, including pages reported as plain requests.
  /// A named `v` group in [match] extracts the stream from a wrapper URL.
  static Future<VideoSniffResult> sniff(
    String url, {
    RegExp? match,
    RegExp? exclude,
    Duration timeout = const Duration(seconds: 20),
    Map<String, String> headers = const {},
    Map<String, String> initialCookies = const {},
    String? userAgent,
    String? script,
    bool embedded = false,
    RegExp? nested,
  }) async {
    if (!isSupported) {
      throw const WebSniffingUnsupportedException();
    }
    final operation = VideoSniffOperation<VideoSniffResult>(
      (error, stack) =>
          Log.warning('Video Sniffer', 'Could not close page: $error'),
    );
    InAppWebViewController? controller;
    // What the page loaded, for the log when no stream is found.
    var seen = <String>{};
    // Headers of the requests intercepted natively, by url.
    final intercepted = SniffRequestHeaders();
    Timer? embeddedTimer;
    var nestedPages = <String>{url};
    LinuxVideoSniffSession? linux;
    late Future<void> Function(String) loadPage;

    Future<void> found(
      String streamUrl,
      Map<String, String>? requestHeaders,
      String? frameUrl, [
      String kind = 'request',
      String? policy,
    ]) async {
      if (operation.finished) return;
      if (seen.length < 200) seen.add("$kind $streamUrl");
      if (nested?.hasMatch(streamUrl) ?? false) {
        // Frames already run our script. Plain requests need a browsing
        // context of their own, without interrupting the parent player.
        if (kind == 'frame') {
          nestedPages.add(streamUrl);
        } else if (nestedPages.length < 8 && nestedPages.add(streamUrl)) {
          unawaited(
            loadPage(streamUrl).catchError((Object e) {
              Log.warning('Video Sniffer', 'Nested page failed: $e');
            }),
          );
        }
        return;
      }
      var candidate = streamCandidate(
        streamUrl,
        match: match,
        exclude: exclude,
        kind: kind,
        embedded: embedded,
        nested: nested,
      );
      if (candidate == null) {
        return;
      }
      if (candidate.deferred) {
        // The player page loads the stream with its own url as referer.
        embeddedTimer ??= Timer(
          embeddedDelay,
          () => found(candidate.url, null, streamUrl, 'embedded'),
        );
        return;
      }
      if (App.isLinux && candidate.url != streamUrl) requestHeaders = null;
      streamUrl = candidate.url;
      // Native request headers can preserve an intentionally omitted Referer.
      // With a frame report, derive it from the page and its policy.
      if (App.isAndroid || App.isLinux) {
        requestHeaders = intercepted.resolve(streamUrl, requestHeaders);
      }
      var refererKnown =
          (App.isAndroid || App.isLinux) && requestHeaders != null;
      var replay = replayHeaders(requestHeaders);
      bool has(String name) =>
          replay.keys.any((k) => k.toLowerCase() == name.toLowerCase());
      try {
        if (!has('referer') && !refererKnown) {
          var page = frameUrl ?? (await controller?.getUrl())?.toString();
          var referer = page == null
              ? null
              : refererFor(page, streamUrl, policy);
          if (referer != null) replay['Referer'] = referer;
        }
        if (!has('user-agent')) {
          var ua = userAgent ?? linux?.userAgent ?? await controller?.getUA();
          if (ua != null) replay['User-Agent'] = ua;
        }
        if (!has('cookie')) {
          final String? cookie;
          if (linux case final session?) {
            cookie = await session.cookies(streamUrl);
          } else {
            final cookies = await CookieManager.instance(
              webViewEnvironment: AppWebview.webViewEnvironment,
            ).getCookies(url: WebUri(streamUrl));
            cookie = cookies.map((c) => "${c.name}=${c.value}").join('; ');
          }
          if (cookie != null && cookie.isNotEmpty) replay['Cookie'] = cookie;
        }
      } catch (e) {
        Log.warning("Video Sniffer", "Failed to read the page's headers: $e");
      }
      if (operation.finished) return;
      Log.info("Video Sniffer", "Found $streamUrl in $url");
      operation.found(
        VideoSniffResult(streamUrl, replay, switch (kind) {
          'm3u8' => VideoStreamType.hls,
          'mpd' => VideoStreamType.dash,
          _ => typeOf(streamUrl),
        }, hasObservedReferrer: refererKnown),
      );
    }

    HeadlessInAppWebView createWebview(String pageUrl) => HeadlessInAppWebView(
      webViewEnvironment: AppWebview.webViewEnvironment,
      initialUrlRequest: URLRequest(url: WebUri(pageUrl), headers: headers),
      initialSettings: InAppWebViewSettings(
        userAgent: userAgent,
        useShouldInterceptRequest: true,
        useOnLoadResource: true,
        mediaPlaybackRequiresUserGesture: false,
        allowsInlineMediaPlayback: true,
      ),
      initialUserScripts: UnmodifiableListView([
        UserScript(
          source: _frameScript,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: false,
        ),
      ]),
      onWebViewCreated: (c) {
        if (operation.finished) return;
        controller = c;
        c.addJavaScriptHandler(
          handlerName: _handlerName,
          callback: (args) {
            if (args.isNotEmpty && args[0] is String) {
              found(
                args[0],
                null,
                args.length > 1 ? args[1]?.toString() : null,
                args.length > 2 ? args[2].toString() : 'request',
                args.length > 3 ? args[3]?.toString() : null,
              );
            }
          },
        );
      },
      shouldInterceptRequest: (c, request) async {
        if (operation.finished) return null;
        var requestUrl = request.url.toString();
        intercepted.record(requestUrl, request.headers);
        found(requestUrl, request.headers, null);
        return null;
      },
      onLoadResource: (c, resource) {
        var resourceUrl = resource.url?.toString();
        if (resourceUrl != null) found(resourceUrl, null, null);
      },
      onLoadStop: (c, _) async {
        if (script == null || operation.finished) return;
        try {
          await c.evaluateJavascript(source: script);
        } catch (e) {
          Log.warning("Video Sniffer", "Script failed: $e");
        }
      },
    );

    if (App.isLinux) {
      final session = LinuxVideoSniffSession((
        reported,
        headers,
        frame,
        kind,
        policy,
      ) {
        // A generic response (e.g. text/plain without a file extension)
        // may only become identifiable when JS reads its playlist body.
        // Keep the final request, including an intentionally absent Referer.
        // Script observations lack headers and must not erase a native one.
        if (headers != null) intercepted.record(reported, headers);
        // For a plain JS request, wait for the actual resource so we can
        // replay its headers and use the final URL after any redirect.
        if (kind == 'request' &&
            !(nested?.hasMatch(reported) ?? false) &&
            !(embedded && embeddedStream(reported, exclude: exclude) != null)) {
          return;
        }
        unawaited(found(reported, headers, frame, kind, policy));
      });
      linux = session;
      operation.onClose(session.close);
      loadPage = (pageUrl) => session.open(
        pageUrl,
        frameScript: _frameScript,
        headers: headers,
        userAgent: userAgent,
        script: script,
      );
    } else {
      loadPage = (pageUrl) {
        if (operation.finished) return Future<void>.value();
        final webview = createWebview(pageUrl);
        final starting = webview.run();
        operation.onClose(() async {
          if (!webview.isRunning()) {
            // Some platforms only support disposal after the native view starts.
            try {
              await starting;
            } finally {
              await webview.dispose();
            }
          } else {
            await webview.dispose();
          }
        });
        return starting;
      };
    }
    operation.onClose(() => embeddedTimer?.cancel());
    return operation.run(
      timeout: timeout,
      start: () async {
        if (linux case final session?) {
          await session.setCookies(url, initialCookies);
        } else {
          await AppWebview.prepareEnvironment();
          if (operation.finished) return;
          if (initialCookies.isNotEmpty) {
            final manager = CookieManager.instance(
              webViewEnvironment: AppWebview.webViewEnvironment,
            );
            for (final entry in initialCookies.entries) {
              if (operation.finished) return;
              await manager.setCookie(
                url: WebUri(url),
                name: entry.key,
                value: entry.value,
                path: '/',
              );
            }
          }
        }
        if (!operation.finished) await loadPage(url);
      },
      timeoutError: () {
        Log.warning(
          "Video Sniffer",
          "No video found in $url. Loaded:\n${seen.join('\n')}",
        );
        return "No video found in $url";
      },
    );
  }
}
