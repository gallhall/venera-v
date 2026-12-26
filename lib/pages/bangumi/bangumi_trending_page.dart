import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show SliverConstraints, SliverGridRegularTileLayout;
import 'package:venera/components/components.dart';
import 'package:venera/foundation/bangumi/bangumi.dart';
import 'package:venera/utils/translations.dart';
import 'bangumi_calendar_page.dart';

/// Built-in Explore tab, available when a video source is installed.
class BangumiTrendingPage extends StatefulWidget {
  const BangumiTrendingPage({super.key});

  @override
  State<BangumiTrendingPage> createState() => BangumiTrendingPageState();
}

class BangumiTrendingPageState extends State<BangumiTrendingPage>
    with AutomaticKeepAliveClientMixin {
  final scrollController = ScrollController();
  late final _TrendingFeed _feed;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    // The main navigation unmounts Explore, including its kept-alive tabs.
    const id = 'explore.bangumi.trending';
    final storage = PageStorage.of(context);
    _feed =
        storage.readState(context, identifier: id) as _TrendingFeed? ??
        (_TrendingFeed()..load());
    storage.writeState(context, _feed, identifier: id);
    _feed.addListener(_onFeedChanged);
    scrollController.addListener(() {
      if (scrollController.position.extentAfter < 500 &&
          _feed.more &&
          _feed.error == null) {
        _feed.load();
      }
    });
  }

  @override
  void dispose() {
    _feed.removeListener(_onFeedChanged);
    scrollController.dispose();
    super.dispose();
  }

  void toTop() {
    if (scrollController.hasClients) {
      AppMotion.scrollTo(context, scrollController, 0);
    }
  }

  Future<void> refresh() {
    toTop();
    return _feed.refresh();
  }

  void _onFeedChanged() => setState(() {});

  static const _grid = SliverGridDelegateWithMaxCrossAxisExtent(
    maxCrossAxisExtent: 180,
    childAspectRatio: 0.58,
    crossAxisSpacing: 12,
    mainAxisSpacing: 12,
  );

  double _dragOffset = 0;
  // Matches RefreshIndicator's arm distance: 0.25 / 1.5 of viewport height.
  double _pullThreshold = 100;
  double _pullProgress = 0;
  RefreshIndicatorStatus? _pullStatus;

  void _onPull(RefreshIndicatorStatus? status) {
    final prevStatus = _pullStatus;
    final prevProgress = _pullProgress;
    _pullStatus = status;
    switch (status) {
      case RefreshIndicatorStatus.drag:
        break;
      case RefreshIndicatorStatus.armed:
      case RefreshIndicatorStatus.snap:
        _pullProgress = 1;
      case RefreshIndicatorStatus.refresh:
        _dragOffset = 0;
        _pullProgress = 1;
      case RefreshIndicatorStatus.done:
      case RefreshIndicatorStatus.canceled:
      case null:
        _dragOffset = 0;
        _pullProgress = 0;
    }
    if (prevStatus != _pullStatus || prevProgress != _pullProgress) {
      setState(() {});
    }
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical ||
        _feed.refreshing) {
      return false;
    }
    final metrics = notification.metrics;
    if (notification is ScrollStartNotification) {
      if (metrics.extentBefore == 0 &&
          _pullStatus != RefreshIndicatorStatus.armed &&
          _pullStatus != RefreshIndicatorStatus.snap) {
        _dragOffset = 0;
      }
      return false;
    }
    if (notification is ScrollEndNotification) {
      if (_pullStatus != RefreshIndicatorStatus.armed &&
          _pullStatus != RefreshIndicatorStatus.snap &&
          (_dragOffset != 0 || _pullProgress != 0)) {
        setState(() {
          _dragOffset = 0;
          _pullProgress = 0;
        });
      }
      return false;
    }
    if (metrics.viewportDimension > 0) {
      _pullThreshold = metrics.viewportDimension * (0.25 / 1.5);
    }
    if (_pullStatus != RefreshIndicatorStatus.drag &&
        _pullStatus != RefreshIndicatorStatus.armed) {
      return false;
    }
    double delta = 0;
    if (notification is OverscrollNotification) {
      if (notification.overscroll < 0 && notification.dragDetails != null) {
        delta = -notification.overscroll;
      } else if (_dragOffset > 0 && notification.overscroll > 0) {
        delta = -notification.overscroll;
      }
    } else if (notification is ScrollUpdateNotification &&
        notification.scrollDelta != null) {
      if (metrics.pixels < metrics.minScrollExtent &&
          notification.dragDetails != null) {
        delta = -notification.scrollDelta!;
      } else if (_dragOffset > 0 && notification.scrollDelta! > 0) {
        delta = -notification.scrollDelta!;
      }
    }
    if (delta == 0) {
      if (metrics.pixels > metrics.minScrollExtent &&
          (_dragOffset != 0 || _pullProgress != 0)) {
        setState(() {
          _dragOffset = 0;
          _pullProgress = 0;
        });
      }
      return false;
    }
    _dragOffset = (_dragOffset + delta).clamp(0.0, _pullThreshold * 1.5);
    final next =
        _pullStatus == RefreshIndicatorStatus.armed ||
            _pullStatus == RefreshIndicatorStatus.snap
        ? 1.0
        : (_dragOffset / _pullThreshold).clamp(0.0, 1.0);
    if ((next - _pullProgress).abs() > 0.001 ||
        (next == 0 && _pullProgress != 0) ||
        (next == 1 && _pullProgress != 1)) {
      setState(() => _pullProgress = next);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final empty = _feed.subjects.isEmpty;
    final skeletons = _feed.showSkeletons;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final initialLoading = _feed.loading && empty;
    final indeterminate =
        (_feed.refreshing && !reduced) || (initialLoading && !reduced);
    final showProgress =
        _feed.refreshing ||
        _pullProgress > 0 ||
        (initialLoading && !reduced);
    final dragging =
        !_feed.refreshing &&
        _pullStatus != RefreshIndicatorStatus.armed &&
        _pullStatus != RefreshIndicatorStatus.snap;
    return RefreshIndicator.noSpinner(
      onRefresh: refresh,
      onStatusChange: _onPull,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScrollNotification,
        child: AppContentWidth(
          child: SkeletonScope(
            active: skeletons,
            child: Stack(
              children: [
                _buildList(context),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: AnimatedSwitcher(
                      duration: AppDuration.motion(
                        context,
                        AppDuration.feedback,
                      ),
                      switchInCurve: AppCurves.fade,
                      switchOutCurve: AppCurves.fade,
                      child: showProgress
                          ? _TrendingProgressBar(
                              key: const ValueKey('trending-progress'),
                              indeterminate: indeterminate,
                              value: _feed.refreshing ? 1.0 : _pullProgress,
                              dragging: dragging,
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildList(BuildContext context) {
    final empty = _feed.subjects.isEmpty;
    return CustomScrollView(
      key: const PageStorageKey('bangumi-trending-scroll'),
      controller: scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (_feed.refreshError != null)
          SliverToBoxAdapter(
            child: AppErrorView.inline(
              message: _feed.refreshError!,
              retry: refresh,
            ),
          ),
        if (!empty || _feed.loading)
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverLayoutBuilder(builder: _buildGrid),
          ),
        if (empty && !_feed.loading)
          SliverFillRemaining(
            hasScrollBody: false,
            child: _feed.error != null
                ? AppErrorView(message: _feed.error!, retry: _feed.load)
                : AppEmptyView(text: 'No results'.tl),
          )
        else if (!empty && !_feed.loading)
          if (_feed.error != null)
            SliverListFooter.error(message: _feed.error!, retry: _feed.load)
          else if (_feed.more)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: TextButton(
                    onPressed: _feed.load,
                    child: Text('Load more'.tl),
                  ),
                ),
              ),
            ),
        SliverPadding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.paddingOf(context).bottom,
          ),
        ),
      ],
    );
  }

  Widget _buildGrid(BuildContext context, SliverConstraints constraints) {
    final count = _feed.subjects.length;
    var slots = count;
    if (_feed.showSkeletons) {
      final layout =
          _grid.getLayout(constraints) as SliverGridRegularTileLayout;
      final rows = count == 0
          ? (constraints.viewportMainAxisExtent / layout.mainAxisStride).ceil()
          : 1;
      slots += rows * layout.crossAxisCount;
    }
    return SliverGrid.builder(
      gridDelegate: _grid,
      itemCount: slots,
      itemBuilder: (context, index) {
        final loading = index >= count;
        return SkeletonReveal(
          loading: loading,
          placeholder: _TrendingPlaceholder(index),
          child: loading
              ? const SizedBox.shrink()
              : BangumiGridCover(subject: _feed.subjects[index]),
        );
      },
    );
  }
}

