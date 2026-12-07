import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/video/playback_event_scope.dart';

void main() {
  test('events from a replaced or inactive player are ignored', () async {
    final first = StreamController<int>.broadcast(sync: true);
    final second = StreamController<int>.broadcast(sync: true);
    final events = PlaybackEventScope();
    final received = <int>[];
    var playing = true;
    events
      ..follow(() => playing)
      ..listen(first.stream, received.add);
    first.add(1);
    playing = false;
    first.add(2);
    events
      ..follow(() => true)
      ..listen(second.stream, received.add);
    first.add(3);
    second.add(4);
    events.clear();
    second.add(5);
    expect(received, [1, 4]);
    await first.close();
    await second.close();
  });
}
