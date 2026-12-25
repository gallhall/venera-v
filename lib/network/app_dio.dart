import 'dart:async';
import 'dart:convert';
import 'dart:ui' show AppLifecycleState;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:rhttp/rhttp.dart' as rhttp;
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/cache.dart';
import 'package:venera/network/proxy.dart';

import '../foundation/app.dart';
import 'cloudflare.dart';
import 'cookie_jar.dart';

export 'package:dio/dio.dart';

class MyLogInterceptor implements Interceptor {
  static const _sensitive = {
    'authorization', 'proxy-authorization', 'cookie', 'set-cookie',
    'x-mk-ctok', 'api-key', 'x-api-key', 'signature', 'nonce', 'token',
  };

  // Source URLs (including their paths), headers and bodies can all carry
  // search text, comments or account data. Keep only transport diagnostics.
  bool _source(RequestOptions options) => options.extra['sourceRequest'] == true;

  bool _private(RequestOptions options) =>
      options.extra['maskDataInLog'] == true ||
      options.uri.path.endsWith('/auth/sign-in');

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (err.type == DioExceptionType.cancel) {
      if (!_source(err.requestOptions) && !_private(err.requestOptions)) {
        Log.info(
          "Network",
          "Cancelled ${err.requestOptions.method} ${err.requestOptions.path}"
              "${err.error == null ? '' : ' (${err.error})'}",
        );
      }
      handler.next(err);
      return;
    }
    if (_source(err.requestOptions) || _private(err.requestOptions)) {
      Log.error("Network", "Request failed (${err.type.name}, HTTP ${err.response?.statusCode})");
    } else {
      Log.error("Network",
        "${err.requestOptions.method} ${err.requestOptions.path}\n$err\n${err.response?.data.toString()}");
    }
    switch (err.type) {
      case DioExceptionType.badResponse:
        var statusCode = err.response?.statusCode;
        if (statusCode != null) {
          err = err.copyWith(
              message: "Invalid Status Code: $statusCode. "
                  "${_getStatusCodeInfo(statusCode)}");
        }
      case DioExceptionType.connectionTimeout:
        err = err.copyWith(message: "Connection Timeout");
      case DioExceptionType.receiveTimeout:
        err = err.copyWith(
            message: "Receive Timeout: "
                "This indicates that the server is too busy to respond");
      case DioExceptionType.unknown:
        if (err.toString().contains("Connection terminated during handshake")) {
          err = err.copyWith(
              message: "Connection terminated during handshake: "
                  "This may be caused by the firewall blocking the connection "
                  "or your requests are too frequent.");
        } else if (err.toString().contains("Connection reset by peer")) {
          err = err.copyWith(
              message: "Connection reset by peer: "
                  "The error is unrelated to app, please check your network.");
        }
      default:
        {}
    }
    handler.next(err);
  }

  static const errorMessages = <int, String>{
    400: "The Request is invalid.",
    401: "The Request is unauthorized.",
    403: "No permission to access the resource. Check your account or network.",
    404: "Not found.",
    429: "Too many requests. Please try again later.",
  };

  String _getStatusCodeInfo(int? statusCode) {
    if (statusCode != null && statusCode >= 500) {
      return "This is server-side error, please try again later. "
          "Do not report this issue.";
    } else {
      return errorMessages[statusCode] ?? "";
    }
  }

  @override
  void onResponse(
      Response<dynamic> response, ResponseInterceptorHandler handler) {
    if (_source(response.requestOptions)) {
      Log.info("Network", "Source response HTTP ${response.statusCode}");
      return handler.next(response);
    }
    var headers = response.headers.map.map((key, value) => MapEntry(
        key.toLowerCase(), value.length == 1 ? value.first : value.toString()));
    headers.removeWhere((key, _) => _sensitive.contains(key));
    String content;
    if (_private(response.requestOptions)) {
      content = '****** DATA_PROTECTED ******';
    } else if (response.data is List<int>) {
      try {
        content = utf8.decode(response.data, allowMalformed: false);
      } catch (e) {
        content = "<Bytes>\nlength:${response.data.length}";
      }
    } else {
      content = response.data.toString();
    }
    Log.addLog(
        (response.statusCode != null && response.statusCode! < 400)
            ? LogLevel.info
            : LogLevel.error,
        "Network",
        "Response ${response.realUri.toString()} ${response.statusCode}\n"
            "headers:\n$headers\n$content");
    handler.next(response);
  }

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.connectTimeout = options.extra['connectTimeout'] as Duration? ??
        const Duration(seconds: 15);
    if (_source(options)) {
      Log.info("Network", "Source request");
      return handler.next(options);
    }
    const String headerMask = "********";
    const String dataMask = "****** DATA_PROTECTED ******";
    final extra = options.extra['maskHeadersInLog'];
    final masked = {
      ..._sensitive,
      if (extra is Iterable) ...extra.map((key) => key.toString().toLowerCase()),
      if (extra is String) extra.toLowerCase(),
    };
    final headers = options.headers.map((key, value) =>
        MapEntry(key, masked.contains(key.toLowerCase()) ? headerMask : value));
    Log.info(
      "Network",
      "${options.method} ${options.uri}\nheaders:\n$headers\n"
      "data:\n${_private(options) ? dataMask : options.data}",
    );
    handler.next(options);
  }
}

