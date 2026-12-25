import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:rhttp/rhttp.dart' as rhttp;
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/log.dart';

import 'app_dio.dart';
import 'bangumi_ech.dart';
import 'network_error.dart';

export 'bangumi_ech.dart';

void _echLog(String message) => Log.info('Network', '[ECH] $message');

/// Unified retry attempt and total-deadline budget shared across ECH,
/// plain, and fallback requests so retries never multiply across layers.
class _AttemptBudget {
  _AttemptBudget({
    required this.maxAttempts,
    required this.deadline,
    required this.now,
  });

  final int maxAttempts;
  final DateTime deadline;
  final DateTime Function() now;
  int attempts = 0;

  static const _minAttemptWindow = Duration(milliseconds: 50);

  Duration remaining() {
    final diff = deadline.difference(now());
    return diff.isNegative ? Duration.zero : diff;
  }

  bool get hasBudget => attempts < maxAttempts && remaining() >= _minAttemptWindow;

  bool get canRetry => attempts < maxAttempts && remaining() >= _minAttemptWindow;

  int nextAttempt() => ++attempts;

  Duration capTimeout(Duration configured) {
    final left = remaining();
    if (left <= Duration.zero) return Duration.zero;
    return configured < left ? configured : left;
  }

  /// Caps [delay] to leave at least [_minAttemptWindow] for the next attempt.
  /// Returns `null` when remaining time is insufficient for another attempt.
  Duration? delayWithinBudget(Duration delay) {
    final left = remaining();
    if (left < _minAttemptWindow) return null;
    final maxWait = left - _minAttemptWindow;
    if (delay > maxWait) return null;
    return delay;
  }
}

/// Classifies a transport error into ECH handshake failure, ordinary
/// connection failure, receive timeout, or other non-retryable error.
@visibleForTesting
BangumiFailureKind classifyBangumiFailure(
  Object error, {
  bool beforeSend = false,
}) {
  if (error is rhttp.RhttpEchRejectedException ||
      error is rhttp.RhttpInvalidCertificateException ||
      (error is DioException && error.type == DioExceptionType.badCertificate)) {
    return BangumiFailureKind.echHandshake;
  }
  if (error is DioException && error.type == DioExceptionType.receiveTimeout) {
    return BangumiFailureKind.receiveTimeout;
  }
  if (error is rhttp.RhttpTimeoutException) {
    return BangumiFailureKind.receiveTimeout;
  }
  if (beforeSend ||
      error is rhttp.RhttpConnectionException ||
      (error is DioException &&
          (error.type == DioExceptionType.connectionTimeout ||
              error.type == DioExceptionType.connectionError))) {
    return BangumiFailureKind.connection;
  }
  if (error is rhttp.RhttpUnknownException) {
    final msg = error.message;
    if (RegExp(r'\b(?:ech|handshake|tls|ssl|alert)\b', caseSensitive: false)
        .hasMatch(msg)) {
      return BangumiFailureKind.echHandshake;
    }
    if (RegExp(r'connection|reset|eof', caseSensitive: false).hasMatch(msg)) {
      return BangumiFailureKind.connection;
    }
    if (RegExp(r'timed out|timeout', caseSensitive: false).hasMatch(msg)) {
      return BangumiFailureKind.receiveTimeout;
    }
  }
  return BangumiFailureKind.other;
}

bool _isRetryableKind(BangumiFailureKind kind) =>
    kind != BangumiFailureKind.other;

bool _allowsEchBackoff(BangumiFailureKind kind) =>
    kind == BangumiFailureKind.echHandshake ||
    kind == BangumiFailureKind.connection;

Future<T> _raceCancel<T>(
  Future<T> future,
  Future<void>? cancelFuture,
  RequestOptions options,
) {
  if (cancelFuture == null) return future;
  final completer = Completer<T>();
  future.then(
    (value) {
      if (!completer.isCompleted) completer.complete(value);
    },
    onError: (Object error, StackTrace stack) {
      if (!completer.isCompleted) completer.completeError(error, stack);
    },
  );
  cancelFuture.then((_) {
    if (!completer.isCompleted) {
      completer.completeError(
        DioException.requestCancelled(
          requestOptions: options,
          reason: 'Cancelled',
        ),
      );
    }
  });
  return completer.future;
}

/// Shared across API objects and thumbnail downloaders, including the backoff.
class BangumiNetwork {
  static const defaultConnectTimeout = Duration(seconds: 8);
  static const defaultReceiveTimeout = Duration(seconds: 8);
  static const defaultTotalTimeout = Duration(seconds: 26);
  static const maxAttempts = 3;

