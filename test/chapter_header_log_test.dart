import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/app_dio.dart';

void main() {
  test('protect login and signed headers on both sides of the request', () {
    final options = RequestOptions(
      path: 'https://example.invalid/auth/sign-in',
      headers: {'AuThorization': 'private-token', 'API-KEY': 'private-key'},
      data: 'private-password',
    );
    final start = Log.logs.length;
    MyLogInterceptor().onRequest(options, RequestInterceptorHandler());
    MyLogInterceptor().onResponse(
      Response<String>(
        requestOptions: options,
        statusCode: 200,
        headers: Headers.fromMap({
          'Set-Cookie': ['private-cookie'],
        }),
        data: 'private-response',
      ),
      ResponseInterceptorHandler(),
    );
    final text = Log.logs.skip(start).map((entry) => entry.content).join();
    expect(text, isNot(contains('private-')));
    expect(text, contains('DATA_PROTECTED'));
    expect(options.data, 'private-password');
  });

  test('chapter response header reaches the reader but stays out of logs', () {
    final response = Response<String>(
      requestOptions: RequestOptions(path: 'https://example.invalid/chapter'),
      statusCode: 200,
      headers: Headers.fromMap({
        'X-MK-Ctok': ['fixture-only'],
        'Content-Type': ['text/html'],
      }),
    );
    final start = Log.logs.length;
    MyLogInterceptor().onResponse(response, ResponseInterceptorHandler());
    final text = Log.logs.skip(start).map((entry) => entry.content).join();
    expect(text, contains('text/html'));
    expect(text, isNot(contains('fixture-only')));
    expect(response.headers.value('x-mk-ctok'), 'fixture-only');
  });
}
