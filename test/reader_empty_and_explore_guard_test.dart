import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/custom_slider.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/global_state.dart';
import 'package:venera/pages/explore_page.dart';
import 'package:venera/pages/reader/reader.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await AppTranslation.init();
  });

  group('calcReaderMaxPage', () {
    test('returns at least 1 when images is null or empty', () {
      expect(
        calcReaderMaxPage(null, imagesPerPage: 1, singleFirstPage: false),
        1,
      );
      expect(
        calcReaderMaxPage(const [], imagesPerPage: 1, singleFirstPage: false),
        1,
      );
      expect(
        calcReaderMaxPage(const [], imagesPerPage: 2, singleFirstPage: false),
        1,
      );
      expect(
        calcReaderMaxPage(const [], imagesPerPage: 2, singleFirstPage: true),
        1,
      );
    });

    test('computes multi-page bounds accurately for single and spread modes', () {
      expect(
        calcReaderMaxPage(['1'], imagesPerPage: 1, singleFirstPage: false),
        1,
      );
      expect(
        calcReaderMaxPage(['1'], imagesPerPage: 2, singleFirstPage: true),
        1,
      );
      expect(
        calcReaderMaxPage(
          ['1', '2', '3', '4', '5'],
          imagesPerPage: 2,
          singleFirstPage: false,
        ),
        3,
      );
      expect(
        calcReaderMaxPage(
          ['1', '2', '3', '4'],
          imagesPerPage: 2,
          singleFirstPage: true,
        ),
        3,
      );
    });
  });

  group('CustomSlider single-page and discrete guards', () {
    testWidgets('disables dragging without throwing when max <= min and divisions is null',
        (tester) async {
      var changed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                Expanded(
                  child: CustomSlider(
                    min: 1,
                    max: 1,
                    value: 1,
                    divisions: null,
                    onChanged: null,
                    focusNode: FocusNode(),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(CustomSlider), warnIfMissed: false);
      await tester.pump();
      expect(changed, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('handles 2-page comic with divisions = 1', (tester) async {
      double? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              child: CustomSlider(
                min: 1,
                max: 2,
                value: 1,
                divisions: 1,
                onChanged: (v) => selected = v,
                focusNode: FocusNode(),
              ),
            ),
          ),
        ),
      );

      final box = tester.getRect(find.byType(CustomSlider));
      await tester.tapAt(Offset(box.right - 30, box.center.dy));
      await tester.pump();
      expect(selected, 2.0);
      expect(tester.takeException(), isNull);
    });
  });

  group('ExplorePage missing child state guard', () {
    test('GlobalState.findOrNull returns null instead of throwing', () {
      expect(GlobalState.findOrNull<State>('missing_explore_page_id'), isNull);
    });

    testWidgets('onNaviItemTapped and refresh do not throw when _SingleExplorePageState is unregistered',
        (tester) async {
      final oldExplorePages = appdata.settings['explore_pages'];
      final oldBangumiExplore = appdata.settings['showBangumiTrendingInExplore'];
      appdata.settings['explore_pages'] = <String>[];
      appdata.settings['showBangumiTrendingInExplore'] = false;

      addTearDown(() {
        appdata.settings['explore_pages'] = oldExplorePages;
        appdata.settings['showBangumiTrendingInExplore'] = oldBangumiExplore;
      });

      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          home: NaviPane(
            initialPage: 2,
            paneItems: [
              PaneItemEntry(label: '0', icon: Icons.home, activeIcon: Icons.home),
              PaneItemEntry(label: '1', icon: Icons.star, activeIcon: Icons.star),
              PaneItemEntry(
                label: 'Explore',
                icon: Icons.explore,
                activeIcon: Icons.explore,
              ),
            ],
            paneActions: const [],
            pageBuilder: (page) =>
                page == 2 ? const ExplorePage() : Text('page $page'),
            observer: NaviObserver(),
            navigatorKey: navKey,
          ),
        ),
      );
      await tester.pump();

      // Simulate an active explore tab whose _SingleExplorePageState is not
      // registered in GlobalState (e.g. off-screen or unmounted TabBarView child).
      final exploreState = tester.state(find.byType(ExplorePage)) as dynamic;
      exploreState.pages = ['UnregisteredExplorePage'];

      // Calling refresh & onNaviItemTapped when child state is absent must be safe.
      exploreState.refresh();
      exploreState.onNaviItemTapped(2);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