  static final backoff = EchBackoff();
  static final hosts = EchHosts(
    read: () => appdata.implicitData['echLearnedHosts'],
    write: (data) {
      appdata.implicitData['echLearnedHosts'] = data;
      appdata.writeImplicitData();
    },
  );
  static final provider = EchConfigProvider(
    fetchWire: (uri) async {
      final dio = AppDio();
      dio.httpClientAdapter = RHttpAdapter(
        receiveTimeout: const Duration(seconds: 4),
      );
      try {
        return (await dio.get<List<int>>(
              uri.toString(),
              options: Options(
                responseType: ResponseType.bytes,
                headers: {
                  'Accept': 'application/dns-message',
                  'cache-time': 'no',
                },
                extra: {'connectTimeout': const Duration(seconds: 4)},
              ),
            )).data ??
            <int>[];
      } finally {
        dio.close();
      }
    },
    readPersisted: () => appdata.implicitData['bangumiEchConfigs'],
    writePersisted: (data) {
      appdata.implicitData['bangumiEchConfigs'] = data;
      appdata.writeImplicitData();
    },
    isTransportError: (error) =>
        error is TimeoutException ||
        (error is DioException &&
            error.response == null &&
            error.error is! FormatException &&
            error.type != DioExceptionType.cancel),
    fetchJson: (uri) async {
      final dio = AppDio(); // Never recurse into the ECH adapter for DoH.
      dio.httpClientAdapter = RHttpAdapter(
        receiveTimeout: const Duration(seconds: 4),
      );
      try {
        return (await dio.get<Object?>(
          uri.toString(),
          options: Options(
            headers: {
              'Accept': 'application/dns-json, application/json',
              'cache-time': 'no',
            },
            receiveTimeout: const Duration(seconds: 4),
            extra: {'connectTimeout': const Duration(seconds: 4)},
          ),
        )).data;
      } finally {
        dio.close();
      }
    },
    log: _echLog,
  );
  static final _clients = <String, _EchClient>{};
  static String? _configuration;

  static void _syncConfiguration() {
    final configuration = jsonEncode([
      appdata.settings['bangumiEchMode'],
      appdata.settings['bangumiEchDohUrl'],
      appdata.settings['bangumiEchConfig'],
    ]);
    if (configuration == _configuration) return;
    _configuration = configuration;
    for (final slot in _clients.values) {
      slot.dispose();
    }
    _clients.clear();
    backoff.clear();
  }

  static Dio dio([BaseOptions? options]) {
    final dio = AppDio(options);
    dio.httpClientAdapter = BangumiAdapter();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          // Apply uniform timeouts whether ECH is enabled or disabled, while
          // honoring explicit caller overrides (e.g. torrent downloads).
          final connect =
              options.extra['connectTimeout'] as Duration? ??
              options.connectTimeout ??
              defaultConnectTimeout;
          final receive = options.receiveTimeout ?? defaultReceiveTimeout;
          options.connectTimeout = connect;
          options.receiveTimeout = receive;
          options.extra['connectTimeout'] = connect;
          handler.next(options);
        },
      ),
    );
    return dio;
  }

  static final limiter = EchHostLimiter();
  static final logThrottle = EchLogThrottle();

  static Future<_EchClient> _client(
    String host,
    Uint8List bytes,
    List<String> addresses, {
    _EchClient? failed,
  }) async {
    final base = await RHttpAdapter().settingsFor(defaultConnectTimeout);
    final tls = base.tlsSettings!;
    final proxy = base.proxySettings;
    final overrides = _userOverrides();
    final ips = bangumiAddresses(addresses, override: overrides[host]);
    final key = jsonEncode([
      base64Encode(bytes),
      proxy is rhttp.StaticProxy ? proxy.url : null,
      overrides,
      ips,
      tls.verifyCertificates,
    ]);
    var slot = _clients[host];
    if (slot == null || slot.key != key || identical(slot, failed)) {
      final ordered = failed == null || failed.key != key
          ? ips
          : rotateEchAddresses(failed.addresses, 1);
      slot?.dispose();
      final future = rhttp.RhttpClient.create(
        settings: base.copyWith(
          redirectSettings: const rhttp.RedirectSettings.none(),
          dnsSettings: rhttp.DnsSettings.static(
            overrides: {...overrides, host: ordered},
          ),
          timeoutSettings: base.timeoutSettings!.copyWith(
            connectTimeout: defaultConnectTimeout,
            timeout: defaultTotalTimeout,
          ),
          tlsSettings: rhttp.TlsSettings(
            verifyCertificates: tls.verifyCertificates,
            sni: true,
            echConfigList: bytes,
          ),
        ),
      );
      slot = _EchClient(key, ordered, future);
      _clients[host] = slot;
    }
    // Borrow before yielding to the caller: another request may replace the
    // pool entry while this request is awaiting its client creation.
    slot.retain();
    return slot;
  }

  static Map<String, List<String>> _userOverrides() {
    if (appdata.settings['enableDnsOverrides'] != true) return {};
    final config = appdata.settings['dnsOverrides'];
    if (config is! Map) return {};
    return {
      for (final entry in config.entries)
        if (entry.key is String &&
            entry.value is String &&
            (entry.value as String).trim().isNotEmpty)
          (entry.key as String).toLowerCase(): [(entry.value as String).trim()],
    };
  }

  static void _discard(String host) => _clients.remove(host)?.dispose();

  static void _outcome(
    String host,
    List<String> addresses,
    int attempt,
    bool ech, {
    ResponseBody? response,
    Object? error,
  }) {
    if (!logThrottle.allows(
      host,
      failure: error != null || (response?.statusCode ?? 0) >= 400,
    )) {
      return;
    }
    final ip = response?.extra['remoteIp'];
    // reqwest exposes the connected peer on responses only. On failure show
    // the ordered candidates rather than claiming the first one was used.
    final peer =
        ip ??
        (addresses.isEmpty
            ? 'system DNS'
            : 'candidates=${addresses.join(',')}');
    _echLog(
      '$host $peer ${ech ? "ECH" : "plain"} attempt $attempt '
      '${error == null ? "ok ${response!.statusCode}" : "failed $error"}',
    );
  }
}