class AppDio with DioMixin {
  AppDio([BaseOptions? options]) {
    this.options = options ?? BaseOptions();
    httpClientAdapter = RHttpAdapter();
    if (App.isInitialized) {
      interceptors.add(CookieManagerSql(SingleInstanceCookieJar.instance!));
      interceptors.add(NetworkCacheManager());
      interceptors.add(CloudflareInterceptor());
      interceptors.add(MyLogInterceptor());
    }
  }

  static final Map<String, bool> _requests = {};

  /// The url to retry [path] at after [error], or null.
  ///
  /// On some networks in China, cdn.jsdelivr.net resets the connections of
  /// some files (the sources of venera-v, not those of venera) while
  /// gcore.jsdelivr.net, which serves the same files, does not. Only GET
  /// requests that got no response at all are retried.
  static String? jsDelivrFallback(
      String path, String? method, DioException error) {
    if (error.response != null || error.type == DioExceptionType.cancel) {
      return null;
    }
    if ((method ?? "GET").toUpperCase() != "GET") {
      return null;
    }
    var uri = Uri.tryParse(path);
    if (uri == null || uri.host != "cdn.jsdelivr.net") {
      return null;
    }
    return uri.replace(host: "gcore.jsdelivr.net").toString();
  }

  @override
  Future<Response<T>> request<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Options? options,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
  }) async {
    if (options?.headers?['prevent-parallel'] == 'true') {
      while (_requests.containsKey(path)) {
        await Future.delayed(const Duration(milliseconds: 20));
      }
      _requests[path] = true;
      options!.headers!.remove('prevent-parallel');
    }
    try {
      return await super.request<T>(
        path,
        data: data,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
        options: options,
        onSendProgress: onSendProgress,
        onReceiveProgress: onReceiveProgress,
      );
    } on DioException catch (e) {
      if (e is CloudflareException &&
          options?.extra?['cloudflareRenewed'] != true &&
          await renewCloudflare(e.url)) {
        Log.info("Network", "Retrying with the renewed clearance");
        return await super.request<T>(
          path,
          data: data,
          queryParameters: queryParameters,
          cancelToken: cancelToken,
          options: (options ?? Options()).copyWith(
            extra: {...?options?.extra, 'cloudflareRenewed': true},
          ),
          onSendProgress: onSendProgress,
          onReceiveProgress: onReceiveProgress,
        );
      }
      var method = options?.method ?? this.options.method;
      var fallback = jsDelivrFallback(path, method, e);
      if (fallback == null) rethrow;
      Log.info("Network", "Retrying on the fallback CDN");
      return await super.request<T>(
        fallback,
        data: data,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
        options: options,
        onSendProgress: onSendProgress,
        onReceiveProgress: onReceiveProgress,
      );
    } finally {
      if (_requests.containsKey(path)) {
        _requests.remove(path);
      }
    }
  }
}

