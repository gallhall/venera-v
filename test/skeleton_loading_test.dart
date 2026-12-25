import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  testWidgets('SkeletonScope shares a single animation and stops when inactive', (
    tester,
  ) async {
    Animation<double>? a1;
    Animation<double>? a2;

    Widget build(bool active) => MaterialApp(
      home: Scaffold(
        body: SkeletonScope(
          active: active,
          child: Column(
            children: [
              Builder(
                builder: (context) {
                  a1 = SkeletonScope.maybeOf(context);
                  return const SkeletonBox(width: 120, height: 16);
                },
              ),
              Builder(
                builder: (context) {
                  a2 = SkeletonScope.maybeOf(context);
                  return const SkeletonBox(width: 80, height: 16);
                },
              ),
            ],
          ),
        ),
      ),
    );

    await tester.pumpWidget(build(true));
    expect(a1, isNotNull);
    expect(identical(a1, a2), isTrue);
    expect((a1 as AnimationController).isAnimating, isTrue);

    await tester.pumpWidget(build(false));
    expect(a1, isNull);
    expect(a2, isNull);
  });

  testWidgets('SkeletonScope respects disableAnimations', (tester) async {
    Animation<double>? anim;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: SkeletonScope(
              active: true,
              child: Builder(
                builder: (context) {
                  anim = SkeletonScope.maybeOf(context);
                  return const SkeletonBox(width: 100, height: 20);
                },
              ),
            ),
          ),
        ),
      ),
    );
    expect(anim, isNull);
  });

  testWidgets('SkeletonReveal fades in once after loading transitions to false', (
    tester,
  ) async {
    Widget build(bool loading) => MaterialApp(
      home: Scaffold(
        body: SkeletonScope(
          active: loading,
          child: SkeletonReveal(
            loading: loading,
            placeholder: const SkeletonBox(
              key: ValueKey('placeholder'),
              width: 120,
              height: 16,
            ),
            child: const Text('Loaded content'),
          ),
        ),
      ),
    );

    await tester.pumpWidget(build(true));
    expect(find.byKey(const ValueKey('placeholder')), findsOneWidget);
    expect(find.text('Loaded content'), findsNothing);

    await tester.pumpWidget(build(false));
    expect(find.text('Loaded content'), findsOneWidget);
    final fade = tester.widget<FadeTransition>(
      find.descendant(
        of: find.byType(SkeletonReveal),
        matching: find.byType(FadeTransition),
      ),
    );
    expect(fade.opacity.value, 0.0);

    await tester.pump(const Duration(milliseconds: 90));
    expect(fade.opacity.value, greaterThan(0.0));
    expect(fade.opacity.value, lessThan(1.0));

    await tester.pumpAndSettle();
    expect(fade.opacity.value, 1.0);
  });

  testWidgets('ActionPill and DetailActions hide spinner when disabled during load', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DetailActions(
            compact: true,
            loading: true,
            showLoadingIndicator: false,
            startLabel: 'Play',
            onStart: () => tapped = true,
            onDownload: () => tapped = true,
            actions: [
              ActionPill(
                icon: const Icon(Icons.play_arrow),
                text: 'Play',
                isLoading: true,
                showLoadingIndicator: false,
                onPressed: () => tapped = true,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    expect(find.text('Play'), findsNWidgets(2));
    await tester.tap(find.byType(ActionPill));
    await tester.tap(find.widgetWithText(FilledButton, 'Play'));
    expect(tapped, isFalse);
  });

  testWidgets('Detail skeletons adapt to dark and light theme without overflow', (
    tester,
  ) async {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      for (final width in [360.0, 1280.0]) {
        await tester.binding.setSurfaceSize(Size(width, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness, useMaterial3: true),
            home: const Scaffold(
              body: SkeletonScope(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      DescriptionSkeleton(),
                      InformationSkeleton(),
                      EpisodesSkeleton(),
                      SourceCardSkeleton(),
                      SourceResultTileSkeleton(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        final (base, highlight) = SkeletonBox.colorsOf(
          tester.element(find.byType(DescriptionSkeleton)),
        );
        expect(base, isNot(equals(Colors.white)));
        expect(highlight, isNot(equals(Colors.white)));
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