class _EchClient {
  _EchClient(this.key, this.addresses, this.future);
  final String key;
  final List<String> addresses;
  final Future<rhttp.RhttpClient> future;
  int _users = 0;
  bool _retired = false;
  bool _disposed = false;
  void retain() => _users++;
  void release() {
    _users--;
    _disposeIfIdle();
  }

  void dispose() {
    _retired = true;
    _disposeIfIdle();
  }

  void _disposeIfIdle() {
    if (_retired && _users == 0 && !_disposed) {
      _disposed = true;
      unawaited(
        future.then((client) => client.dispose(), onError: (Object _) {}),
      );
    }
  }
}

ResponseBody _releaseAfterBody(
  ResponseBody response,
  void Function() release, {
  void Function(Object error)? onError,
}) {
  var released = false;
  void done() {
    if (!released) {
      released = true;
      release();
    }
  }

  Stream<Uint8List> stream() async* {
    try {
      yield* response.stream;
    } catch (e) {
      onError?.call(e);
      rethrow;
    } finally {
      done();
    }
  }

  return ResponseBody(
    stream(),
    response.statusCode,
    statusMessage: response.statusMessage,
    headers: response.headers,
    isRedirect: response.isRedirect,
    redirects: response.redirects,
    onClose: () {
      try {
        // Preserve the wrapped adapter's close hook.
        // ignore: invalid_use_of_internal_member
        response.close();
      } finally {
        done();
      }
    },
  )..extra.addAll(response.extra);
}

class BangumiAdapter implements HttpClientAdapter {
  BangumiAdapter({
    @visibleForTesting HttpClientAdapter? plainAdapter,
    @visibleForTesting
    Future<ResponseBody> Function(
      RequestOptions options,
      Stream<Uint8List>? body,
      Future<void>? cancelFuture,
      List<String> addresses,
    )? echFetcher,
    @visibleForTesting
    Future<Uint8List?> Function(String host)? echConfigLoader,
    @visibleForTesting
    Future<List<String>> Function(String host)? echAddressLoader,
    @visibleForTesting
    Future<bool> Function(Duration duration, Future<void>? cancelFuture)? wait,
    @visibleForTesting Duration Function(int retryIndex)? retryDelay,
    @visibleForTesting EchBackoff? backoff,
    @visibleForTesting EchHostLimiter? limiter,
    @visibleForTesting EchHosts? hosts,
    @visibleForTesting String Function()? echMode,
    @visibleForTesting Duration? defaultTotalTimeoutOverride,
    @visibleForTesting DateTime Function()? now,
  }) : _normal = plainAdapter ?? RHttpAdapter(),
       _echFetcher = echFetcher,
       _echConfigLoader = echConfigLoader,
       _echAddressLoader = echAddressLoader,
       _wait = wait ?? waitCancellable,
       _retryDelay = retryDelay ?? bangumiRetryDelay,
       _backoff = backoff ?? BangumiNetwork.backoff,
       _limiter = limiter ?? BangumiNetwork.limiter,
       _hosts = hosts ?? BangumiNetwork.hosts,
       _echMode = echMode,
       _defaultTotalTimeout =
           defaultTotalTimeoutOverride ?? BangumiNetwork.defaultTotalTimeout,
       _now = now ?? DateTime.now;

