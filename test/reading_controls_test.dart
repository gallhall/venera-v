import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/pages/video/danmaku_icon.dart';
import 'package:venera/pages/video/video_controls.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  Widget frame(Widget child) => MaterialApp(
    home: Scaffold(body: Center(child: child)),
  );

  testWidgets('danmaku states keep the same footprint and repaint on toggle', (
    tester,
  ) async {
    final icon = find.byType(DanmakuIcon);
    await tester.pumpWidget(frame(const DanmakuIcon()));
    expect(tester.getSize(icon), const Size.square(24));
    expect(icon, paints..path());

    await tester.pumpWidget(frame(const DanmakuIcon(enabled: false)));
    expect(tester.getSize(icon), const Size.square(24));
    expect(
      icon,
      paints
        ..line()
        ..line()
        ..line()
        ..line()
        ..line(strokeWidth: 22),
    );

    await tester.pumpWidget(frame(const DanmakuIcon(settings: true)));
    expect(tester.getSize(icon), const Size.square(24));
    expect(find.byIcon(PhosphorIconsBold.gearSix), findsOneWidget);
  });

  testWidgets('chapter truncates before large page numbers and battery', (
    tester,
  ) async {
    for (final width in [260.0, 360.0, 800.0]) {
      await tester.pumpWidget(
        frame(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: SizedBox(
              width: width,
              child: const ReaderInfoRow(
                chapter: 'A long chapter title with many words',
                pages: '1200/2000',
                status: Text('12:00 100%'),
              ),
            ),
          ),
        ),
      );
      final left = tester.getRect(find.byType(MediaPill).first);
      final right = tester.getRect(find.byType(MediaPill).last);
      expect(left.right, lessThan(right.left));
      expect(
        tester.getRect(find.text('1200/2000')).right,
        lessThanOrEqualTo(left.right),
      );
    }
  });

  testWidgets('play stays centred with either neighbouring episode missing', (
    tester,
  ) async {
    var toggles = 0;
    var skips = 0;
    for (final first in [true, false]) {
      await tester.pumpWidget(
        frame(
          PlaybackButtons(
            playing: false,
            onToggle: () => toggles++,
            onNext: first ? () => skips++ : null,
            onPrevious: first ? null : () => skips++,
          ),
        ),
      );
      final play = find.byIcon(PhosphorIconsFill.play);
      expect(
        tester.getCenter(play).dx,
        tester.getCenter(find.byType(Scaffold)).dx,
      );
      await tester.tap(play);
      await tester.tap(
        find.byIcon(
          first ? PhosphorIconsFill.skipForward : PhosphorIconsFill.skipBack,
        ),
      );
    }
    expect((toggles, skips), (2, 2));
  });

  testWidgets('resume progress needs a known length and a valid position', (
    tester,
  ) async {
    var taps = 0;
    Future<void> show(int? total, VoidCallback? onTap) => tester.pumpWidget(
      frame(
        DetailProgressCard(
          video: true,
          description: 'Episode 4',
          position: 240,
          total: total,
          onTap: onTap,
        ),
      ),
    );
    await show(null, null);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.byIcon(PhosphorIconsRegular.caretRight), findsNothing);
    await show(480, () => taps++);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      0.5,
    );
    await tester.tap(find.text('Episode 4'));
    expect(taps, 1);
  });

  testWidgets('watched and downloaded are distinct on a compact tile', (
    tester,
  ) async {
    await tester.pumpWidget(
      frame(
        SizedBox(
          width: 64,
          child: EpisodeTile(
            EpisodeGridItem(
              label: '1024',
              watched: true,
              downloaded: true,
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.byIcon(PhosphorIconsRegular.check), findsOneWidget);
    expect(find.byIcon(PhosphorIconsRegular.downloadSimple), findsOneWidget);
    expect(find.text('1024'), findsOneWidget);
  });
}
