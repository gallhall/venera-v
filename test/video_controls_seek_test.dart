import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/video/player_service.dart';
import 'package:venera/pages/video/playback_levels.dart';
import 'package:venera/pages/video/video_controls.dart';
import 'package:venera/utils/translations.dart';

class _SeekTestPlayer implements VideoPlayback {
  final positions = StreamController<Duration>.broadcast(sync: true);
  final durations = StreamController<Duration>.broadcast(sync: true);
  final playingChanges = StreamController<bool>.broadcast(sync: true);
  final bufferingChanges = StreamController<bool>.broadcast(sync: true);

  final seekRequests = <(Duration target, Completer<void> completer)>[];

  @override
  Stream<Duration> get position => positions.stream;
  @override
  Stream<Duration> get duration => durations.stream;
  @override
  Stream<bool> get playing => playingChanges.stream;
  @override
  Stream<bool> get buffering => bufferingChanges.stream;
  @override
  Stream<bool> get completed => const Stream.empty();
  @override
  Stream<String> get interrupted => const Stream.empty();
  @override
  Stream<String> get errors => const Stream.empty();
  @override
  Stream<double> get rate => const Stream.empty();

  @override
  Duration currentPosition = const Duration(seconds: 60);
  @override
  Duration currentDuration = const Duration(seconds: 600);
  @override
  Duration get currentBuffer => Duration.zero;
  @override
  bool isPlaying = true;
  @override
  bool isBuffering = false;
  @override
  double get currentRate => 1.0;

  @override
  Future<void> open(VideoStreamRequest request,
      {Duration? start, bool play = true}) async {}
  @override
  Future<void> play() async => isPlaying = true;
  @override
  Future<void> pause() async => isPlaying = false;
  @override
  Future<void> playOrPause() async => isPlaying = !isPlaying;

  @override
  Future<void> seek(Duration position) {
    final c = Completer<void>();
    seekRequests.add((position, c));
    return c.future;
  }

  @override
  Future<void> setRate(double rate) async {}

  @override
  Future<void> dispose() async {
    await Future.wait([
      positions.close(),
      durations.close(),
      playingChanges.close(),
      bufferingChanges.close(),
    ]);
  }
}

void main() {
  AppTranslation.translations = {};

  Future<({
    _SeekTestPlayer player,
    List<Duration> seeks,
    List<Duration> failedSeeks,
  })> pumpControls(WidgetTester tester) async {
    final player = _SeekTestPlayer();
    final seeks = <Duration>[];
    final failedSeeks = <Duration>[];
    final controls = ValueNotifier(
      PlayerControls(
        onSeek: seeks.add,
        onSeekFailed: failedSeeks.add,
      ),
    );
    addTearDown(() async {
      controls.dispose();
      await player.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 450,
            child: VideoControls(
              player: player,
              levels: PlaybackLevels(isIOS: false),
              controls: controls,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return (player: player, seeks: seeks, failedSeeks: failedSeeks);
  }

  Slider seekBar(WidgetTester tester) =>
      tester.widget<Slider>(find.byType(Slider).first);

  testWidgets('slow seek (>2s) does not snap back before player.seek completes',
      (tester) async {
    final h = await pumpControls(tester);
    seekBar(tester).onChangeEnd!(const Duration(seconds: 300).inMilliseconds.toDouble());
    await tester.pump();
    expect(seekBar(tester).value, const Duration(seconds: 300).inMilliseconds.toDouble());

    // Even after 5s (past old 2s timeout), in-flight seek holds target position.
    await tester.pump(const Duration(seconds: 5));
    expect(seekBar(tester).value, const Duration(seconds: 300).inMilliseconds.toDouble());

    // Stale old position emitted while seek is still in flight does not revert UI.
    h.player.positions.add(const Duration(seconds: 61));
    await tester.pump();
    expect(seekBar(tester).value, const Duration(seconds: 300).inMilliseconds.toDouble());

    // Once seek finishes and position reaches target, seekingTo clears smoothly.
    h.player.currentPosition = const Duration(seconds: 300);
    h.player.seekRequests.single.$2.complete();
    await tester.pump();
    expect(seekBar(tester).value, const Duration(seconds: 300).inMilliseconds.toDouble());
  });

  testWidgets('consecutive seeks ignore stale completion and stale failure',
      (tester) async {
    final h = await pumpControls(tester);
    seekBar(tester).onChangeEnd!(const Duration(seconds: 200).inMilliseconds.toDouble());
    await tester.pump();
    seekBar(tester).onChangeEnd!(const Duration(seconds: 450).inMilliseconds.toDouble());
    await tester.pump();

    expect(h.seeks, [const Duration(seconds: 200), const Duration(seconds: 450)]);
    expect(seekBar(tester).value, const Duration(seconds: 450).inMilliseconds.toDouble());

    // First seek fails late: must NOT clear second seek or notify onSeekFailed.
    h.player.seekRequests[0].$2.completeError(StateError('stale failure'));
    await tester.pump(const Duration(seconds: 4));
    expect(h.failedSeeks, isEmpty);
    expect(seekBar(tester).value, const Duration(seconds: 450).inMilliseconds.toDouble());

    // Complete second seek cleanly.
    h.player.currentPosition = const Duration(seconds: 450);
    h.player.seekRequests[1].$2.complete();
    await tester.pump();
    expect(seekBar(tester).value, const Duration(seconds: 450).inMilliseconds.toDouble());
  });

  testWidgets('explicit seek to 00:00 holds zero until completed', (tester) async {
    final h = await pumpControls(tester);
    seekBar(tester).onChangeEnd!(0);
    await tester.pump(const Duration(seconds: 3));
    expect(h.seeks, [Duration.zero]);
    expect(seekBar(tester).value, 0);

    h.player.currentPosition = Duration.zero;
    h.player.seekRequests.single.$2.complete();
    await tester.pump();
    expect(seekBar(tester).value, 0);
  });

  testWidgets('latest seek failure notifies onSeekFailed and reverts slider',
      (tester) async {
    final h = await pumpControls(tester);
    seekBar(tester).onChangeEnd!(const Duration(seconds: 250).inMilliseconds.toDouble());
    await tester.pump();
    h.player.seekRequests.single.$2.completeError(StateError('failed'));
    await tester.pump();
    await tester.pump();
    expect(h.failedSeeks, [const Duration(seconds: 250)]);
    expect(seekBar(tester).value, const Duration(seconds: 60).inMilliseconds.toDouble());
  });
}
