import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/app_page_route.dart';

void main() {
  testWidgets('reduced motion keeps page content stationary', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    const page = ValueKey('reduced-motion-page');
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigator,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: const Scaffold(),
    ));
    navigator.currentState!.push(AppPageRoute<void>(
      builder: (_) => const Scaffold(key: page),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getTopLeft(find.byKey(page)), Offset.zero);
    await tester.pumpAndSettle();
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.byKey(page), findsNothing);
  }, skip: Platform.isAndroid);

  testWidgets(
    'Windows page navigation keeps the slide and loading indicator',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      const home = ValueKey('home');
      const details = ValueKey('details');
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: const Scaffold(key: home),
        ),
      );

      navigator.currentState!.push(
        AppPageRoute<void>(
          builder: (_) => const Scaffold(
            key: details,
            body: Center(child: CircularProgressIndicator()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final progress = find.byType(CircularProgressIndicator);
      expect(progress, findsOneWidget);
      expect(tester.getTopLeft(find.byKey(details)).dx, greaterThan(0));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester.getRect(find.byKey(details)),
        tester.getRect(find.byType(Navigator)),
      );

      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.byKey(details), findsNothing);
      expect(tester.getTopLeft(find.byKey(home)), Offset.zero);
    },
    skip: !Platform.isWindows,
  );
}
