part of 'bangumi_panel.dart';

class _BangumiShortReviewEditor extends StatefulWidget {
  const _BangumiShortReviewEditor({
    required this.binding,
    required this.manager,
    required this.token,
    required this.username,
  });

  final BangumiBinding binding;
  final BangumiManager manager;
  final String token;
  final String username;

  @override
  State<_BangumiShortReviewEditor> createState() =>
      _BangumiShortReviewEditorState();
}

class _BangumiShortReviewEditorState extends State<_BangumiShortReviewEditor> {
  static const _maxReviewLength = 380;

  final _controller = TextEditingController();
  BangumiCollection? _collection;
  int? _collectionType;
  int _rating = 0;
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  String? _saveError;

  bool get _sameAccount => widget.manager.token == widget.token;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      if (!_sameAccount) {
        throw BangumiException(
          null,
          'Bangumi account changed. Please try again.'.tl,
        );
      }
      final collection = await widget.manager.api.collection(
        widget.username,
        widget.binding.subjectId,
      );
      if (!mounted) return;
      if (!_sameAccount) {
        throw BangumiException(
          null,
          'Bangumi account changed. Please try again.'.tl,
        );
      }
      _controller.text = collection?.comment ?? '';
      setState(() {
        _collection = collection;
        _collectionType = collection?.type;
        _rating = collection?.rate ?? 0;
      });
    } catch (error) {
      if (mounted) setState(() => _loadError = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save(String? comment, int? rate, {int? type}) async {
    if (_saving) return;
    if (!_sameAccount) {
      setState(
        () => _saveError = 'Bangumi account changed. Please try again.'.tl,
      );
      return;
    }
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await widget.manager.api.saveSubjectReview(
        widget.binding.subjectId,
        comment,
        rate: rate,
        type: _collection == null ? null : type,
        initialCollectionType: _collection == null ? _collectionType : null,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) setState(() => _saveError = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final collection = _collection;
    final currentReview = collection?.comment.trim() ?? '';
    final text = _controller.text.trim();
    final comment = text == currentReview ? null : text;
    final rate = _rating == (collection?.rate ?? 0) ? null : _rating;
    final type = collection == null || _collectionType == collection.type
        ? null
        : _collectionType;
    final textLength = text.runes.length;
    final canSave =
        !_saving &&
        (comment != null || rate != null || type != null) &&
        (comment == null || textLength <= _maxReviewLength) &&
        (collection != null || _collectionType != null);
    return PopScope(
      canPop: !_saving,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Rating and short review'.tl,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.lg),
                if (_loading)
                  const Center(child: CircularProgressIndicator())
                else if (_loadError case final message?)
                  AppErrorView.inline(message: message, retry: _load)
                else ...[
                  DropdownButtonFormField<int>(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    initialValue:
                        BangumiCollectionType.values.contains(_collectionType)
                        ? _collectionType
                        : null,
                    decoration: InputDecoration(
                      labelText: 'Collection status'.tl,
                      helperText: collection == null
                          ? 'Choose a collection status to rate or review'.tl
                          : null,
                      helperMaxLines: 2,
                    ),
                    items: [
                      for (final type in BangumiCollectionType.values)
                        DropdownMenuItem(
                          value: type,
                          child: Text(_statusName(type, widget.binding.isBook)),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (type) => setState(() {
                            _collectionType = type;
                            _saveError = null;
                          }),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (collection?.isPrivate == true) ...[
                    Text('This short review is only visible to you'.tl),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.sm,
                    children: [
                      Text('Rating'.tl),
                      Text(_rating == 0 ? 'Not rated'.tl : '$_rating / 10'),
                      if (_rating > 0)
                        TextButton(
                          onPressed: _saving ? null : () => _setRating(0),
                          child: Text('Clear rating'.tl),
                        ),
                    ],
                  ),
                  Wrap(
                    children: [
                      for (var score = 1; score <= 10; score++)
                        IconButton(
                          tooltip: '$score / 10',
                          color: context.colorScheme.primary,
                          icon: Icon(
                            score <= _rating
                                ? PhosphorIconsFill.star
                                : PhosphorIconsRegular.star,
                          ),
                          onPressed: _saving ? null : () => _setRating(score),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: _controller,
                    enabled: !_saving,
                    minLines: 3,
                    maxLines: 6,
                    decoration: InputDecoration(
                      labelText: 'Short review (optional)'.tl,
                      border: AppRadius.inputBorder,
                    ),
                    onChanged: (_) => setState(() => _saveError = null),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    '$textLength / $_maxReviewLength',
                    textAlign: TextAlign.end,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: textLength > _maxReviewLength
                          ? context.colorScheme.error
                          : context.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (_saveError case final message?)
                    Text(
                      message,
                      style: TextStyle(color: context.colorScheme.error),
                    ),
                ],
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: AppSpacing.sm,
                  children: [
                    if (!_loading &&
                        _loadError == null &&
                        currentReview.isNotEmpty)
                      TextButton(
                        onPressed: _saving ? null : _confirmDelete,
                        style: TextButton.styleFrom(
                          foregroundColor: context.colorScheme.error,
                        ),
                        child: Text('Delete short review'.tl),
                      ),
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).pop(),
                      child: Text('Cancel'.tl),
                    ),
                    if (!_loading && _loadError == null)
                      FilledButton(
                        onPressed: canSave
                            ? () => _save(comment, rate, type: type)
                            : null,
                        child: _saving
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text('Save'.tl),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _confirmDelete() {
    showConfirmDialog(
      context: context,
      title: 'Delete short review'.tl,
      content:
          'Delete the published short review and keep its rating and collection status?'
              .tl,
      confirmText: 'Delete',
      onConfirm: () => _save('', null),
    );
  }

  void _setRating(int rating) {
    setState(() {
      _rating = rating;
      _saveError = null;
    });
  }
}
