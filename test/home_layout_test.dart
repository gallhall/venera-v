import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/pages/home_page.dart';
import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);

  testWidgets('resume and details remain separate with large text', (
    tester,
  ) async {
    var details = 0;
    var resume = 0;
    Future<void> show(double? progress) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: SizedBox(
              width: 320,
              child: HomeResumeCard(
                title: 'A very long title that wraps on a small screen',
                source: 'A long source name',
                position: 'Chapter 64, page 8',
                progress: progress,
                heroID: 1,
                cover: null,
                isVideo: false,
                onDetails: () => details++,
                onResume: () => resume++,
              ),
            ),
          ),
        ),
      ),
    );
    await show(null);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await show(0.4);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      0.4,
    );
    await tester.tap(find.byIcon(PhosphorIconsRegular.bookOpen));
    expect(resume, 1);
    expect(details, 0);
    await tester.tap(find.byIcon(PhosphorIconsRegular.image));
    expect(details, 1);
  });

  testWidgets('wide resume card aligns both sections to the cover', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeResumeCard(
            title: 'Title',
            source: 'Source',
            position: 'Episode 1',
            progress: 0.3,
            heroID: 1,
            cover: null,
            isVideo: true,
            onDetails: () {},
            onResume: () {},
          ),
        ),
      ),
    );
    final cover = tester.getRect(find.byType(Hero));
    final bar = tester.getRect(find.byType(LinearProgressIndicator));
    final record = tester.getRect(find.text('Episode 1'));
    expect(tester.getTopLeft(find.text('Source')).dy, cover.top);
    expect(bar.bottom, cover.bottom);
    expect(bar.left, record.left);
    expect(bar.right, tester.getRect(find.byType(AppCard)).right - 28);
    expect(tester.getCenter(find.byIcon(PhosphorIconsFill.play)).dy, record.center.dy);
  });

  testWidgets('shortcut aligns updates without repeating the label', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 184,
            height: 96,
            child: HomeShortcut(
              icon: Icons.extension_outlined,
              label: 'Comic Source',
              count: 40,
              updates: 6,
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.byTooltip('Comic Source'), findsNothing);
    final badge = tester.getRect(find.byType(AppBadge));
    final count = tester.getRect(find.text('40'));
    expect(badge.center.dy, closeTo(count.center.dy, 0.1));
    expect(badge.right, tester.getRect(find.byType(AppCard)).right - 12);
    expect(badge.left - count.right, 8);
  });

  testWidgets('small shortcut keeps task controls and long press', (
    tester,
  ) async {
    var downloads = 0;
    var local = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(
              disableAnimations: true,
              textScaler: TextScaler.linear(1.5),
            ),
            child: SizedBox(
              width: 138,
              height: 114,
              child: HomeShortcut(
                icon: Icons.folder_outlined,
                label: 'Local',
                count: 1234,
                updates: 0,
                onTap: () => local++,
                taskCount: 4,
                onDownloads: () => downloads++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(PhosphorIconsRegular.arrowCircleDown));
    await tester.longPress(find.text('Local'));
    await tester.tap(find.text('Local'));
    expect(downloads, 2);
    expect(local, 1);
  });

  testWidgets('blur skips filters for zero strength or high contrast', (
    tester,
  ) async {
    for (final highContrast in [true, false]) {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(highContrast: highContrast),
            child: const Column(
              children: [
                BlurEffect(blur: 0, child: Text('flat')),
                BlurEffect(child: Text('overlay')),
              ],
            ),
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsNWidgets(highContrast ? 0 : 1));
    }
  });

  testWidgets('brief tile keeps all caption lines at large text scale', (
    tester,
  ) async {
    final settings = appdata.settings;
    for (final key in [
      'showHistoryStatusOnTile',
      'showFavoriteStatusOnTile',
      'comicDisplayMode',
    ]) {
      final old = settings[key];
      addTearDown(() => settings[key] = old);
      settings[key] = key == 'comicDisplayMode' ? 'brief' : false;
    }
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: SizedBox(
              width: 112,
              height: 175,
              child: ComicTile(
                comic: Comic(
                  'An unusually long title',
                  '',
                  '1',
                  null,
                  null,
                  'One|Two|Three',
                  'example',
                  null,
                  'EN',
                ),
              ),
            ),
          ),
        ),
      ),
    );
    for (final line in ['One', 'Two', 'Three']) {
      expect(find.text(line), findsOneWidget);
    }
  });

  testWidgets('resizing keeps the navigator stable during the rail animation', (
    tester,
  ) async {
    final key = GlobalKey<NavigatorState>();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(
      home: NaviPane(
        paneItems: [
          PaneItemEntry(label: 'A', icon: Icons.home, activeIcon: Icons.home),
          PaneItemEntry(label: 'B', icon: Icons.star, activeIcon: Icons.star),
        ],
        paneActions: const [],
        pageBuilder: (page) => Text('page $page'),
        observer: NaviObserver(),
        navigatorKey: key,
      ),
    ));
    await tester.pumpAndSettle();
    final hero = HeroControllerScope.of(key.currentContext!);
    tester.view.physicalSize = const Size(1440, 800);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final navigator = key.currentWidget;
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(key.currentWidget, same(navigator));
    }
    await tester.pumpAndSettle();
    expect(HeroControllerScope.of(key.currentContext!), same(hero));
    expect(find.text('page 0'), findsOneWidget);
    final nav = find.byKey(key);
    expect(tester.getTopLeft(nav).dx, 224);
    tester.view.physicalSize = const Size(1100, 800);
    await tester.pump();
    await tester.pump(AppDuration.layout ~/ 2);
    final mid = tester.getTopLeft(nav).dx;
    expect(mid, inExclusiveRange(72, 224));
    tester.view.physicalSize = const Size(1400, 800);
    await tester.pump();
    expect(tester.getTopLeft(nav).dx, closeTo(mid, 0.01));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(nav).dx, 224);
    tester.view.physicalSize = const Size(390, 800);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 165));
    expect(NaviPane.bottomBarHeight.value, inExclusiveRange(0, 64));
    await tester.pumpAndSettle();
    expect(NaviPane.bottomBarHeight.value, 64);
    expect(HeroControllerScope.of(key.currentContext!), same(hero));
  });

  testWidgets('bottom selection stretches, reverses smoothly and settles', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(
      home: NaviPane(
        paneItems: [
          PaneItemEntry(label: 'A', icon: Icons.home, activeIcon: Icons.home),
          PaneItemEntry(label: 'B', icon: Icons.star, activeIcon: Icons.star),
          PaneItemEntry(label: 'C', icon: Icons.menu, activeIcon: Icons.menu),
        ],
        paneActions: const [],
        pageBuilder: (page) => Text('page $page'),
        observer: NaviObserver(),
        navigatorKey: GlobalKey<NavigatorState>(),
      ),
    ));
    await tester.pumpAndSettle();
    Rect pill() => tester.getRect(find.byKey(const ValueKey('bottom-selection')));
    final home = pill();
    final star = find.byIcon(Icons.star).hitTestable();
    final resting = tester.getCenter(star);
    await tester.tap(find.byIcon(Icons.menu).hitTestable());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    final mid = pill();
    expect(mid.width, inExclusiveRange(home.width, home.width * 2));
    expect(mid.height, lessThan(home.height));
    expect(mid.center.dx, inExclusiveRange(home.center.dx, resting.dx));
    await tester.tap(find.byIcon(Icons.home).hitTestable());
    await tester.pump();
    expect(pill().center.dx, closeTo(mid.center.dx, 0.01));
    expect(pill().width, closeTo(mid.width, 0.01));
    await tester.pumpAndSettle();
    expect(pill(), home);
    await tester.tap(star);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    expect(tester.getCenter(star).dy, lessThan(resting.dy));
    await tester.pumpAndSettle();
    expect(tester.getCenter(star), resting);
    expect(pill().center, resting);
    expect(pill().size, home.size);
  });

  testWidgets('compact navigation supports keyboard selection', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: NaviPane(
          paneItems: [
            PaneItemEntry(label: 'A', icon: Icons.home, activeIcon: Icons.home),
            PaneItemEntry(label: 'B', icon: Icons.star, activeIcon: Icons.star),
          ],
          paneActions: const [],
          pageBuilder: (page) => Text('page $page'),
          observer: NaviObserver(),
          navigatorKey: GlobalKey<NavigatorState>(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('page 1'), findsOneWidget);
    for (final width in [600.0, 601.0, 1300.0, 1301.0, 320.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpAndSettle();
      expect(find.text('page 1'), findsOneWidget);
      expect(NaviPane.bottomBarHeight.value, width > 600 ? 0 : 64);
    }
  });
}
