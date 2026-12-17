import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app_page_route.dart';

class _AndroidRoute extends AppPageRoute<void> {
  _AndroidRoute(String label)
    : super(builder: (_) => Scaffold(body: Text(label)));

  @override
  bool get usesPredictiveBack => true;
}

void main() {
  testWidgets('only the visible navigator accepts predictive back', (
    tester,
  ) async {
    final outer = GlobalKey<NavigatorState>();
    final inner = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: outer,
        home: Navigator(
          key: inner,
          onGenerateRoute: (_) => _AndroidRoute('home'),
        ),
      ),
    );
    final details = _AndroidRoute('details');
    inner.currentState!.push(details);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final page = find.text('details');
    final x = tester.getTopLeft(page).dx;
    expect(x, inExclusiveRange(0, tester.getSize(find.byKey(inner)).width));
    for (final fade in tester.widgetList<FadeTransition>(
      find.ancestor(of: page, matching: find.byType(FadeTransition)),
    )) {
      expect(fade.opacity.value, 1);
    }
    await tester.pumpAndSettle();
    Future<void> send(String method, [double progress = 0]) async {
      const channel = SystemChannels.backGesture;
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          MethodCall(method, {
            'touchOffset': [1 + progress * 300, 200],
            'progress': progress,
            'swipeEdge': 0,
          }),
        ),
        null,
      );
      await tester.pump();
    }

    showDialog<void>(
      context: inner.currentContext!,
      builder: (_) => const AlertDialog(title: Text('dialog')),
    );
    await tester.pumpAndSettle();
    await send('startBackGesture');
    expect(inner.currentState!.userGestureInProgress, isFalse);
    await send('commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('dialog'), findsNothing);
    expect(details.isCurrent, isTrue);

    outer.currentState!.push(_AndroidRoute('outer'));
    await tester.pumpAndSettle();
    await send('startBackGesture');
    expect(outer.currentState!.userGestureInProgress, isTrue);
    expect(inner.currentState!.userGestureInProgress, isFalse);
    await send('commitBackGesture');
    await tester.pumpAndSettle();
    expect(details.isCurrent, isTrue);

    await send('startBackGesture');
    await send('updateBackGestureProgress', 0.4);
    expect(details.animation!.value, closeTo(0.6, 0.001));
    await send('cancelBackGesture');
    await tester.pumpAndSettle();
    expect(details.animation!.value, 1);
    expect(details.isCurrent, isTrue);
    await send('startBackGesture');
    await send('updateBackGestureProgress', 0.7);
    await send('commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(inner.currentState!.canPop(), isFalse);
  });
}
