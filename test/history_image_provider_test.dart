import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/history.dart';
import 'package:venera/foundation/image_provider/history_image_provider.dart';
import 'package:venera/network/app_dio.dart';

class _ExpiredHistoryImage extends HistoryImageProvider {
  _ExpiredHistoryImage()
    : super(
        History.fromMap({
          'type': 1,
          'time': 0,
          'title': 'Fixture',
          'subtitle': '',
          'cover': 'https://example.test/expired.jpg',
          'ep': 1,
          'page': 1,
          'id': 'expired-cover',
        }),
      );

  final response = Completer<Uint8List>();
  int requests = 0;

  void expire() {
    final options = RequestOptions(path: history.cover);
    response.completeError(
      DioException.badResponse(
        statusCode: 410,
        requestOptions: options,
        response: Response(requestOptions: options, statusCode: 410),
      ),
    );
  }

  @override
  Future<Uint8List> load(
    StreamController<ImageChunkEvent> chunkEvents,
    void Function() checkStop,
  ) {
    requests++;
    return response.future;
  }
}

void main() {
  testWidgets('empty images retry after 2, 4 and 8 seconds before failing',
      (tester) async {
    final provider = _ExpiredHistoryImage();
    final completer = provider.loadImage(
      provider,
      (_, {getTargetSize}) => throw StateError('Unexpected decode'),
    );
    Object? error;
    final listener = ImageStreamListener(
      (image, _) => image.dispose(),
      onError: (exception, stack) => error = exception,
    );
    completer.addListener(listener);
    provider.response.complete(Uint8List(0));
    await tester.pump();
    for (var i = 1; i <= 3; i++) {
      expect(error, isNull);
      expect(provider.requests, i);
      await tester.pump(Duration(seconds: 1 << i));
    }
    expect(provider.requests, 4);
    expect(error.toString(), contains('Empty image data'));
    completer.removeListener(listener);
  });

  testWidgets('an expired history cover fails locally without retrying', (
    tester,
  ) async {
    final provider = _ExpiredHistoryImage();
    final completer = provider.loadImage(
      provider,
      (_, {getTargetSize}) => throw StateError('No image was returned'),
    );
    final listener = ImageStreamListener((image, synchronousCall) {
      image.dispose();
    });
    completer.addListener(listener);
    completer.removeListener(listener);

    provider.expire();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(provider.requests, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an expired cover still reports to the visible image listener', (
    tester,
  ) async {
    final provider = _ExpiredHistoryImage();
    final completer = provider.loadImage(
      provider,
      (_, {getTargetSize}) => throw StateError('No image was returned'),
    );
    Object? error;
    final listener = ImageStreamListener(
      (image, synchronousCall) => image.dispose(),
      onError: (exception, stack) => error = exception,
    );
    completer.addListener(listener);
    provider.expire();
    await tester.pump();
    expect(error, isA<DioException>());
    await tester.pump(const Duration(seconds: 2));
    expect(provider.requests, 1);
    completer.removeListener(listener);
  });
}