class _PooledRhttpClient {
  _PooledRhttpClient(this.key, this.isHttp3, this.future);

  final String key;
  final bool isHttp3;
  final Future<rhttp.RhttpClient> future;
  int _users = 0;
  bool _retired = false;
  bool _disposed = false;

  void retain() => _users++;

  void release() {
    if (_users > 0) {
      _users--;
    }
    _disposeIfIdle();
  }

  void dispose() {
    _retired = true;
    _disposeIfIdle();
  }

  void _disposeIfIdle() {
    if (_retired && _users == 0 && !_disposed) {
      _disposed = true;
      unawaited(future.then((c) => c.dispose(), onError: (Object _) {}));
    }
  }
}

class RHttpAdapter implements HttpClientAdapter {
  /// A client that keeps its connections open between requests. Without
  /// one, the shared pool reuses a matching [rhttp.RhttpClient] instead of
  /// rebuilding a Rust client + TLS root store per request.
  final rhttp.RhttpClient? client;

  /// Optional response deadline used by the dedicated Bangumi transport.
  final Duration? receiveTimeout;
  final bool requireValidCertificate;
  final rhttp.HttpVersionPref httpVersionPref;

  /// How long a response may take to begin where there is no
  /// [receiveTimeout].
  static const responseStartTimeout = Duration(seconds: 60);

  /// The same for a request with a body, which is sent first.
  static const uploadTimeout = Duration(minutes: 10);

  static const _maxPoolSize = 8;
  static final _pool = <String, _PooledRhttpClient>{};

  @visibleForTesting
  static int get pooledClientCount => _pool.length;

  @visibleForTesting
  static Future<rhttp.RhttpClient> Function(rhttp.ClientSettings)?
      clientFactoryOverride;

  static Future<rhttp.RhttpClient> _createClient(rhttp.ClientSettings settings) {
    final override = clientFactoryOverride;
    if (override != null) {
      return override(settings);
    }
    return rhttp.RhttpClient.create(settings: settings);
  }

  /// Retires pooled clients so idle ones dispose immediately and in-flight
  /// requests dispose as soon as their response finishes.
  static void disposePooledClients({bool http3Only = false}) {
    final keys = _pool.keys.toList();
    for (final key in keys) {
      final slot = _pool[key];
      if (slot == null) continue;
      if (!http3Only || slot.isHttp3) {
        _pool.remove(key);
        slot.dispose();
      }
    }
  }

