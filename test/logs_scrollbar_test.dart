import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await AppTranslation.init();
  });

  testWidgets('AppScrollBar maps reverse scroll positions from bottom to top', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            height: 200,
            child: AppScrollBar(
              controller: controller,
              persistent: true,
              reverse: true,
              child: ListView.builder(
                controller: controller,
                reverse: true,
                itemCount: 30,
                itemBuilder: (_, index) => SizedBox(
                  height: 40,
                  child: Text('Row $index'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    double thumbTop() =>
        tester.widget<Positioned>(find.byType(Positioned).last).top!;

    final bottomTop = thumbTop();
    expect(bottomTop, greaterThan(100));

    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(thumbTop(), closeTo(0, 0.5));

    controller.jumpTo(controller.position.maxScrollExtent / 2);
    await tester.pumpAndSettle();
    expect(thumbTop(), closeTo(bottomTop / 2, 1.0));
  });

  testWidgets('LogsPage keeps a single ScrollController across rebuilds', (
    tester,
  ) async {
    Log.clear();
    for (var i = 0; i < 40; i++) {
      Log.info('Test', 'Entry $i');
    }
    addTearDown(Log.clear);

    await tester.pumpWidget(
      const MaterialApp(home: LogsPage()),
    );
    await tester.pumpAndSettle();

    final firstList = tester.widget<ListView>(find.byType(ListView));
    final firstController = firstList.controller!;
    firstController.jumpTo(200);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Filter'));
    await tester.pumpAndSettle();

    final secondList = tester.widget<ListView>(find.byType(ListView));
    expect(secondList.controller, same(firstController));
    expect(firstController.offset, 200);
  });
}
