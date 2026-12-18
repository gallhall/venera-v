import 'package:flutter/material.dart';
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

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RefreshIndicator(
      onRefresh: refresh,
      child: AppContentWidth(
        child: CustomScrollView(
          key: const PageStorageKey('bangumi-trending-scroll'),
          controller: scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.all(16),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 180,
                  childAspectRatio: 0.58,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                ),
                delegate: SliverChildBuilderDelegate((context, index) {
                  var subject = _feed.subjects[index];
                  return BangumiGridCover(subject: subject);
                }, childCount: _feed.subjects.length),
              ),
            ),
            if (_feed.subjects.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _feed.loading
                    ? const AppLoadingView()
                    : _feed.error != null
                    ? AppErrorView(message: _feed.error!, retry: _feed.load)
                    : AppEmptyView(text: 'No results'.tl),
              )
            else if (_feed.loading)
              const SliverListFooter.loading()
            else if (_feed.error != null)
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
        ),
      ),
    );
  }
}

class _TrendingFeed extends ChangeNotifier {
  final subjects = <BangumiSubject>[];
  bool loading = false, more = true;
  int offset = 0, generation = 0;
  String? error;

  Future<void> refresh() {
    generation++;
    subjects.clear();
    offset = 0;
    more = true;
    loading = false;
    return load();
  }

  Future<void> load() async {
    if (loading || !more) {
      return;
    }
    var token = generation;
    loading = true;
    error = null;
    notifyListeners();
    try {
      var page = await BangumiManager().api.trending(offset: offset);
      if (token != generation) {
        return;
      }
      offset += page.count;
      subjects.addAll(
        page.subjects.where((s) => !subjects.any((old) => old.id == s.id)),
      );
      more = page.count == 20 && (page.total == null || offset < page.total!);
    } catch (e) {
      if (token == generation) {
        error = '$e';
      }
    } finally {
      if (token == generation) {
        loading = false;
        notifyListeners();
      }
    }
  }
}
