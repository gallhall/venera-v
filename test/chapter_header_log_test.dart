import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/app_dio.dart';

void main() {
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