class _TrendingProgressBar extends StatefulWidget {
  const _TrendingProgressBar({
    super.key,
    required this.indeterminate,
    required this.value,
    required this.dragging,
  });

  final bool indeterminate;
  final double value;
  final bool dragging;

  @override
  State<_TrendingProgressBar> createState() => _TrendingProgressBarState();
}

class _TrendingProgressBarState extends State<_TrendingProgressBar> {
  double _animFrom = 0;
  double _current = 0;

  @override
  void initState() {
    super.initState();
    _animFrom = widget.value;
    _current = widget.value;
  }

  @override
  void didUpdateWidget(covariant _TrendingProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.dragging) {
      _animFrom = widget.value;
      _current = widget.value;
    } else if (oldWidget.dragging || oldWidget.value != widget.value) {
      _animFrom = _current;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.indeterminate) {
      return LinearProgressIndicator(
        minHeight: 2,
        semanticsLabel: 'Loading'.tl,
      );
    }
    if (widget.dragging) {
      _current = widget.value;
      return LinearProgressIndicator(
        minHeight: 2,
        semanticsLabel: 'Loading'.tl,
        value: widget.value,
      );
    }
    final duration = AppDuration.motion(context, AppDuration.fast);
    if (duration == Duration.zero) {
      _current = widget.value;
      return LinearProgressIndicator(
        minHeight: 2,
        semanticsLabel: 'Loading'.tl,
        value: widget.value,
      );
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: _animFrom, end: widget.value),
      duration: duration,
      curve: AppCurves.panel,
      builder: (_, v, _) {
        _current = v;
        return LinearProgressIndicator(
          minHeight: 2,
          semanticsLabel: 'Loading'.tl,
          value: v,
        );
      },
    );
  }
}

