import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/network/cache.dart';

void main() {
  final cache = NetworkCacheManager();
  tearDown(cache.clear);

  test(
    'request cache distinguishes account headers and anonymous requests',
    () {
      for (final key in [
        'authorization',
        'Authorization',
        'token',
        'Token',
        'cookie',
      ]) {
        final first = {key: 'first'};
        expect(
          NetworkCacheManager.compareHeaders(first, {key: 'second'}),
          isFalse,
        );
        expect(NetworkCacheManager.compareHeaders(first, {}), isFalse);
        expect(
          NetworkCacheManager.compareHeaders(first, {
            ...first,
            'cache-time': 'long',
          }),
          isTrue,
        );
      }
    },
  );

  test(
    'GET hits the same account only, even with long-lived caching',
    () async {
      final client = Dio();
      addTearDown(client.close);
      var requests = 0;
      client.interceptors
        ..add(cache)
        ..add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: 'response ${++requests}',
                ),
                true,
              );
            },
          ),
        );
      Future<String?> read(String? token) async => (await client.get<String>(
        'https://example.org/profile',
        options: Options(
          headers: {
            if (token != null) 'authorization': token,
            'cache-time': 'long',
          },
        ),
      )).data;
      expect(await read('first'), 'response 1');
      expect(await read('first'), 'response 1');
      expect(await read('second'), 'response 2');
      expect(await read(null), 'response 3');
    },
  );

  test('cache never exceeds its limit, including after replacement', () {
    const mb = 1024 * 1024;
    Uri uri(int index) => Uri.parse('https://example.org/$index');
    void insert(int index, int size) => cache.setCache(
      NetworkCache(
        uri: uri(index),
        requestHeaders: {},
        responseHeaders: {},
        data: 'payload',
        time: DateTime.now(),
        size: size,
      ),
    );
    for (var i = 0; i < 10; i++) {
      insert(i, mb);
    }
    insert(0, mb);
    expect(cache.size, 10 * mb);
    insert(10, 1);
    expect(cache.size, 9 * mb + 1);
    expect(cache.getCache(uri(1)), isNull);
    expect(cache.getCache(uri(0)), isNotNull);
    insert(11, 11 * mb);
    expect(cache.getCache(uri(11)), isNull);
    expect(cache.size, 9 * mb + 1);
  });
}
