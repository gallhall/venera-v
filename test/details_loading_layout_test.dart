import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';

void main() {
  for (final width in [800.0, 1600.0]) {
    testWidgets('loading and loaded posters align at width $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      Future<void> show(Widget body) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                size: Size(width, 700),
                textScaler: const TextScaler.linear(1.25),
              ),
              child: body,
            ),
          ),
        ),
      );

      final poster = find.byType(PosterHeader);
      final cover = find.byType(Hero);
      await show(
        const DetailsLoadingView(title: 'Example', coverHeroTag: 'cover'),
      );
      final loadingBounds = tester.getRect(poster);
      final loadingCover = tester.getRect(cover);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.getSize(find.byType(FloatingDetailsAppBar)).width, width);

      await show(
        const CustomScrollView(
          slivers: [
            SliverAppContentWidth(
              sliver: SliverToBoxAdapter(
                child: PosterHeader(
                  topInset: 70,
                  cover: Hero(tag: 'cover', child: SizedBox.expand()),
                  title: Text('Example'),
                ),
              ),
            ),
          ],
        ),
      );
      expect(loadingBounds, tester.getRect(poster));
      expect(loadingCover, tester.getRect(cover));
    });
  }
}
