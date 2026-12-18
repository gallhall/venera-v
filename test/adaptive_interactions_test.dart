import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);
  setUp(() {
    final previous = appdata.settings['language'];
    appdata.settings['language'] = 'en-US';
    addTearDown(() => appdata.settings['language'] = previous);
  });
  Widget frame(ValueChanged<BuildContext> open) => MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => open(context),
          child: const Text('Open'),
        ),
      ),
    ),
  );

  testWidgets('pointer menu opens without preselecting the first action', (tester) async {
    var deleted = false;
    await tester.pumpWidget(frame((context) => showMenuX(context, const Offset(100, 100), [
      MenuEntry.delete(context, requiresConfirmation: true, onClick: () => deleted = true),
    ])));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final row = find.ancestor(of: find.text('Delete'), matching: find.byType(InkWell)).first;
    expect(tester.widget<InkWell>(row).focusNode!.hasFocus, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(deleted, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(tester.widget<InkWell>(row).focusNode!.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(deleted, isTrue);
  });

  testWidgets('desktop actions wrap, reveal focused rows and dismiss safely', (
    tester,
  ) async {
    final chosen = <int>[];
    await tester.pumpWidget(
      frame(
        (context) => showMenuX(context, const Offset(795, 590), [
          for (int i = 0; i < 30; i++)
            MenuEntry(
              section: i == 0 ? 'Group' : null,
              text: 'Action $i',
              onClick: () => chosen.add(i),
            ),
        ]),
      ),
    );
    Future<void> key(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await key(LogicalKeyboardKey.arrowUp);
    expect(find.text('Action 29').hitTestable(), findsOneWidget);
    await key(LogicalKeyboardKey.arrowDown);
    expect(find.text('Action 0').hitTestable(), findsOneWidget);
    await key(LogicalKeyboardKey.end);
    await key(LogicalKeyboardKey.enter);
    expect(chosen, [29]);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await key(LogicalKeyboardKey.escape);
    expect(find.text('Action 0'), findsNothing);
    expect(chosen, [29]);
  });

  testWidgets(
    'a long picker builds only visible matches and never submits an ambiguous filter',
    (tester) async {
      int? result;
      await tester.pumpWidget(
        frame((context) async {
          result = await showSidePicker<int>(
            context,
            title: 'Episodes',
            options: {for (var i = 1; i <= 1000; i++) i: 'Episode $i'},
          );
        }),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(OptionRow).evaluate().length, lessThan(100));
      await tester.enterText(find.byType(TextField), 'Episode 1');
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(find.widgetWithText(OptionRow, 'Episode 1'), findsOneWidget);
      await tester.tap(find.text('Episode 10'));
      await tester.pumpAndSettle();
      expect(result, 10);
    },
  );

  for (final side in [true, false]) {
    for (final width in [360.0, 980.0]) {
      testWidgets(
        'picker side=$side width=$width filters labels and retains keys',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, 680);
          addTearDown(tester.view.resetViewInsets);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final options = {for (int i = 1; i <= 60; i++) i * 2: 'Episode $i'};
          int? selected;
          await tester.pumpWidget(
            frame((context) async {
              selected = await (side
                  ? showSidePicker<int>(
                      context,
                      title: 'Episodes',
                      options: options,
                      selected: 110,
                    )
                  : showOptionsSheet<int>(
                      context,
                      title: 'Episodes',
                      options: options,
                      selected: 110,
                    ));
            }),
          );
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          expect(find.text('Episode 55').hitTestable(), findsOneWidget);
          final field = find.byType(TextField);
          final focus = tester.widget<TextField>(field).focusNode!;
          Future<void> findShortcut(LogicalKeyboardKey modifier) async {
            await tester.sendKeyDownEvent(modifier);
            await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
            await tester.sendKeyUpEvent(modifier);
            await tester.pumpAndSettle();
            expect(focus.hasFocus, isTrue);
          }

          await findShortcut(LogicalKeyboardKey.controlLeft);
          await tester.tapAt(
            tester.getCenter(find.text('Episodes')),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pumpAndSettle();
          expect(focus.hasFocus, isFalse);
          await findShortcut(LogicalKeyboardKey.controlLeft);
          await tester.enterText(field, 'xxx');
          await tester.pumpAndSettle();
          for (final modifier in [
            LogicalKeyboardKey.controlLeft,
            LogicalKeyboardKey.metaLeft,
          ]) {
            await tester.tapAt(
              tester.getCenter(find.text('No results found')),
              kind: PointerDeviceKind.mouse,
            );
            await tester.pumpAndSettle();
            expect(focus.hasFocus, isFalse);
            await findShortcut(modifier);
            expect(
              tester.widget<TextField>(field).controller!.selection,
              const TextSelection(baseOffset: 0, extentOffset: 3),
            );
          }
          tester.view.viewInsets = const FakeViewPadding(bottom: 300);
          await tester.pumpAndSettle();
          expect(find.text('No results found'), findsOneWidget);
          await tester.tap(find.byTooltip('Clear'));
          await tester.pumpAndSettle();
          expect(find.text('Episode 55').hitTestable(), findsOneWidget);
          await tester.enterText(field, ' EPISODE 49 ');
          await tester.pumpAndSettle();
          expect(
            tester.getBottomLeft(find.text('Episode 49')).dy,
            lessThan(381),
          );
          await tester.testTextInput.receiveAction(TextInputAction.search);
          await tester.pumpAndSettle();
          expect(selected, 98);
          expect(field, findsNothing);
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          final handled = await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          expect(handled, isFalse);
        },
      );
    }
  }

  testWidgets(
    'loading grid adapts density without animations or individual semantics',
    (tester) async {
      final old = appdata.settings['comicDisplayMode'];
      addTearDown(() => appdata.settings['comicDisplayMode'] = old);
      for (final mode in ['brief', 'detailed']) {
        appdata.settings['comicDisplayMode'] = mode;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(
                  disableAnimations: true,
                  textScaler: TextScaler.linear(1.5),
                ),
                child: SizedBox(
                  width: 320,
                  child: ComicGridPlaceholder(key: ValueKey(mode)),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('Loading'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