  /// Releases idle pooled clients (and any HTTP/3 UDP sockets) when iOS moves
  /// to inactive/background; foreground requests rebuild them lazily.
  static void handleAppLifecycleState(AppLifecycleState state, {bool? isIOS}) {
    if (!(isIOS ?? App.isIOS)) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      disposePooledClients();
    }
  }

  RHttpAdapter({
    this.client,
    this.receiveTimeout,
    this.requireValidCertificate = false,
    this.httpVersionPref = rhttp.HttpVersionPref.all,
  });

  /// An adapter with a client of its own, for many requests in a row such
  /// as a download. Dispose the client when done.
  static Future<RHttpAdapter> persistent() async {
    var client = await rhttp.RhttpClient.create(
      settings: await RHttpAdapter().settings,
    );
    return RHttpAdapter(client: client);
  }

  Future<rhttp.ClientSettings> get settings => settingsFor(null);

  Future<rhttp.ClientSettings> settingsFor(
    Duration? connectTimeout, {
    bool followRedirects = true,
    String? host,
  }) async {
    var proxy = await getProxy(host: host);
    return _buildSettings(
      proxy: proxy,
      connectTimeout: connectTimeout,
      followRedirects: followRedirects,
      httpVersionPref: httpVersionPref,
    );
  }

  rhttp.ClientSettings _buildSettings({
    required String? proxy,
    required Duration? connectTimeout,
    required bool followRedirects,
    required rhttp.HttpVersionPref httpVersionPref,
  }) {
    return rhttp.ClientSettings(
      httpVersionPref: httpVersionPref,
      proxySettings: proxy == null
          ? const rhttp.ProxySettings.noProxy()
          : rhttp.ProxySettings.proxy(proxy),
      redirectSettings: followRedirects
          ? const rhttp.RedirectSettings.limited(5)
          : const rhttp.RedirectSettings.none(),
      timeoutSettings: rhttp.TimeoutSettings(
        connectTimeout: connectTimeout ?? const Duration(seconds: 15),
        keepAliveTimeout: Duration(seconds: 60),
        keepAlivePing: Duration(seconds: 30),
      ),
      throwOnStatusCode: false,
      dnsSettings: rhttp.DnsSettings.static(overrides: _getOverrides()),
      tlsSettings: rhttp.TlsSettings(
        sni: appdata.settings['sni'] != false,
        verifyCertificates: requireValidCertificate ||
            appdata.settings['ignoreBadCertificate'] != true,
      ),
    );
  }

  static String _settingsKey({
    required String? proxy,
    required Duration? connectTimeout,
    required bool followRedirects,
    required bool sni,
    required bool verifyCertificates,
    required Map<String, List<String>> overrides,
    required rhttp.HttpVersionPref httpVersionPref,
  }) {
    final sortedOverrides = <String, List<String>>{
      for (final k in overrides.keys.toList()..sort()) k: overrides[k]!,
    };
    return jsonEncode([
      proxy,
      (connectTimeout ?? const Duration(seconds: 15)).inMilliseconds,
      followRedirects,
      sni,
      verifyCertificates,
      sortedOverrides,
      httpVersionPref.name,
    ]);
  }

  static _PooledRhttpClient _acquireSlot(
    String key,
    bool isHttp3,
    rhttp.ClientSettings Function() buildSettings,
  ) {
    var slot = _pool.remove(key);
    if (slot == null) {
      while (_pool.length >= _maxPoolSize) {
        _pool.remove(_pool.keys.first)?.dispose();
      }
      slot = _PooledRhttpClient(key, isHttp3, _createClient(buildSettings()));
    }
    _pool[key] = slot;
    slot.retain();
    return slot;
  }

  Future<_PooledRhttpClient> _borrowPooledClient({
    required Duration? connectTimeout,
    required bool followRedirects,
    required String? host,
    required rhttp.HttpVersionPref pref,
  }) async {
    var settings = await settingsFor(
      connectTimeout,
      followRedirects: followRedirects,
      host: host,
    );
    if (settings.httpVersionPref != pref) {
      settings = settings.copyWith(httpVersionPref: pref);
    }
    final proxy = switch (settings.proxySettings) {
      rhttp.StaticProxy(:final url) => url,
      _ => null,
    };
    final effectiveFollowRedirects =
        settings.redirectSettings != const rhttp.RedirectSettings.none();
    final effectiveTimeout = settings.timeoutSettings?.connectTimeout;
    final sni = settings.tlsSettings?.sni ?? true;
    final verifyCertificates = settings.tlsSettings?.verifyCertificates ?? true;
    final overrides = _getOverrides();
    final key =
        '${runtimeType}_${_settingsKey(proxy: proxy, connectTimeout: effectiveTimeout, followRedirects: effectiveFollowRedirects, sni: sni, verifyCertificates: verifyCertificates, overrides: overrides, httpVersionPref: settings.httpVersionPref)}';
    return _acquireSlot(
      key,
      settings.httpVersionPref == rhttp.HttpVersionPref.http3,
      () => settings,
    );
  }

  static Map<String, List<String>> _getOverrides() {
    if (!appdata.settings['enableDnsOverrides'] == true) {
      return {};
    }
    var config = appdata.settings["dnsOverrides"];
    var result = <String, List<String>>{};
    if (config is Map) {
      for (var entry in config.entries) {
        if (entry.key is String && entry.value is String) {
          result[entry.key] = [entry.value];
        }
      }
    }
    return result;
  }

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.headers['User-Agent'] == null &&
        options.headers['user-agent'] == null) {
      options.headers['User-Agent'] = "venera/v${App.version}";
    }

    var method = rhttp.HttpMethod(options.method);
    var url = options.uri.toString();
    var body =
        requestStream == null ? null : rhttp.HttpBody.stream(requestStream);
    var requestHeaders = rhttp.HttpHeaders.rawMap(
      Map.fromEntries(
        options.headers.entries.map(
          (e) => MapEntry(e.key, e.value.toString().trim()),
        ),
      ),
    );
    final receive = receiveTimeout ?? options.receiveTimeout;
    final send = requestStream == null ? null : options.sendTimeout;
    final token = receive == null || receive == Duration.zero
        ? null
        : rhttp.CancelToken();
    if (token != null) {
      unawaited(cancelFuture?.then((_) => token.cancel()));
    }
    // Without a deadline of its own a request still gets one for its
    // response to begin: a server that takes the connection and then says
    // nothing kept it waiting for good. Its body is read as before.
    final headersToken = token ?? rhttp.CancelToken();
    var headersReceived = false;
    if (token == null) {
      unawaited(cancelFuture?.then((_) {
        if (!headersReceived) {
          return headersToken.cancel();
        }
      }));
    }
    // A persistent client's proxy is fixed at creation. Use a pooled direct
    // client for bypassed hosts, preserving TLS (including ECH), DNS and timeouts.
    _PooledRhttpClient? pooledSlot;
    var released = false;
    void releaseSlot() {
      if (!released) {
        released = true;
        pooledSlot?.release();
      }
    }

    final useExplicitClient =
        client != null && !bypassesSystemProxy(options.uri.host);
    final rhttp.RhttpClient activeClient;
    if (useExplicitClient) {
      activeClient = client!;
    } else if (client != null) {
      // Bypassed host on a persistent client: borrow a direct pooled client
      // with noProxy rather than creating a fresh Rust client per request.
      final s = client!.settings;
      final bypassKey = jsonEncode([
        'bypass',
        identityHashCode(client),
        s.httpVersionPref.name,
      ]);
      final slot = _acquireSlot(
        bypassKey,
        s.httpVersionPref == rhttp.HttpVersionPref.http3,
        () => s.copyWith(proxySettings: const rhttp.ProxySettings.noProxy()),
      );
      pooledSlot = slot;
      try {
        activeClient = await slot.future;
      } catch (_) {
        if (identical(_pool[bypassKey], slot)) {
          _pool.remove(bypassKey);
        }
        slot.dispose();
        releaseSlot();
        rethrow;
      }
    } else {
      final pref =
          options.extra['httpVersionPref'] as rhttp.HttpVersionPref? ??
              httpVersionPref;
      final slot = await _borrowPooledClient(
        connectTimeout: options.extra['connectTimeout'] as Duration?,
        followRedirects: options.followRedirects,
        host: options.uri.host,
        pref: pref,
      );
      pooledSlot = slot;
      try {
        activeClient = await slot.future;
      } catch (_) {
        if (identical(_pool[slot.key], slot)) {
          _pool.remove(slot.key);
        }
        slot.dispose();
        releaseSlot();
        rethrow;
      }
    }

    // rhttp only exposes a total timeout on the shared client. Keep Dio's
    // deadlines per request and cancel the underlying request on expiry.
    final expired = Completer<rhttp.HttpResponse>();
    Timer? timer;
    void armTimeout(Duration after, {bool sending = false}) {
      timer?.cancel();
      if (after == Duration.zero) return;
      timer = Timer(after, () {
        expired.completeError(sending
            ? DioException.sendTimeout(timeout: after, requestOptions: options)
            : DioException.receiveTimeout(timeout: after, requestOptions: options));
        unawaited(headersToken.cancel());
      });
    }

    var uploading = false;
    if (send != null && send > Duration.zero) {
      uploading = true;
      armTimeout(send, sending: true);
    } else {
      armTimeout(receive ??
          (requestStream == null ? responseStartTimeout : uploadTimeout));
    }
    final rhttp.HttpResponse res;
    try {
      final pending = activeClient.request(
        method: method,
        url: url,
        expectBody: rhttp.HttpExpectBody.stream,
        body: body,
        headers: requestHeaders,
        cancelToken: headersToken,
        onSendProgress: uploading
            ? (sent, total) {
                if (uploading && sent == total) {
                  uploading = false;
                  armTimeout(receive ?? responseStartTimeout);
                }
              }
            : null,
      );
      res = await Future.any([pending, expired.future]);
      headersReceived = true;
      if (res is! rhttp.HttpStreamResponse) {
        throw Exception("Invalid response type: ${res.runtimeType}");
      }
    } catch (_) {
      releaseSlot();
      rethrow;
    } finally {
      uploading = false;
      timer?.cancel();
    }

    var headers = <String, List<String>>{};
    for (var entry in res.headers) {
      var key = entry.$1.toLowerCase();
      headers[key] ??= [];
      headers[key]!.add(entry.$2);
    }
    final received = _endedByItsReader(
      res.body,
      token,
      onDone: releaseSlot,
    );
    final response = ResponseBody(
      token == null
          ? received
          : received.timeout(receive!, onTimeout: (sink) {
              unawaited(token.cancel());
              sink.addError(DioException.receiveTimeout(
                timeout: receive,
                requestOptions: options,
              ));
              sink.close();
            }),
      res.statusCode,
      statusMessage: _getStatusMessage(res.statusCode),
      isRedirect: false,
      headers: headers,
      onClose: releaseSlot,
    );
    response.extra['remoteIp'] = res.remoteIp;
    return response;
  }

  /// [body], for a reader that may stop listening before it ends.
  ///
  /// A request that is cancelled (by its token, or by its client being
  /// disposed) ends its body with an error. The stream rhttp hands out keeps
  /// waiting for one more event after its listener is gone, so an error
  /// arriving then has no one to go to and is reported as uncaught, as
  /// happened on every paused download. Here the listener stays for that one
  /// event: an error is dropped, more data ends the stream for good.
  static Stream<Uint8List> _endedByItsReader(
    Stream<Uint8List> body,
    rhttp.CancelToken? token, {
    void Function()? onDone,
  }) {
    late final StreamSubscription<Uint8List> source;
    final controller = StreamController<Uint8List>(sync: true);
    controller.onListen = () {
      source = body.listen(
        controller.add,
        onError: (Object error, StackTrace stackTrace) {
          controller.addError(error, stackTrace);
          onDone?.call();
        },
        onDone: () {
          controller.close();
          onDone?.call();
        },
      );
    };
    controller.onCancel = () {
      if (token != null) {
        unawaited(token.cancel());
      }
      source.onData((_) => unawaited(source.cancel()));
      source.onError((Object _) {});
      source.onDone(() {});
      onDone?.call();
    };
    return controller.stream;
  }

  static String _getStatusMessage(int statusCode) {
    return switch (statusCode) {
      200 => "OK",
      201 => "Created",
      202 => "Accepted",
      204 => "No Content",
      206 => "Partial Content",
      301 => "Moved Permanently",
      302 => "Found",
      400 => "Invalid Status Code 400: The Request is invalid.",
      401 => "Invalid Status Code 401: The Request is unauthorized.",
      403 =>
        "Invalid Status Code 403: No permission to access the resource. Check your account or network.",
      404 => "Invalid Status Code 404: Not found.",
      429 =>
        "Invalid Status Code 429: Too many requests. Please try again later.",
      _ => "Invalid Status Code $statusCode",
    };
  }
}
