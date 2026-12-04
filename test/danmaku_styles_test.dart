import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/danmaku/danmaku_models.dart';
import 'package:venera/foundation/danmaku/danmaku_motion.dart';

void main() {
  test('DanDanPlay keeps full RGB and the supplied display mode', () {
    for (final (mode, rgb) in [
      (1, 0),
      (4, 0xff00fe),
      (5, 0x12aa34),
      (6, 0xffffff),
    ]) {
      final comment = DanmakuComment.parse({
        'p': '0,$mode,$rgb,user',
        'm': 'Text',
      });
      expect((comment?.mode, comment?.color), (mode, rgb));
    }
  });

  test(
    'advanced comments decode a path, opacity, rotation and move timing',
    () {
      final placed = DanmakuMotion.parse(
        '[0.1,0.2,"0.2-0.9",4,"Hello/nWorld",30,15,0.3,0.4,1000,500,false,"",0,'
        '"M0,0 L336,219 L672,438"]',
      )!;
      expect(placed.text, 'Hello\nWorld');
      expect(placed.points, [
        (x: 0.0, y: 0.0),
        (x: 0.5, y: 0.5),
        (x: 1.0, y: 1.0),
      ]);
      expect((placed.startOpacity, placed.endOpacity), (0.2, 0.9));
      expect(
        (placed.lifetimeMs, placed.moveMs, placed.waitMs),
        (4000, 1000, 500),
      );
      expect((placed.rotateZ, placed.rotateY, placed.stroke), (30, 15, false));
    },
  );

  test('malformed, extreme or scripted comments are ignored', () {
    for (final (mode, text) in [
      (7, '[0.1,0.2,"1-1","Infinity","invalid"]'),
      (7, '[0.1,0.2,"1-1",9999,"too long"]'),
      (7, '[{},0.2,"1-1",2,"invalid"]'),
      (8, 'script text'),
      (9, 'BAS text'),
    ]) {
      expect(DanmakuComment.fromFields(1, mode, 0xff1133, text), isNull);
    }
  });
}
