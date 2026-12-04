import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/danmaku/danmaku_airborne.dart';
import 'package:venera/foundation/danmaku/danmaku_models.dart';
import 'package:venera/foundation/danmaku/danmaku_session.dart';
import 'package:venera/foundation/video/player_service.dart';
import 'package:venera/pages/video/danmaku_overlay.dart';
import 'package:venera/pages/video/danmaku_sheet.dart';
import 'package:venera/utils/translations.dart';

class _PlayingVideo extends Fake implements VideoPlayback {
  @override
  Duration currentPosition = Duration.zero;
  @override
  Duration get currentDuration => const Duration(minutes: 24);
  @override
  double get currentRate => 1;
  @override
  bool get isPlaying => true;
  @override
  bool get isBuffering => false;
  @override
  Stream<bool> get playing => const Stream.empty();
  @override
  Stream<bool> get buffering => const Stream.empty();
  @override
  Stream<double> get rate => const Stream.empty();
}

void main() {
  const duration = Duration(minutes: 24);
  const offset = Duration(seconds: 3);

  test('changing episodes discards the previous episode’s airborne index', () {
    final enabled = appdata.settings['danmakuEnabled'];
    appdata.settings['danmakuEnabled'] = false;
    final session = DanmakuSession((_) {}, providers: const [])
      ..comments = const [DanmakuComment(1, 1, 0, '空降 01:32')];
    addTearDown(() {
      appdata.settings['danmakuEnabled'] = enabled;
      session.dispose();
    });
    expect(session.airborne.points(duration, offset), const [
      Duration(seconds: 95),
    ]);
    session.setTarget(
      const DanmakuTarget(
        key: 'fixture',
        episodeKey: 'fixture:2',
        title: 'Fixture',
        index: 1,
      ),
    );
    expect(session.airborne.points(duration, offset), isEmpty);
  });

  test(
    'native target wins over text and both targets use the danmaku offset',
    () {
      const native = DanmakuComment(
        14,
        1,
        0,
        '空降 01:10',
        airborneTarget: Duration(seconds: 92),
      );
      const plain = DanmakuComment(15, 1, 0, '正片从 一分四十秒 开始');
      final index = DanmakuAirborne([native, plain]);

      expect(
        index.targetFor(native, duration, offset),
        const Duration(seconds: 95),
      );
      expect(
        index.targetFor(plain, duration, offset),
        const Duration(seconds: 103),
      );
      expect(index.points(duration, offset), const [
        Duration(seconds: 95),
        Duration(seconds: 103),
      ]);
    },
  );

  test(
    'requires one clear target and drops invalid or out-of-range targets',
    () {
      final index = DanmakuAirborne([
        const DanmakuComment(1, 1, 0, '比分 01:02'),
        const DanmakuComment(2, 1, 0, '空降 01:02 或 01:59'),
        const DanmakuComment(3, 1, 0, '空降 1:62'),
        const DanmakuComment(4, 1, 0, '不要空降 05:00'),
        const DanmakuComment(5, 1, 0, '空降 23:58'),
        const DanmakuComment(6, 1, 0, '跳到 ０１：３０'),
        const DanmakuComment(7, 1, 0, '指路 1:30'),
      ]);

      expect(index.points(duration, offset), const [Duration(seconds: 93)]);
      expect(index.points(Duration.zero, offset), isEmpty);
    },
  );

  testWidgets(
    'a point in the episode list closes the sheet and requests a seek',
    (tester) async {
      await AppTranslation.init();
      final oldEnabled = appdata.settings['danmakuEnabled'];
      final oldOffset = appdata.settings['danmakuOffset'];
      final session = DanmakuSession((_) {}, providers: const [])
        ..comments = const [
          DanmakuComment(1, 1, 0, '空降 01:32'),
          DanmakuComment(2, 1, 0, '跳到 1:32'),
          DanmakuComment(3, 1, 0, '空降 25:00'),
        ];
      addTearDown(() {
        appdata.settings['danmakuEnabled'] = oldEnabled;
        appdata.settings['danmakuOffset'] = oldOffset;
        session.dispose();
      });
      appdata.settings['danmakuEnabled'] = true;
      appdata.settings['danmakuOffset'] = 3;
      final requestedSeeks = <Duration>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return TextButton(
                  onPressed: () => showDanmakuSheet(
                    context,
                    session,
                    videoDuration: () => duration,
                    onAirborne: requestedSeeks.add,
                  ),
                  child: const Text('Open the danmaku settings'),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open the danmaku settings'));
      await tester.pumpAndSettle();

      final expansion = find.widgetWithText(
        ExpansionTile,
        'Airborne points'.tl,
      );
      await tester.scrollUntilVisible(
        expansion,
        160,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(expansion);
      await tester.pumpAndSettle();

      expect(find.text('01:35'), findsOneWidget);
      expect(find.text('25:03'), findsNothing);
      expect(requestedSeeks, isEmpty);
      await tester.ensureVisible(find.text('01:35'));
      await tester.tap(find.text('01:35'));
      await tester.pumpAndSettle();
      expect(requestedSeeks, const [Duration(seconds: 95)]);
      expect(find.byType(ExpansionTile), findsNothing);
    },
  );

  testWidgets(
    'airborne seeks show landing comments, continue playback and restore on undo',
    (tester) async {
      final oldEnabled = appdata.settings['danmakuEnabled'];
      final oldHints = appdata.settings['danmakuAirborneTaps'];
      final oldOffset = appdata.settings['danmakuOffset'];
      appdata.settings['danmakuEnabled'] = true;
      appdata.settings['danmakuAirborneTaps'] = true;
      appdata.settings['danmakuOffset'] = 0;
      final session = DanmakuSession((_) {}, providers: const [])
        ..comments = const [
          DanmakuComment(0, 5, 0xffffff, '空降 01:32'),
          DanmakuComment(0.1, 4, 0xffffff, '空降 01:48'),
          DanmakuComment(2, 5, 0xffffff, '空降 04:00'),
          DanmakuComment(70, 5, 0xffffff, '空降 06:00'),
          DanmakuComment(91, 5, 0xffffff, '空降 05:00'),
          DanmakuComment(92.1, 5, 0xffffff, 'Next landing comment'),
          DanmakuComment(92, 4, 0xffffff, '空降 05:10'),
        ];
      addTearDown(() {
        appdata.settings['danmakuEnabled'] = oldEnabled;
        appdata.settings['danmakuAirborneTaps'] = oldHints;
        appdata.settings['danmakuOffset'] = oldOffset;
        session.dispose();
      });
      final player = _PlayingVideo();
      final key = GlobalKey<VideoDanmakuOverlayState>();
      final jumps = <Duration>[];
      bool Function()? tapped;
      var surfaceTaps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) =>
                tapped = key.currentState?.airborneTapAt(d.localPosition),
            onTap: () {
              if (tapped?.call() != true) surfaceTaps++;
            },
            child: VideoDanmakuOverlay(
              key: key,
              session: session,
              player: player,
              onAirborne: (target) {
                jumps.add(target);
                return true;
              },
            ),
          ),
        ),
      );
      player.currentPosition = const Duration(milliseconds: 300);
      await tester.pump(const Duration(milliseconds: 160));
      await tester.pump(const Duration(milliseconds: 20));
      expect(jumps, isEmpty);
      await tester.tapAt(const Offset(400, 10));
      await tester.tapAt(const Offset(400, 505));
      expect(jumps, const [Duration(seconds: 92), Duration(seconds: 108)]);
      final oldHit = key.currentState!.airborneTapAt(const Offset(400, 10));
      expect(oldHit, isNotNull);

      final previous = player.currentPosition;
      const airborneTarget = Duration(seconds: 92);

      // The player rejects the first jump while its position is unchanged.
      session.seek(airborneTarget, style: DanmakuSeekStyle.airborne);
      await tester.pump();
      key.currentState!.cancelAirborneSeek(previous);
      await tester.pump(const Duration(milliseconds: 160));
      expect(key.currentState!.airborneTapAt(const Offset(400, 10)), isNotNull);
      expect(
        key.currentState!.airborneTapAt(const Offset(400, 505)),
        isNotNull,
      );

      session.seek(airborneTarget, style: DanmakuSeekStyle.airborne);
      player.currentPosition = airborneTarget;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      await tester.pump(const Duration(milliseconds: 20));
      await tester.tapAt(const Offset(400, 10));
      await tester.tapAt(const Offset(400, 505));
      expect(jumps, const [
        Duration(seconds: 92),
        Duration(seconds: 108),
        Duration(seconds: 300),
        Duration(seconds: 310),
      ]);

      player.currentPosition = const Duration(milliseconds: 92200);
      await tester.pump(const Duration(milliseconds: 160));
      final landingComments = key.currentState!.controller!.staticDanmaku;
      expect(
        landingComments.map((item) => item.content.extra),
        unorderedEquals([
          const Duration(seconds: 300),
          const Duration(seconds: 310),
          null,
        ]),
      );
      expect(landingComments.last.content.text, 'Next landing comment');

      session.seek(previous, style: DanmakuSeekStyle.undoAirborne);
      await tester.pump(const Duration(milliseconds: 160));
      expect(key.currentState!.airborneTapAt(const Offset(400, 10)), isNull);
      player.currentPosition = previous;
      await tester.pump(const Duration(milliseconds: 160));
      await tester.tapAt(const Offset(400, 10));
      await tester.tapAt(const Offset(400, 505));
      expect(jumps, const [
        Duration(seconds: 92),
        Duration(seconds: 108),
        Duration(seconds: 300),
        Duration(seconds: 310),
        Duration(seconds: 92),
        Duration(seconds: 108),
      ]);

      const destination = Duration(seconds: 3);
      session.seek(destination);
      player.currentPosition = destination;
      await tester.pump(const Duration(milliseconds: 160));
      expect(oldHit!.call(), isFalse);
      expect(key.currentState!.airborneTapAt(const Offset(400, 10)), isNull);
      await tester.tapAt(const Offset(250, 200));
      expect(surfaceTaps, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
