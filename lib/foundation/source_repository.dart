import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:venera/network/app_dio.dart';

/// Only the index moves. Every file in a snapshot uses the same Git revision.
class SourceRepository {
  static const base = 'https://sources.ggmorning.top/sources';
  static const _mirror =
      'https://venera-v-release-mirror.gu3598016578.workers.dev/sources';
  static const indexUrl = '$base/index.json';
  static const _repo = 'gallhall/venerav-configs';
  static const _legacy = [
    'https://cdn.jsdelivr.net/gh/$_repo@main',
    'https://cdn.jsdelivr.net/gh/venera-app/venera-configs@main',
    'https://gcore.jsdelivr.net/gh/$_repo@main',
    'https://gcore.jsdelivr.net/gh/venera-app/venera-configs@main',
  ];
  static bool isDefault(String url) =>
      url == indexUrl || _legacy.any((prefix) => url == '$prefix/index.json');
  static bool isLegacyScript(String url) => _legacy.any(
    (prefix) =>
        url.startsWith('$prefix/') &&
        _script.hasMatch(url.substring(prefix.length + 1)),
  );

  // Keep the persisted subscription identifier stable across client versions.
  static const btUrl =
      'https://cdn.jsdelivr.net/gh/$_repo@main/animeko_bt.json';
  static bool isBt(String url) =>
      url == btUrl ||
      url == 'https://gcore.jsdelivr.net/gh/$_repo@main/animeko_bt.json';

  static final _script = RegExp(r'^[a-zA-Z0-9_-]+\.js$');
  static final _revision = RegExp(r'^[a-f0-9]{40}$');
  static final _digest = RegExp(r'^[a-f0-9]{64}$');
  final Future<List<int>> Function(String, CancelToken?) fetch;
  const SourceRepository({this.fetch = _get});

  static final _client = Dio(
    BaseOptions(receiveTimeout: const Duration(seconds: 12)),
  )..httpClientAdapter = RHttpAdapter(requireValidCertificate: true);

  static Future<List<int>> _get(String url, CancelToken? token) async {
    final response = await _client.get<List<int>>(
      url,
      cancelToken: token,
      options: Options(
        responseType: ResponseType.bytes,
        extra: {'connectTimeout': const Duration(seconds: 8)},
      ),
    );
    return response.data!;
  }

  Future<T> _read<T>(
    String path,
    CancelToken? token,
    T Function(List<int>) parse,
  ) async {
    final github = path == 'index.json'
        ? 'https://github.com/$_repo/releases/download/source-index/index.json'
        : 'https://raw.githubusercontent.com/$_repo/$path';
    for (final url in ['$base/$path', '$_mirror/$path', github]) {
      if (token?.isCancelled == true) throw token!.cancelError!;
      try {
        final bytes = await fetch(url, token);
        if (token?.isCancelled == true) throw token!.cancelError!;
        return parse(bytes);
      } catch (e) {
        if (url == github ||
            token?.isCancelled == true ||
            (e is DioException && CancelToken.isCancel(e))) {
          rethrow;
        }
      }
    }
    throw StateError('No source endpoints');
  }

  static void _validate(Map<String, dynamic> item) {
    if (!_revision.hasMatch(item['revision'] as String) ||
        !_script.hasMatch(item['fileName'] as String) ||
        !_digest.hasMatch(item['sha256'] as String)) {
      throw const FormatException('Invalid source metadata');
    }
  }

  Future<List<Map<String, dynamic>>> index({CancelToken? cancelToken}) =>
      _read('index.json', cancelToken, (bytes) {
        final items = (jsonDecode(utf8.decode(bytes)) as List)
            .cast<Map<String, dynamic>>();
        if (items.isEmpty) throw const FormatException('Empty source index');
        final keys = <String>{};
        for (final item in items) {
          _validate(item);
          if (item['revision'] != items.first['revision'] ||
              [
                'key',
                'version',
                'name',
              ].any((k) => (item[k] as String).trim().isEmpty) ||
              !keys.add(item['key'] as String)) {
            throw const FormatException('Invalid source index');
          }
          item['url'] = "$base/${item['revision']}/${item['fileName']}";
        }
        return items;
      });

  Future<String> script(
    Map<String, dynamic> entry, {
    CancelToken? cancelToken,
  }) async {
    _validate(entry);
    return _read("${entry['revision']}/${entry['fileName']}", cancelToken, (
      bytes,
    ) {
      if (sha256.convert(bytes).toString() != entry['sha256']) {
        throw const FormatException('Source checksum mismatch');
      }
      return utf8.decode(bytes);
    });
  }

  Future<String> bt({CancelToken? cancelToken}) async {
    final items = await index(cancelToken: cancelToken);
    return _read("${items.first['revision']}/animeko_bt.json", cancelToken, (
      bytes,
    ) {
      final text = utf8.decode(bytes);
      if (jsonDecode(text)['mediaSources'] is! List) {
        throw const FormatException('Invalid BT subscription');
      }
      return text;
    });
  }
}
