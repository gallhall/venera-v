import 'dart:async';
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/bangumi/bangumi.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/foundation/log.dart';
import 'bangumi_search_page.dart';
import 'bangumi_subject_page.dart';
import 'package:venera/utils/translations.dart';

const _weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];

/// The anime of [day] with those the user is watching first.
List<BangumiSubject> _sorted(List<BangumiSubject> day, Set<int> watching) {
  return [
    ...day.where((s) => watching.contains(s.id)),
    ...day.where((s) => !watching.contains(s.id)),
  ];
}

/// Shared cover presentation for full-page Bangumi grids.
class BangumiGridCover extends StatefulWidget {
  const BangumiGridCover({
    super.key,
    required this.subject,
    this.watching = false,
  });

  final BangumiSubject subject;
  final bool watching;

  @override
  State<BangumiGridCover> createState() => _BangumiGridCoverState();
}

class _BangumiGridCoverState extends State<BangumiGridCover> {
  final heroID = nextBangumiCoverHeroID();
  BangumiSubject get subject => widget.subject;
  bool get watching => widget.watching;

  @override
  Widget build(BuildContext context) {
    return CoverButton.captioned(
      label: subject.displayName,
      onTap: () => context.to(
        () => BangumiSubjectPage(
          subjectId: subject.id,
          preview: subject,
          heroID: heroID,
          initialCover: subject.image,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Hero(
              tag: 'cover$heroID',
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: ColoredBox(
                  color: context.colorScheme.surfaceContainerHigh,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (subject.image.isNotEmpty)
                        AnimatedImage(
                          image: CachedImageProvider(subject.image),
                          width: double.infinity,
                          height: double.infinity,
                          fit: BoxFit.cover,
                        ),
                      if (watching)
                        Positioned(
                          left: 4,
                          top: 4,
                          child: AppBadge(
                            'Currently watching'.tl,
                            highlighted: true,
                          ),
                        ),
                      if (subject.score > 0)
                        Positioned(
                          right: 4,
                          bottom: 4,
                          child: AppBadge(subject.score.toStringAsFixed(1)),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            keepLastWordTogether(subject.displayName),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: ts.s12,
            strutStyle: _coverTitleStrut,
          ).fixHeight(
            MediaQuery.textScalerOf(context).scale(_coverTitleHeight),
          ),
        ],
      ),
    );
  }
}

/// The anime airing this season on Bangumi, by weekday.
class BangumiCalendarPage extends StatefulWidget {
  const BangumiCalendarPage({super.key});

  @override
  State<BangumiCalendarPage> createState() => _BangumiCalendarPageState();
}

class _BangumiCalendarPageState extends State<BangumiCalendarPage>
    with SingleTickerProviderStateMixin {
  late final controller = TabController(
    length: 7,
    vsync: this,
    initialIndex: DateTime.now().weekday - 1,
  );

  List<List<BangumiSubject>>? calendar;

  Set<int> watching = {};

  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> load({bool refresh = false}) async {
    setState(() => error = null);
    try {
      var calendar = await BangumiManager().calendar(refresh: refresh);
      if (mounted) {
        setState(() => this.calendar = calendar);
      }
    } catch (e, s) {
      Log.error('Bangumi', 'Failed to load the calendar: $e', s);
      if (mounted) {
        setState(() => error = e.toString());
      }
      return;
    }
    try {
      var watching = await BangumiManager().watching(refresh: refresh);
      if (mounted) {
        setState(() => this.watching = watching);
      }
    } catch (e) {
      Log.warning('Bangumi', 'Failed to load the anime being watched: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    var calendar = this.calendar;
    if (error != null) {
      body = AppErrorView(
        message: error!,
        retry: () => load(refresh: true),
        withAppbar: false,
      );
    } else if (calendar == null) {
      body = const AppLoadingView();
    } else {
      body = Column(
        children: [
          AppTabBar(
            controller: controller,
            tabs: [
              for (var i = 0; i < 7; i++)
                Tab(
                  key: Key(_weekdays[i]),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (i == DateTime.now().weekday - 1) ...[
                        Icon(
                          PhosphorIconsRegular.calendar,
                          size: 16,
                          color: context.colorScheme.primary,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Text(_weekdays[i].tl),
                    ],
                  ),
                ),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: controller,
              children: [
                for (var day in calendar) buildDay(_sorted(day, watching)),
              ],
            ),
          ),
        ],
      );
    }
    return Scaffold(
      appBar: Appbar(
        title: Text("Airing Schedule".tl),
        actions: [
          IconButton(
            icon: const Icon(PhosphorIconsRegular.magnifyingGlass),
            tooltip: 'Search anime on Bangumi'.tl,
            onPressed: () => context.to(() => const BangumiSearchPage()),
          ),
          IconButton(
            icon: const Icon(PhosphorIconsRegular.arrowClockwise),
            tooltip: "Refresh".tl,
            onPressed: () => load(refresh: true),
          ),
        ],
      ),
      body: AppContentWidth(child: body),
    );
  }

  Widget buildDay(List<BangumiSubject> day) {
    if (day.isEmpty) {
      return AppEmptyView.inline("Nothing airing".tl);
    }
    return GridView.builder(
      padding: EdgeInsets.fromLTRB(16, 8, 16, context.padding.bottom + 8),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 140,
        childAspectRatio: 0.56,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
      ),
      itemCount: day.length,
      itemBuilder: (context, index) => BangumiGridCover(
        subject: day[index],
        watching: watching.contains(day[index].id),
      ),
    );
  }
}

bool get isHomeBangumiCalendarShown =>
    appdata.settings['showBangumiCalendar'] != false &&
    ComicSource.enabled().any((s) => s.isVideoSource);

/// Two lines of 12sp cover title. The strut fixes the line height: CJK
/// fallback fonts are taller than Roboto, and a box sized for Roboto cut off
/// the bottom of the second line.
final _coverTitleStrut = StrutStyle.fromTextStyle(
  ts.s12,
  height: 1.4,
  forceStrutHeight: true,
);
const _coverTitleHeight = 12 * 1.4 * 2;

/// Today's anime on the home page, for users with video sources.
class BangumiCalendarWidget extends StatefulWidget {
  const BangumiCalendarWidget({
    super.key,
    this.onCountChanged,
    this.loadCalendar,
  });

  final ValueChanged<int>? onCountChanged;
  final Future<List<List<BangumiSubject>>> Function()? loadCalendar;

  @override
  State<BangumiCalendarWidget> createState() => _BangumiCalendarWidgetState();
}

class _BangumiCalendarWidgetState extends State<BangumiCalendarWidget>
    with WidgetsBindingObserver {
  Timer? _midnight;
  DateTime _day = DateUtils.dateOnly(DateTime.now());
  bool _loading = false;

  void _checkDay() {
    _midnight?.cancel();
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(next.difference(now), _checkDay);
    if (DateUtils.isSameDay(now, _day)) return;
    setState(() {
      _day = DateUtils.dateOnly(now);
      today = null;
      error = null;
    });
    if (isShown) load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkDay();
  }

  List<BangumiSubject>? today;

  Set<int> watching = {};

  String? error;

  bool get isShown => isHomeBangumiCalendarShown;

  String get _todayStorageKey =>
      'home.bangumiCalendar.today.${_day.year}-${_day.month}-${_day.day}';

  String _watchingStorageKey(String? user) =>
      'home.bangumiCalendar.watching.${user ?? ''}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkDay();
    final storage = PageStorage.maybeOf(context);
    final cachedToday = storage?.readState(context, identifier: _todayStorageKey);
    if (cachedToday is List<BangumiSubject>) {
      today = cachedToday;
      Future.microtask(() {
        if (mounted) widget.onCountChanged?.call(cachedToday.length);
      });
    }
    final user = BangumiManager().isLoggedIn
        ? BangumiManager().user?.username
        : null;
    final cachedWatching = storage?.readState(
      context,
      identifier: _watchingStorageKey(user),
    );
    if (cachedWatching is Set<int>) {
      watching = cachedWatching;
      watchingOf = user;
    }
    appdata.settings.addListener(onSettingsChanged);
    ComicSourceManager().addListener(onSettingsChanged);
    BangumiManager().addListener(onAccountChanged);
    if (isShown) {
      load();
    }
  }

  @override
  void dispose() {
    _midnight?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    appdata.settings.removeListener(onSettingsChanged);
    ComicSourceManager().removeListener(onSettingsChanged);
    BangumiManager().removeListener(onAccountChanged);
    super.dispose();
  }

  void onSettingsChanged() {
    if (!mounted) {
      return;
    }
    setState(() {});
    if (isShown && today == null && error == null) {
      load();
    }
  }

  /// The user the anime being watched were loaded for.
  String? watchingOf;

  void onAccountChanged() {
    var user = BangumiManager().isLoggedIn
        ? BangumiManager().user?.username
        : null;
    if (!mounted || user == watchingOf) {
      return;
    }
    setState(() => watching = {});
    if (today != null) {
      loadWatching();
    }
  }

  Future<void> loadWatching() async {
    var manager = BangumiManager();
    var user = manager.isLoggedIn ? manager.user?.username : null;
    watchingOf = user;
    try {
      var watching = await manager.watching();
      // Not for an account logged out of meanwhile.
      if (mounted && watchingOf == user) {
        PageStorage.maybeOf(context)?.writeState(
          context,
          watching,
          identifier: _watchingStorageKey(user),
        );
        setState(() => this.watching = watching);
      }
    } catch (e) {
      Log.warning('Bangumi', 'Failed to load the anime being watched: $e');
    }
  }

  Future<void> load() async {
    if (_loading) return;
    _loading = true;
    try {
      var calendar =
          await (widget.loadCalendar ?? BangumiManager().calendar)();
      var day = calendar[_day.weekday - 1];
      if (mounted) {
        PageStorage.maybeOf(context)?.writeState(
          context,
          day,
          identifier: _todayStorageKey,
        );
        setState(() => today = day);
        widget.onCountChanged?.call(day.length);
      }
    } catch (e) {
      Log.warning('Bangumi', 'Failed to load the calendar: $e');
      if (mounted) {
        setState(() => error = e.toString());
      }
      return;
    } finally {
      _loading = false;
    }
    await loadWatching();
  }

  @override
  Widget build(BuildContext context) {
    if (!isShown) {
      return const SliverToBoxAdapter();
    }
    var today = this.today;
    return SliverToBoxAdapter(
      child: SectionCard(
        icon: PhosphorIconsRegular.calendarBlank,
        title: 'Airing Schedule'.tl,
        collapseKey: 'home_bangumi_calendar',
        onTap: () => context.to(() => const BangumiCalendarPage()),
        leadingActions: [
          const SizedBox(width: 8),
          AppBadge(_weekdays[_day.weekday - 1].tl),
        ],
        actions: [
          IconButton(
            icon: const Icon(PhosphorIconsRegular.magnifyingGlass),
            tooltip: 'Search anime on Bangumi'.tl,
            onPressed: () => context.to(() => const BangumiSearchPage()),
          ),
        ],
        bodyPadding: EdgeInsets.zero,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (error != null)
              AppErrorView.inline(
                message: error!,
                retry: () {
                  setState(() => error = null);
                  load();
                },
              )
            else if (today == null)
              const SizedBox(
                height: 168,
                child: AppLoadingView(),
              ).paddingHorizontal(8).paddingTop(8).paddingBottom(12)
            else if (today.isNotEmpty)
              // Same frame as the Local section: covers start under the
              // divider's 16dp inset, a gap below it, clipped inside the card.
              SizedBox(
                height: 168,
                child: HorizontalCoverList(
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    children: [
                      for (var subject in _sorted(today, watching))
                        SizedBox(
                          width: 88,
                          child: _HomeSubjectCover(
                            subject: subject,
                            watching: watching.contains(subject.id),
                          ),
                        ).paddingHorizontal(4),
                    ],
                  ),
                ),
              ).paddingHorizontal(8).paddingTop(8).paddingBottom(12)
            else
              AppEmptyView.inline('Nothing airing'.tl),
          ],
        ),
      ),
    );
  }
}

