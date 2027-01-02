import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/pages/bangumi/download_source_widgets.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);
  setUp(() {
    final old = appdata.settings['language'];
    appdata.settings['language'] = 'en-US';
    addTearDown(() => appdata.settings['language'] = old);
  });

  testWidgets(
    'only the exact playing title precedes matches and failed sources',
    (tester) async {
      const active = (sourceKey: 'one', id: '42');
      const comics = [
        Comic('Other', '', '42', null, null, '', 'two', null, null),
        Comic('Same source', '', '41', null, null, '', 'one', null, null),
        Comic('Active', '', '42', null, null, '', 'one', null, null),
      ];
      Comic? picked;
      var retries = 0;
      Future<void> render({bool failed = false}) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OnlineDownloadResults(
              candidates: comics,
              playbackSource: active,
              detailErrors: {if (failed) active: 'No episodes'},
              errors: [
                (
                  source: 'Unavailable',
                  message: 'Unavailable: HTTP 404',
                  onRetry: () => retries++,
                ),
              ],
              onPick: (comic) => picked = comic,
              settled: true,
            ),
          ),
        ),
      );
      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      await render();
      expect(find.text('Playing'), findsOneWidget);
      expect(top('Active'), lessThan(top('Other')));
      expect(top('Other'), lessThan(top('Same source')));
      expect(top('Same source'), lessThan(top('Unavailable')));
      await tester.tap(find.text('Active'));
      expect(picked, same(comics.last));
      await tester.tap(find.byTooltip('Retry'));
      expect(retries, 1);
      await render(failed: true);
      expect(find.text('Playing'), findsNothing);
      expect(top('Active\nNo episodes'), greaterThan(top('Same source')));
      picked = null;
      await tester.tap(find.byTooltip('Retry').last);
      expect(retries, 2);
      expect(picked, isNull);
      await tester.tap(find.byTooltip('Retry').first);
      expect(picked, same(comics.last));
      await render();
      expect(top('Active'), lessThan(top('Other')));
    },
  );

  testWidgets(
    'source menu marks current mode and changes only on a different choice',
    (tester) async {
      final choices = <bool>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(
              actions: [DownloadModeMenu(online: true, onChanged: choices.add)],
            ),
          ),
        ),
      );
      final button = find.byType(DownloadModeMenu);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer();
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(button));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.byType(Tooltip), findsNothing);
      expect(find.text('Data sources'), findsNothing);
      double turns() => tester
          .widget<AnimatedRotation>(
            find.descendant(
              of: button,
              matching: find.byType(AnimatedRotation),
            ),
          )
          .turns;
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(turns(), 0.5);
      expect(
        tester.getTopRight(find.byType(MenuItemButton).first).dx,
        closeTo(tester.getTopRight(button).dx, 1),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(turns(), 0);
      expect(find.byIcon(PhosphorIconsRegular.check), findsNothing);
      for (final label in ['Online', 'BT resources']) {
        await tester.tap(find.byType(DownloadModeMenu));
        await tester.pumpAndSettle();
        expect(find.byIcon(PhosphorIconsRegular.check), findsOneWidget);
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }
      expect(choices, [false]);
    },
  );
}
