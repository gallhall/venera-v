part of 'components.dart';

abstract class LoadingState<T extends StatefulWidget, S extends Object>
    extends State<T> {
  bool isLoading = false;

  S? data;

  String? error;

  Object? errorCause;

  Future<Res<S>> loadData();

  Future<Res<S>> loadDataWithRetry() async {
    int retry = 0;
    while (true) {
      var res = await loadData();
      if (res.success) {
        return res;
      } else {
        if (!mounted) return res;
        if (retry >= 3) {
          return res;
        }
        retry++;
        await Future.delayed(const Duration(milliseconds: 200));
      }
    }
  }

  FutureOr<void> onDataLoaded() {}

  Widget buildContent(BuildContext context, S data);

  Widget? buildFrame(BuildContext context, Widget child) => null;

  Widget buildLoading() {
    return const AppLoadingView();
  }

  void retry() {
    setState(() {
      isLoading = true;
      error = null;
      errorCause = null;
    });
    loadDataWithRetry().then((value) async {
      if (value.success) {
        data = value.data;
        await onDataLoaded();
        setState(() {
          isLoading = false;
        });
      } else {
        setState(() {
          isLoading = false;
          error = value.errorMessage!;
          errorCause = value.errorCause;
        });
      }
    });
  }

  Widget buildError() {
    return AppErrorView(
      message: error!,
      cause: errorCause,
      retry: retry,
      withAppbar: true,
    );
  }

  @override
  @mustCallSuper
  void initState() {
    isLoading = true;
    Future.microtask(() {
      loadDataWithRetry().then((value) async {
        if (!mounted) return;
        if (value.success) {
          data = value.data;
          await onDataLoaded();
          setState(() {
            isLoading = false;
          });
        } else {
          setState(() {
            isLoading = false;
            error = value.errorMessage!;
            errorCause = value.errorCause;
          });
        }
      });
    });
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    Widget child;

    if (isLoading) {
      child = buildLoading();
    } else if (error != null) {
      child = buildError();
    } else {
      child = buildContent(context, data!);
    }

    return buildFrame(context, child) ?? child;
  }
}

abstract class MultiPageLoadingState<T extends StatefulWidget, S extends Object>
    extends State<T> {
  bool get keepPages => false;

  void _savePages() {
    if (!keepPages) return;
    PageStorage.of(context).writeState(context,
        data == null ? null : (items: data!, page: _page, max: _maxPage));
  }

  int _generation = 0;
  bool _isFirstLoading = true;

  bool _isLoading = false;

  List<S>? data;

  String? _error;

  Object? _errorCause;

  String? _nextPageError;

  Object? _nextPageCause;

  int _page = 1;

  int? _maxPage;

  Future<Res<List<S>>> loadData(int page);

  Widget? buildFrame(BuildContext context, Widget child) => null;

  Widget buildContent(BuildContext context, List<S> data);

  bool get isLoading => _isLoading || _isFirstLoading;

  bool get isFirstLoading => _isFirstLoading;

  bool get haveNextPage => _maxPage == null || _page <= _maxPage!;

  void nextPage() {
    if (!haveNextPage || isLoading || _nextPageError != null) {
      return;
    }
    _isLoading = true;
    final generation = _generation;
    _loadPage(_page).then((value) {
      if (!mounted || generation != _generation) return;
      _isLoading = false;
      setState(() {
        if (value.success) {
          _page++;
          if (value.subData is int) {
            _maxPage = value.subData as int;
          }
          if (value.data.isEmpty) {
            _maxPage = _page - 1;
          }
          data!.addAll(value.data);
          _savePages();
        } else {
          _nextPageError = value.errorMessage ?? "Failed to load".tl;
          _nextPageCause = value.errorCause;
        }
      });
    });
  }

  void retryNextPage() {
    setState(() {
      _nextPageError = null;
      _nextPageCause = null;
    });
    nextPage();
  }

  Widget buildListFooter(BuildContext context, {
    Widget loading = const SliverListFooter.loading(),
  }) {
    if (_nextPageError != null) {
      return SliverListFooter.error(message: _nextPageError!,
          cause: _nextPageCause, retry: retryNextPage);
    }
    if (haveNextPage) {
      return loading;
    }
    return const SliverToBoxAdapter(child: SizedBox());
  }

  void reset() {
    setState(() {
      _isFirstLoading = true;
      _isLoading = false;
      data = null;
      _savePages();
      _error = null;
      _errorCause = null;
      _nextPageError = null;
      _nextPageCause = null;
      _maxPage = null;
      _page = 1;
    });
    firstLoad();
  }

  Future<Res<List<S>>> _loadPage(int page) async {
    try {
      return await loadData(page);
    } catch (error) {
      return Res.error(error.toString(), errorCause: error);
    }
  }

  void firstLoad() {
    final generation = ++_generation;
    Future.microtask(() {
      if (!mounted || generation != _generation) return;
      _loadPage(1).then((value) {
        if (!mounted || generation != _generation) return;
        if (value.success) {
          _page++;
          if (value.subData is int) {
            _maxPage = value.subData as int;
          }
          if (value.data.isEmpty) {
            _maxPage = _page - 1;
          }
          setState(() {
            _isFirstLoading = false;
            data = List.of(value.data);
            _savePages();
          });
        } else {
          setState(() {
            _isFirstLoading = false;
            _error = value.errorMessage!;
            _errorCause = value.errorCause;
          });
        }
      });
    });
  }

  @override
  void initState() {
    super.initState();
    if (keepPages) {
      final saved = PageStorage.of(context).readState(context);
      if (saved is ({List<S> items, int page, int? max})) {
        data = saved.items;
        _page = saved.page;
        _maxPage = saved.max;
        _isFirstLoading = false;
        return;
      }
    }
    firstLoad();
  }

  Widget buildLoading(BuildContext context) {
    return const AppLoadingView();
  }

  Widget buildError(BuildContext context, String error) {
    return AppErrorView(message: error, cause: _errorCause, retry: reset);
  }

  @override
  Widget build(BuildContext context) {
    Widget child;

    if (_isFirstLoading) {
      child = buildLoading(context);
    } else if (_error != null) {
      child = buildError(context, _error!);
    } else {
      child = NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.pixels ==
              notification.metrics.maxScrollExtent) {
            nextPage();
          }
          return false;
        },
        child: buildContent(context, data!),
      );
    }

    return buildFrame(context, child) ?? child;
  }
}
