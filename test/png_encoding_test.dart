import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:venera/utils/image.dart' as vv;

void main() {
  test('PNG preserves straight RGBA, transparent colors and row order', () {
    final bytes = Uint8List.fromList([
      ...[255, 0, 0, 255],
      ...[0, 0, 255, 128],
      ...[17, 33, 99, 0],
      ...[0, 255, 0, 1],
    ]);
    final png = vv.Image(bytes.buffer.asUint32List(), 2, 2).encodePng();
    final decoded = img.decodePng(png)!;
    expect(decoded.width, 2);
    expect(decoded.height, 2);
    expect(
      decoded.getBytes(order: img.ChannelOrder.rgba),
      orderedEquals(bytes),
    );
  });

  test('PNG encodes only the pixel view and survives isolate exit', () async {
    final png = await Isolate.run(() {
      final bytes = Uint8List(12)..setAll(4, [21, 42, 63, 84]);
      return vv.Image(bytes.buffer.asUint32List(4, 1), 1, 1).encodePng();
    });
    final decoded = img.decodePng(png)!;
    expect(
      decoded.getBytes(order: img.ChannelOrder.rgba),
      orderedEquals([21, 42, 63, 84]),
    );
  });
}