  final HttpClientAdapter _normal;
  final Future<ResponseBody> Function(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancelFuture,
    List<String> addresses,
  )? _echFetcher;
  final Future<Uint8List?> Function(String host)? _echConfigLoader;
  final Future<List<String>> Function(String host)? _echAddressLoader;
  final Future<bool> Function(Duration duration, Future<void>? cancelFuture)
      _wait;
  final Duration Function(int retryIndex) _retryDelay;
  final EchBackoff _backoff;
  final EchHostLimiter _limiter;
  final EchHosts _hosts;
  final String Function()? _echMode;
  final Duration _defaultTotalTimeout;
  final DateTime Function() _now;

  bool get _hasTestHooks =>
      _echFetcher != null ||
      _echConfigLoader != null ||
      _echAddressLoader != null ||
      _echMode != null;

  @override
  void close({bool force = false}) => _normal.close(force: force);

  RequestOptions _attemptOptions(
    RequestOptions options,
    _AttemptBudget budget,
  ) {
    final configuredConnect =
        options.extra['connectTimeout'] as Duration? ??
        options.connectTimeout ??
        BangumiNetwork.defaultConnectTimeout;
    final configuredReceive =
        options.receiveTimeout ?? BangumiNetwork.defaultReceiveTimeout;
    final connect = budget.capTimeout(configuredConnect);
    final receive = budget.capTimeout(configuredReceive);
    return options.copyWith(
      connectTimeout: connect,
      receiveTimeout: receive,
      extra: {
        ...options.extra,
        'connectTimeout': connect,
        'bangumiAttempts': budget.attempts,
      },
    );
  }

  Future<ResponseBody> _plainOnce(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancelFuture,
    _AttemptBudget budget, {
    required int attempt,
    bool isFallback = false,
  }) async {
    final host = options.uri.host.toLowerCase();
    final scoped = _attemptOptions(options, budget);
    try {
      final response = await _normal.fetch(scoped, body, cancelFuture);
      BangumiNetwork._outcome(host, [], attempt, false, response: response);
      return response;
    } catch (e) {
      final kind = classifyBangumiFailure(
        e,
        beforeSend: e is DioException && e.type == DioExceptionType.connectionTimeout,
      );
      options.extra['bangumiErrorKind'] = kind.name;
      options.extra['bangumiAttempts'] = budget.attempts;
      BangumiNetwork._outcome(host, [], attempt, false, error: e);
      if (!isFallback && !_backoff.allows(host) && _allowsEchBackoff(kind)) {
        _backoff.recordFallback(host, plainHasResponse: false);
      }
      rethrow;
    }
  }