/// Home covers use an ink overlay above the image and theme-based score badges.
class _HomeSubjectCover extends StatefulWidget {
  const _HomeSubjectCover({required this.subject, required this.watching});

  final BangumiSubject subject;
  final bool watching;

  @override
  State<_HomeSubjectCover> createState() => __HomeSubjectCoverState();
}

class __HomeSubjectCoverState extends State<_HomeSubjectCover> {
  final heroID = nextBangumiCoverHeroID();
  BangumiSubject get subject => widget.subject;
  bool get watching => widget.watching;

  @override
  Widget build(BuildContext context) {
    return CoverButton.captioned(
      label: subject.displayName,
      onTap: () => context.to(
        () => BangumiSubjectPage(
          subjectId: subject.id,
          preview: subject,
          heroID: heroID,
          initialCover: subject.image,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Hero(
              tag: 'cover$heroID',
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                child: ColoredBox(
                  color: context.colorScheme.surfaceContainerHigh,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (subject.image.isNotEmpty)
                        AnimatedImage(
                          image: CachedImageProvider(subject.image),
                          width: double.infinity,
                          height: double.infinity,
                        ),
                      if (watching)
                        Positioned(
                          left: 4,
                          top: 4,
                          child: Tooltip(
                            message: 'Currently watching'.tl,
                            child: AppBadge(
                              'Currently watching'.tl,
                              highlighted: true,
                            ),
                          ),
                        ),
                      if (subject.score > 0)
                        Positioned(
                          right: 4,
                          bottom: 4,
                          child: AppBadge(subject.score.toStringAsFixed(1)),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            keepLastWordTogether(subject.displayName),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: ts.s12,
            strutStyle: _coverTitleStrut,
          ).fixHeight(
            MediaQuery.textScalerOf(context).scale(_coverTitleHeight),
          ),
        ],
      ),
    );
  }
}
