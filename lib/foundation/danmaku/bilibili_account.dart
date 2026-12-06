import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:rhttp/rhttp.dart' as rhttp;
import 'package:simple_secure_storage/simple_secure_storage.dart';
import 'package:venera/network/app_dio.dart';

const _credentialKey = 'bilibili-comment-session';
const _macKeychain = MethodChannel('venera/bilibili_keychain');

class BilibiliAccount extends ChangeNotifier {
  BilibiliAccount.inMemory() : _persist = false;
  BilibiliAccount._() : _persist = true;

  static final instance = BilibiliAccount._();
  final bool _persist;
  BilibiliSession? _session;
  bool _stored = false;
  int revision = 0;
  late final Future<void> ready = _restore();

  BilibiliSession? get session => _session;

  Future<void> _restore() async {
    if (!_persist) return;
    try {
      final String? stored;
      if (Platform.isMacOS) {
        stored = await _macKeychain.invokeMethod<String>('read');
      } else {
        await SimpleSecureStorage.initialize(
          const DarwinInitializationOptions(
            namespace: 'com.github.gallhall.venera-v',
            appName: 'com.github.gallhall.venera-v',
            accessibility: DarwinAccessibility.whenUnlockedThisDeviceOnly,
          ),
        );
        stored = await SimpleSecureStorage.read(_credentialKey);
      }
      if (stored == null) return;
      _stored = true;
      if (jsonDecode(stored) case {
        'value': final String value,
        'expires': final int? expires,
      } when BilibiliSession.validValue(value)) {
        final expiry = expires == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(expires, isUtc: true);
        if (expiry == null || expiry.isAfter(DateTime.now())) {
          _set(BilibiliSession(value, expiry));
        }
      }
    } catch (_) {
      // Devices without an available keyring can still use an in-memory login.
    }
  }

  /// Returns whether the session can be restored after the app exits.
  Future<bool> signIn(BilibiliSession session) async {
    await ready;
    var saved = false;
    if (_persist) {
      try {
        final encoded = jsonEncode({
          'value': session.value,
          'expires': session.expires?.millisecondsSinceEpoch,
        });
        if (Platform.isMacOS) {
          await _macKeychain.invokeMethod<void>('write', encoded);
        } else {
          await SimpleSecureStorage.write(_credentialKey, encoded);
        }
        saved = true;
        _stored = true;
      } catch (_) {}
    }
    _set(session);
    return saved;
  }

  Future<void> signOut() async {
    await ready;
    if (_stored) {
      if (Platform.isMacOS) {
        await _macKeychain.invokeMethod<void>('delete');
      } else {
        await SimpleSecureStorage.delete(_credentialKey);
      }
    }
    _stored = false;
    _set(null);
  }

  void _set(BilibiliSession? session) {
    _session = session;
    revision++;
    notifyListeners();
  }
}

class BilibiliSession {
  const BilibiliSession(this.value, this.expires);

  final String value;
  final DateTime? expires;

  String get cookie => 'SESSDATA=$value';

  static bool validValue(String value) =>
      value.isNotEmpty && !RegExp(r'[\s;\x00-\x1f\x7f]').hasMatch(value);
}

typedef BilibiliLoginCode = ({Uri url, String key});

enum BilibiliLoginStatus { waiting, scanned, expired, confirmed }

class BilibiliLoginApi {
  BilibiliLoginApi({Dio? dio}) : _dio = dio ?? bilibiliPrivateDio();

  static const _passport = 'https://passport.bilibili.com';
  final Dio _dio;

  Future<BilibiliLoginCode> generate(CancelToken cancelToken) async {
    final response = await _dio.get<dynamic>(
      '$_passport/x/passport-login/web/qrcode/generate',
      cancelToken: cancelToken,
    );
    final data = _data(response);
    if (data case {
      'url': final String url,
      'qrcode_key': final String key,
    } when key.isNotEmpty) {
      final uri = Uri.tryParse(url);
      if (uri != null &&
          uri.scheme == 'https' &&
          const {
            'account.bilibili.com',
            'passport.bilibili.com',
          }.contains(uri.host) &&
          uri.userInfo.isEmpty &&
          uri.queryParameters['qrcode_key'] == key) {
        return (url: uri, key: key);
      }
    }
    throw const FormatException('Invalid Bilibili login code');
  }

  Future<({BilibiliLoginStatus status, BilibiliSession? session})> poll(
    BilibiliLoginCode code,
    CancelToken cancelToken,
  ) async {
    final response = await _dio.get<dynamic>(
      '$_passport/x/passport-login/web/qrcode/poll',
      queryParameters: {'qrcode_key': code.key},
      cancelToken: cancelToken,
    );
    final data = _data(response);
    final status = switch (data['code']) {
      86101 => BilibiliLoginStatus.waiting,
      86090 => BilibiliLoginStatus.scanned,
      86038 || 86039 => BilibiliLoginStatus.expired,
      0 => BilibiliLoginStatus.confirmed,
      _ => throw const FormatException('Unexpected Bilibili login status'),
    };
    if (status != BilibiliLoginStatus.confirmed) {
      return (status: status, session: null);
    }
    for (final header
        in response.headers[HttpHeaders.setCookieHeader] ?? <String>[]) {
      final cookie = Cookie.fromSetCookieValue(header);
      if (cookie.name != 'SESSDATA' ||
          !BilibiliSession.validValue(cookie.value)) {
        continue;
      }
      final session = BilibiliSession(cookie.value, cookie.expires);
      final nav = await _dio.get<dynamic>(
        'https://api.bilibili.com/x/web-interface/nav',
        options: Options(headers: {'cookie': session.cookie}),
        cancelToken: cancelToken,
      );
      if (_data(nav)['isLogin'] == true) {
        return (status: status, session: session);
      }
      break;
    }
    throw const FormatException('Bilibili did not confirm the login session');
  }

  static Map _data(Response<dynamic> response) {
    final body = response.data;
    if (body case {'code': 0, 'data': final Map data}) return data;
    throw const FormatException('Bilibili login request failed');
  }
}

const bilibiliUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
    'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36';

// Keep credentials off the shared cookie jar, HTTP cache, and network logs.
Dio bilibiliPrivateDio() => Dio(
  BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 15),
    followRedirects: false,
    headers: {
      'user-agent': bilibiliUserAgent,
      'referer': 'https://www.bilibili.com/',
    },
  ),
)..httpClientAdapter = _BilibiliPrivateAdapter();

class _BilibiliPrivateAdapter extends RHttpAdapter {
  _BilibiliPrivateAdapter()
    : super(receiveTimeout: const Duration(seconds: 15));

  @override
  Future<rhttp.ClientSettings> settingsFor(
    Duration? connectTimeout, {
    bool followRedirects = false,
    String? host,
  }) async {
    final settings = await super.settingsFor(
      connectTimeout,
      followRedirects: false,
      host: host,
    );
    return settings.copyWith(
      tlsSettings: const rhttp.TlsSettings(verifyCertificates: true),
    );
  }
}