  Future<ResponseBody> _plainWithRetry(
    RequestOptions options,
    Stream<Uint8List>? Function() replay,
    Future<void>? cancelFuture,
    bool Function() cancelled,
    _AttemptBudget budget,
  ) async {
    final host = options.uri.host.toLowerCase();
    Object? lastError;
    StackTrace? lastStack;
    var retryIndex = 0;
    while (budget.hasBudget) {
      if (cancelled()) {
        throw DioException.requestCancelled(
          requestOptions: options,
          reason: 'Cancelled',
        );
      }
      final attempt = budget.nextAttempt();
      options.extra['bangumiAttempts'] = attempt;
      try {
        final response = await _plainOnce(
          options,
          replay(),
          cancelFuture,
          budget,
          attempt: attempt,
        );
        options.extra.remove('bangumiEchError');
        return response;
      } catch (e, stack) {
        lastError = e;
        lastStack = stack;
        final hasResponse =
            (e is DioException && e.response != null) ||
            e is rhttp.RhttpStatusCodeException;
        final isCancelled =
            cancelled() ||
            e is rhttp.RhttpCancelException ||
            (e is DioException && e.type == DioExceptionType.cancel);
        final beforeSend =
            e is rhttp.RhttpConnectionException ||
            e is rhttp.RhttpInvalidCertificateException ||
            (e is DioException && e.type == DioExceptionType.connectionTimeout);
        final kind = classifyBangumiFailure(e, beforeSend: beforeSend);
        options.extra['bangumiErrorKind'] = kind.name;
        if (isCancelled ||
            !_isRetryableKind(kind) ||
            !canReplayEchRequest(
              method: options.method,
              hasResponse: hasResponse,
              cancelled: false,
              beforeSend: beforeSend,
            ) ||
            !budget.canRetry) {
          rethrow;
        }
        final delay = budget.delayWithinBudget(_retryDelay(retryIndex++));
        if (delay == null) {
          _echLog(
            '$host retry skipped (${kind.name}): total timeout budget exhausted '
            '(remaining ${budget.remaining().inMilliseconds}ms)',
          );
          rethrow;
        }
        _echLog(
          '$host plain retrying (${kind.name}) attempt ${budget.attempts + 1}/${budget.maxAttempts} '
          'after ${delay.inMilliseconds}ms (remaining ${budget.remaining().inMilliseconds}ms)',
        );
        if (await _wait(delay, cancelFuture) || cancelled()) {
          throw DioException.requestCancelled(
            requestOptions: options,
            reason: 'Cancelled during retry backoff',
          );
        }
      }
    }
    if (lastError != null && lastStack != null) {
      Error.throwWithStackTrace(lastError, lastStack);
    }
    throw DioException.receiveTimeout(
      timeout: _defaultTotalTimeout,
      requestOptions: options,
    );
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => _fetch(options, requestStream, cancelFuture, 0);

  Future<ResponseBody> _fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
    int redirects, {
    bool discovery = false,
    _AttemptBudget? budget,
  }) async {
    final host = options.uri.host.toLowerCase();
    var cancelled = false;
    unawaited(
      cancelFuture?.then((_) {
        cancelled = true;
      }),
    );
    final explicitTotalTimeout =
        options.extra['bangumiTotalTimeout'] as Duration?;
    final totalTimeout = explicitTotalTimeout ?? _defaultTotalTimeout;
    final activeBudget =
        budget ??
        _AttemptBudget(
          maxAttempts: BangumiNetwork.maxAttempts,
          deadline: _now().add(totalTimeout),
          now: _now,
        );
    options.extra.remove('bangumiEchError');
    options.extra.remove('bangumiErrorKind');
    options.extra['bangumiAttempts'] = activeBudget.attempts;

    final mode = _echMode != null
        ? _echMode()
        : () {
            BangumiNetwork._syncConfiguration();
            return appdata.settings['bangumiEchMode'] as String? ?? 'doh';
          }();
    final bodyChunks = requestStream == null
        ? null
        : await requestStream.toList();
    Stream<Uint8List>? replay() =>
        bodyChunks == null ? null : Stream.fromIterable(bodyChunks);

    if (cancelled) {
      throw DioException.requestCancelled(
        requestOptions: options,
        reason: 'Cancelled',
      );
    }

    if (options.uri.scheme != 'https' || mode == 'off') {
      if (mode == 'off' && !_hasTestHooks) {
        BangumiNetwork._discard(host);
      }
      return _plainWithRetry(
        options,
        replay,
        cancelFuture,
        () => cancelled,
        activeBudget,
      );
    }

    if (!discovery && !_hosts.contains(host, mode: mode)) {
      final attempt = activeBudget.nextAttempt();
      options.extra['bangumiAttempts'] = attempt;
      try {
        return await _plainOnce(
          options,
          replay(),
          cancelFuture,
          activeBudget,
          attempt: attempt,
        );
      } catch (e) {
        if (cancelled || !isTransportError(e)) {
          rethrow;
        }
        final cause = e is DioException ? e.error : e;
        final beforeSend =
            cause is rhttp.RhttpConnectionException ||
            (e is DioException && e.type == DioExceptionType.connectionTimeout);
        if (!activeBudget.canRetry ||
            !canReplayEchRequest(
              method: options.method,
              hasResponse: false,
              cancelled: false,
              beforeSend: beforeSend,
            )) {
          rethrow;
        }
        final delay = activeBudget.delayWithinBudget(_retryDelay(0));
        if (delay == null) rethrow;
        _echLog(
          '$host discovery retrying with ECH attempt ${activeBudget.attempts + 1}/${activeBudget.maxAttempts} '
          'after ${delay.inMilliseconds}ms',
        );
        if (await _wait(delay, cancelFuture) || cancelled) {
          throw DioException.requestCancelled(
            requestOptions: options,
            reason: 'Cancelled during discovery backoff',
          );
        }
        return _fetch(
          options,
          replay(),
          cancelFuture,
          redirects,
          discovery: true,
          budget: activeBudget,
        );
      }
    }

    if (!discovery && !_backoff.allows(host)) {
      return _plainWithRetry(
        options,
        replay,
        cancelFuture,
        () => cancelled,
        activeBudget,
      );
    }

    final dohUrl = _hasTestHooks
        ? 'https://dns.alidns.com/resolve'
        : appdata.settings['bangumiEchDohUrl'] as String? ??
              'https://dns.alidns.com/resolve';
    final manual = _hasTestHooks
        ? ''
        : appdata.settings['bangumiEchConfig'] as String? ?? '';
    final bytes = await _raceCancel(
      _echConfigLoader != null
          ? _echConfigLoader(host)
          : BangumiNetwork.provider.get(
              host,
              mode: mode,
              dohUrl: dohUrl,
              manual: manual,
            ),
      cancelFuture,
      options,
    );
    if (bytes == null) {
      if (!_hasTestHooks) BangumiNetwork._discard(host);
      _echLog('no config for $host; fallback');
      if (discovery) {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
          message: 'No ECH config for $host',
        );
      }
      return _plainWithRetry(
        options,
        replay,
        cancelFuture,
        () => cancelled,
        activeBudget,
      );
    }