class _TrendingPlaceholder extends StatelessWidget {
  const _TrendingPlaceholder(this.index);
  final int index;

  @override
  Widget build(BuildContext context) {
    final titleHeight = MediaQuery.textScalerOf(
      context,
    ).scale(BangumiGridCover.titleHeight);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: SkeletonBox(radius: AppRadius.md)),
        const SizedBox(height: 6),
        SizedBox(
          height: titleHeight,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              SkeletonLine(
                widthFactor: index.isEven ? 0.9 : 0.78,
                height: titleHeight * 0.3,
              ),
              SkeletonLine(
                widthFactor: index % 3 == 0 ? 0.62 : 0.45,
                height: titleHeight * 0.3,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TrendingFeed extends ChangeNotifier {
  final subjects = <BangumiSubject>[];
  bool loading = false, more = true;
  bool refreshing = false;
  bool get showSkeletons => loading && !refreshing;
  String? refreshError;
  int offset = 0, generation = 0;
  String? error;
  Future<void>? _refresh;

  Future<void> refresh() {
    if (_refresh != null) return _refresh!;
    if (loading && subjects.isEmpty) return Future.value();
    return _refresh = _request(replace: true).whenComplete(() {
      _refresh = null;
    });
  }

  Future<void> load() async {
    if (loading || !more) {
      return;
    }
    await _request(replace: false);
  }

  Future<void> _request({required bool replace}) async {
    // Refresh supersedes any in-flight pagination. Commit the new first
    // page and cursor together only after the request succeeds.
    final token = ++generation;
    final start = replace ? 0 : offset;
    refreshing = replace && subjects.isNotEmpty;
    if (replace) refreshError = null;
    loading = true;
    error = null;
    notifyListeners();
    try {
      var page = await BangumiManager().api.trending(offset: start);
      if (token != generation) {
        return;
      }
      if (replace) subjects.clear();
      offset = start + page.count;
      subjects.addAll(
        page.subjects.where((s) => !subjects.any((old) => old.id == s.id)),
      );
      more = page.count == 20 && (page.total == null || offset < page.total!);
    } catch (e) {
      if (token == generation) {
        if (refreshing) {
          refreshError = '$e';
        } else {
          error = '$e';
        }
      }
    } finally {
      if (token == generation) {
        refreshing = false;
        loading = false;
        notifyListeners();
      }
    }
  }
}