    final userIps = _hasTestHooks ? null : BangumiNetwork._userOverrides()[host];
    final List<String> addresses =
        userIps ??
        await _raceCancel(
          _echAddressLoader != null
              ? _echAddressLoader(host)
              : BangumiNetwork.provider.addresses(host, dohUrl: dohUrl),
          cancelFuture,
          options,
        );
    final permit = await _limiter.acquire(
      host,
      cancelFuture: cancelFuture,
      cancelError: () => DioException.requestCancelled(
        requestOptions: options,
        reason: 'Cancelled while waiting for host permit',
      ),
    );
    // Start the default per-request budget after acquiring the host permit so
    // queue time does not starve this request down to milliseconds. Explicit
    // caller deadlines (e.g. playback context 8s budget) still count from entry.
    final executionBudget =
        budget != null || explicitTotalTimeout != null
        ? activeBudget
        : _AttemptBudget(
            maxAttempts: BangumiNetwork.maxAttempts,
            deadline: _now().add(totalTimeout),
            now: _now,
          );
    ResponseBody response;
    try {
      if (cancelled) {
        throw DioException.requestCancelled(
          requestOptions: options,
          reason: 'Cancelled',
        );
      }
      response = discovery || _backoff.allows(host)
          ? await _echThenPlain(
              options,
              bytes,
              addresses,
              replay,
              cancelFuture,
              () => cancelled,
              executionBudget,
              discovery: discovery,
            )
          : await _plainWithRetry(
              options,
              replay,
              cancelFuture,
              () => cancelled,
              executionBudget,
            );
    } catch (_) {
      permit.release();
      rethrow;
    }
    response = _releaseAfterBody(response, permit.release);
    final location = response.headers['location']?.firstOrNull;
    if (options.followRedirects &&
        location != null &&
        [301, 302, 303, 307, 308].contains(response.statusCode)) {
      if (redirects >= options.maxRedirects) {
        await response.stream.drain<void>();
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.badResponse,
          message: 'Too many redirects',
        );
      }
      var target = options.uri.resolve(location);
      // An image sent to the dead mirror is fetched through a proxy instead.
      if (isBangumiHost(host) && isDeadBangumiImageMirror(target.host)) {
        target = Uri.parse(bangumiImageProxyUrl(options.uri.toString()));
      }
      final headers = Map<String, dynamic>.from(options.headers);
      if (target.origin != options.uri.origin) {
        headers.removeWhere(
          (key, _) =>
              ['authorization', 'cookie', 'host'].contains(key.toLowerCase()),
        );
      }
      final toGet =
          response.statusCode == 303 ||
          ([301, 302].contains(response.statusCode) &&
              options.method == 'POST');
      if (toGet) {
        headers.removeWhere(
          (key, _) =>
              ['content-type', 'content-length'].contains(key.toLowerCase()),
        );
      }
      await response.stream.drain<void>();
      return _fetch(
        options.copyWith(
          path: target.toString(),
          baseUrl: '',
          queryParameters: {},
          method: toGet ? 'GET' : options.method,
          headers: headers,
        ),
        toGet ? null : replay(),
        cancelFuture,
        redirects + 1,
      );
    }
    if (options.responseType == ResponseType.stream &&
        !options.validateStatus(response.statusCode)) {
      // Dio leaves rejected streamed bodies unread. Drain to release both the
      // host permit and client lease, retaining only a bounded error body.
      const maxErrorBytes = 1024 * 1024;
      final bytes = BytesBuilder();
      await for (final chunk in response.stream) {
        final remaining = maxErrorBytes - bytes.length;
        if (remaining > 0) {
          bytes.add(
            chunk.length > remaining ? chunk.sublist(0, remaining) : chunk,
          );
        }
      }
      return ResponseBody.fromBytes(
        bytes.takeBytes(),
        response.statusCode,
        statusMessage: response.statusMessage,
        headers: response.headers,
        isRedirect: response.isRedirect,
      )
        ..redirects = response.redirects
        ..extra.addAll(response.extra);
    }
    return response;
  }

  Future<ResponseBody> _echThenPlain(
    RequestOptions options,
    Uint8List bytes,
    List<String> addresses,
    Stream<Uint8List>? Function() replay,
    Future<void>? cancelFuture,
    bool Function() cancelled,
    _AttemptBudget budget, {
    bool discovery = false,
  }) async {
    final host = options.uri.host.toLowerCase();
    Object? echError;
    StackTrace? echStack;
    _EchClient? failed;
    var config = bytes;
    var retriedConnection = false, retriedRejection = false;
    var sawConnectionOrHandshakeFailure = false;
    var retryIndex = 0;

    // Reserve at most 2 ECH attempts so plain fallback still fits inside
    // the shared 3-attempt budget (or fewer if discovery already spent one).
    while (budget.hasBudget && (budget.attempts < budget.maxAttempts - 1 || discovery)) {
      if (cancelled()) {
        throw DioException.requestCancelled(
          requestOptions: options,
          reason: 'Cancelled',
        );
      }
      final attempt = budget.nextAttempt();
      options.extra['bangumiAttempts'] = attempt;
      _EchClient? slot;
      var beforeSend = true;
      var activeAddresses = addresses;
      try {
        final scoped = _attemptOptions(options, budget);
        final Future<ResponseBody> Function() send;
        if (_echFetcher != null) {
          beforeSend = false;
          send = () => _echFetcher(
            scoped,
            replay(),
            cancelFuture,
            failed == null
                ? activeAddresses
                : rotateEchAddresses(activeAddresses, 1),
          );
        } else {
          final acquired = await _raceCancel(
            BangumiNetwork._client(host, config, addresses, failed: failed),
            cancelFuture,
            options,
          );
          slot = acquired;
          final client = await _raceCancel(acquired.future, cancelFuture, options);
          activeAddresses = acquired.addresses;
          if (cancelled()) {
            throw DioException.requestCancelled(
              requestOptions: options,
              reason: 'Cancelled',
            );
          }
          beforeSend = false;
          send = () => RHttpAdapter(
            client: client,
            receiveTimeout: scoped.receiveTimeout,
          ).fetch(scoped, replay(), cancelFuture);
        }
        final response = discovery
            ? await _hosts.learnFrom(
                host,
                send,
                answered: (response) => response.statusCode < 400,
              )
            : await send();
        options.extra.remove('bangumiEchError');
        options.extra.remove('bangumiErrorKind');
        BangumiNetwork._outcome(
          host,
          activeAddresses,
          attempt,
          true,
          response: response,
        );
        final active = slot;
        return active == null
            ? response
            : _releaseAfterBody(
                response,
                active.release,
                onError: (error) {
                  options.extra['bangumiEchError'] = error.toString();
                  BangumiNetwork._outcome(
                    host,
                    active.addresses,
                    attempt,
                    true,
                    response: response,
                    error: error,
                  );
                },
              );
      } catch (e, stack) {
        slot?.release();
        echError = e;
        echStack = stack;
        final hasResponse =
            (e is DioException && e.response != null) ||
            e is rhttp.RhttpStatusCodeException;
        final isCancelled =
            cancelled() ||
            e is rhttp.RhttpCancelException ||
            (e is DioException && e.type == DioExceptionType.cancel);
        beforeSend =
            beforeSend ||
            e is rhttp.RhttpConnectionException ||
            e is rhttp.RhttpInvalidCertificateException ||
            (e is DioException && e.type == DioExceptionType.connectionTimeout);
        final kind = classifyBangumiFailure(e, beforeSend: beforeSend);
        if (_allowsEchBackoff(kind)) {
          sawConnectionOrHandshakeFailure = true;
        }
        options.extra['bangumiErrorKind'] = kind.name;
        options.extra['bangumiAttempts'] = budget.attempts;
        BangumiNetwork._outcome(
          host,
          slot?.addresses ?? activeAddresses,
          attempt,
          true,
          error: e,
        );
        options.extra['bangumiEchError'] = e.toString();
        if (discovery) {
          rethrow;
        }
        if (e is rhttp.RhttpEchRejectedException &&
            !isCancelled &&
            !hasResponse) {
          if (!_hasTestHooks) BangumiNetwork._discard(host);
          if (!retriedRejection && budget.canRetry) {
            retriedRejection = true;
            if (!_hasTestHooks) {
              final fresh = await _raceCancel(
                BangumiNetwork.provider.recover(
                  host,
                  config,
                  retryConfigs: e.retryConfigList,
                  dohUrl:
                      appdata.settings['bangumiEchDohUrl'] as String? ??
                      'https://dns.alidns.com/resolve',
                  manual: appdata.settings['bangumiEchMode'] == 'manual',
                ),
                cancelFuture,
                options,
              );
              if (fresh != null) {
                config = fresh;
                failed = null;
                final delay = budget.delayWithinBudget(
                  _retryDelay(retryIndex++),
                );
                if (delay == null) rethrow;
                _echLog(
                  '$host ECH rejected; retrying attempt ${budget.attempts + 1}/${budget.maxAttempts} '
                  'after ${delay.inMilliseconds}ms',
                );
                if (await _wait(delay, cancelFuture) || cancelled()) {
                  throw DioException.requestCancelled(
                    requestOptions: options,
                    reason: 'Cancelled during retry backoff',
                  );
                }
                continue;
              }
            }
          } else if (!_hasTestHooks) {
            BangumiNetwork.provider.invalidate(host, config);
          }
          break;
        }
        if (isCancelled ||
            !_isRetryableKind(kind) ||
            !canReplayEchRequest(
              method: options.method,
              hasResponse: hasResponse,
              cancelled: false,
              beforeSend: beforeSend,
            )) {
          rethrow;
        }
        if (retriedConnection || budget.attempts >= budget.maxAttempts - 1) {
          break;
        }
        final delay = budget.delayWithinBudget(_retryDelay(retryIndex++));
        if (delay == null) {
          _echLog(
            '$host ECH retry skipped (${kind.name}): total timeout budget exhausted '
            '(remaining ${budget.remaining().inMilliseconds}ms)',
          );
          rethrow;
        }
        _echLog(
          '$host ECH retrying (${kind.name}) attempt ${budget.attempts + 1}/${budget.maxAttempts} '
          'after ${delay.inMilliseconds}ms (remaining ${budget.remaining().inMilliseconds}ms)',
        );
        if (await _wait(delay, cancelFuture) || cancelled()) {
          throw DioException.requestCancelled(
            requestOptions: options,
            reason: 'Cancelled during retry backoff',
          );
        }
        retriedConnection = true;
        failed = slot;
      }
    }

    if (echError == null || echStack == null) {
      throw DioException.receiveTimeout(
        timeout: _defaultTotalTimeout,
        requestOptions: options,
      );
    }
    if (!budget.canRetry) {
      Error.throwWithStackTrace(echError, echStack);
    }
    final fallbackDelay = budget.delayWithinBudget(_retryDelay(retryIndex++));
    if (fallbackDelay == null) {
      _echLog(
        '$host plain fallback skipped: total timeout budget exhausted '
        '(remaining ${budget.remaining().inMilliseconds}ms)',
      );
      Error.throwWithStackTrace(echError, echStack);
    }
    _echLog(
      '$host falling back to plain attempt ${budget.attempts + 1}/${budget.maxAttempts} '
      'after ${fallbackDelay.inMilliseconds}ms '
      '(allowBackoff=$sawConnectionOrHandshakeFailure, remaining ${budget.remaining().inMilliseconds}ms)',
    );
    if (await _wait(fallbackDelay, cancelFuture) || cancelled()) {
      throw DioException.requestCancelled(
        requestOptions: options,
        reason: 'Cancelled during plain fallback backoff',
      );
    }

    final fallbackAttempt = budget.nextAttempt();
    options.extra['bangumiAttempts'] = fallbackAttempt;
    final response = await _backoff.tryPlain(
      host,
      echError: echError,
      echStack: echStack,
      allowBackoff: sawConnectionOrHandshakeFailure,
      isCancelled: (e) =>
          cancelled() ||
          e is rhttp.RhttpCancelException ||
          (e is DioException && e.type == DioExceptionType.cancel),
      plain: () async {
        if (cancelled()) {
          throw DioException.requestCancelled(
            requestOptions: options,
            reason: 'Cancelled',
          );
        }
        return _plainOnce(
          options,
          replay(),
          cancelFuture,
          budget,
          attempt: fallbackAttempt,
          isFallback: true,
        );
      },
      onFailure: (error) {
        _echLog('$host fallback also failed; keeping ECH enabled');
      },
    );
    options.extra.remove('bangumiEchError');
    if (!_hasTestHooks) BangumiNetwork._discard(host);
    _echLog(
      sawConnectionOrHandshakeFailure
          ? '$host fallback succeeded; ECH backoff for 10 minutes'
          : '$host fallback succeeded (receive timeout only; ECH backoff not triggered)',
    );
    return response;
  }
}
