part of "components.dart";

void showToast({
  required String message,
  required BuildContext context,
  Widget? icon,
  Widget? trailing,
  int? seconds,
}) {
  _showToast(
    message: message,
    context: context,
    icon: icon,
    trailingBuilder: (_) => trailing,
    seconds: seconds ?? 2,
  );
}

void _showToast({
  required String message,
  required BuildContext context,
  Widget? icon,
  required Widget? Function(VoidCallback dismiss) trailingBuilder,
  required int seconds,
}) {
  final state = context.findAncestorStateOfType<OverlayWidgetState>();
  late OverlayEntry entry;
  Timer? timer;
  var dismissed = false;
  void dismiss() {
    if (dismissed) {
      return;
    }
    dismissed = true;
    timer?.cancel();
    state?.remove(entry);
  }

  entry = OverlayEntry(
    builder: (context) => _ToastOverlay(
      message: message,
      icon: icon,
      trailing: trailingBuilder(dismiss),
    ),
  );
  state?.addOverlay(entry);
  timer = Timer(Duration(seconds: seconds), dismiss);
}

/// A toast with an "Undo" action, for deletions that can be put back.
void showUndoToast({
  required BuildContext context,
  required String message,
  required VoidCallback onUndo,
  int seconds = 4,
}) {
  var undone = false;
  final undoColor = context.colorScheme.inversePrimary;
  _showToast(
    context: context,
    message: message,
    seconds: seconds,
    trailingBuilder: (dismiss) => TextButton(
      style: TextButton.styleFrom(
        foregroundColor: undoColor,
      ),
      onPressed: () {
        if (undone) {
          return;
        }
        undone = true;
        dismiss();
        onUndo();
      },
      child: Text('Undo'.tl),
    ),
  );
}

/// Removes only folder membership; the manager retains the exact database rows.
void removeLocalFavoritesWithUndo({
  required BuildContext context,
  required String folder,
  required List<FavoriteItem> comics,
  VoidCallback? onUndo,
}) {
  if (comics.isEmpty) {
    return;
  }
  final restore = LocalFavoritesManager().removeComicsForUndo(folder, comics);
  showUndoToast(
    context: context,
    message: 'Deleted'.tl,
    onUndo: () {
      restore();
      onUndo?.call();
    },
  );
}

class _ToastOverlay extends StatelessWidget {
  const _ToastOverlay({required this.message, this.icon, this.trailing});

  final String message;

  final Widget? icon;

  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: NaviPane.bottomBarHeight,
      builder: (context, bottomBarHeight, child) => Positioned(
        bottom: AppSpacing.xl + MediaQuery.of(context).viewInsets.bottom +
            context.padding.bottom + bottomBarHeight,
        left: 0,
        right: 0,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            color: Theme.of(context).colorScheme.inverseSurface,
            borderRadius: BorderRadius.circular(AppRadius.md),
            elevation: 2,
            // From the theme, which sets the font: the overlay is above the
            // pages' default text style.
            textStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onInverseSurface,
                ),
            child: IconTheme(
              data: IconThemeData(
                  color: Theme.of(context).colorScheme.onInverseSurface),
              child: IntrinsicWidth(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
                  constraints: BoxConstraints(
                    maxWidth: math.min(560.0, context.width - 32),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) icon!.paddingRight(8),
                      Expanded(
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            message,
                            style: ts.s14.copyWith(fontWeight: FontWeight.w500),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      if (trailing != null) trailing!.paddingLeft(8)
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class OverlayWidget extends StatefulWidget {
  const OverlayWidget(this.child, {super.key});

  final Widget child;

  @override
  State<OverlayWidget> createState() => OverlayWidgetState();
}

class OverlayWidgetState extends State<OverlayWidget> {
  final overlayKey = GlobalKey<OverlayState>();

  var entries = <OverlayEntry>[];

  void addOverlay(OverlayEntry entry) {
    if (overlayKey.currentState != null) {
      overlayKey.currentState!.insert(entry);
      entries.add(entry);
    }
  }

  void remove(OverlayEntry entry) {
    if (entries.remove(entry)) {
      entry.remove();
    }
  }

  void removeAll() {
    for (var entry in entries) {
      entry.remove();
    }
    entries.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Overlay(
      key: overlayKey,
      initialEntries: [OverlayEntry(builder: (context) => widget.child)],
    );
  }
}

Future<void> showConfirmDialog({
  required BuildContext context,
  required String title,
  required String content,
  required void Function() onConfirm,
  String confirmText = "Confirm",
  Color? btnColor,
  Widget? contentWidget,
  String? alternativeText,
  VoidCallback? onAlternative,
}) {
  return showDialog(
    context: context,
    animationStyle: AppMotion.dialogStyle(context),
    builder: (context) => ContentDialog(
      title: title,
      content: contentWidget ??
          Text(content).paddingHorizontal(24).paddingVertical(8),
      actions: [
        TextButton(onPressed: context.pop, child: Text('Cancel'.tl)),
        if (alternativeText != null && onAlternative != null)
          TextButton(
            onPressed: () {
              context.pop();
              onAlternative();
            },
            child: Text(alternativeText),
          ),
        FilledButton(
          onPressed: () {
            context.pop();
            onConfirm();
          },
          style: FilledButton.styleFrom(
            backgroundColor: btnColor ??
                (confirmText == 'Delete' || confirmText == 'Clear'
                    ? context.colorScheme.error : null),
          ),
          child: Text(confirmText.tl),
        ),
      ],
    ),
  );
}

class LoadingDialogController {
  double? _progress;

  String? _message;

  void Function()? _closeDialog;

  void Function(double? value)? _serProgress;

  void Function(String message)? _setMessage;

  bool closed = false;

  void close() {
    if (closed) {
      return;
    }
    closed = true;
    if (_closeDialog == null) {
      Future.microtask(_closeDialog!);
    } else {
      _closeDialog!();
    }
  }

  void setProgress(double? value) {
    if (closed) {
      return;
    }
    _serProgress?.call(value);
  }

  void setMessage(String message) {
    if (closed) {
      return;
    }
    _setMessage?.call(message);
  }
}

LoadingDialogController showLoadingDialog(
  BuildContext context, {
  void Function()? onCancel,
  bool barrierDismissible = true,
  bool allowCancel = true,
  String? message,
  String cancelButtonText = "Cancel",
  bool withProgress = false,
}) {
  var controller = LoadingDialogController();
  controller._message = message;

  if (withProgress) {
    controller._progress = 0;
  }

  var loadingDialogRoute = DialogRoute(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (BuildContext context) {
      return StatefulBuilder(builder: (context, setState) {
        controller._serProgress = (value) {
          setState(() {
            controller._progress = value;
          });
        };
        controller._setMessage = (message) {
          setState(() {
            controller._message = message;
          });
        };
        return ContentDialog(
          title: controller._message ?? 'Loading'.tl,
          content: LinearProgressIndicator(
            borderRadius: BorderRadius.circular(AppRadius.xs),
            value: controller._progress,
            backgroundColor: context.colorScheme.surfaceContainer,
          ).paddingHorizontal(AppSpacing.xl).paddingVertical(AppSpacing.md),
          actions: [
            FilledButton(
              onPressed: allowCancel
                  ? () {
                      controller.close();
                      onCancel?.call();
                    }
                  : null,
              child: Text(cancelButtonText.tl),
            )
          ],
        );
      });
    },
  );

  var navigator = Navigator.of(context, rootNavigator: true);

  navigator.push(loadingDialogRoute).then((value) => controller.closed = true);

  controller._closeDialog = () {
    navigator.removeRoute(loadingDialogRoute);
  };

  return controller;
}

class ContentDialog extends StatelessWidget {
  const ContentDialog({
    super.key,
    this.title, // 如果不传 title 将不会展示
    required this.content,
    this.dismissible = true,
    this.showCloseButton = true,
    this.actions = const [],
  });

  final String? title;

  final Widget content;

  final List<Widget> actions;

  final bool dismissible;
  final bool showCloseButton;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final available = media.size.height - media.viewInsets.vertical - media.padding.vertical;
    // Keep the actions reachable while reading a long message. With a keyboard
    // or little vertical room, scroll the entire dialog instead.
    final pinActions = actions.isNotEmpty && available >= 360 &&
        actions.length <= 2 && media.textScaler.scale(14) <= 18;
    final footer = Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
      child: Wrap(
        alignment: WrapAlignment.end,
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        children: actions,
      ),
    );
    final scroll = SingleChildScrollView(
      padding: EdgeInsets.only(top: 16, bottom: actions.isEmpty ? 16 : 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: EdgeInsets.fromLTRB(24, 0, showCloseButton ? 12 : 24, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title!,
                      style: ts.s18.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (showCloseButton)
                    IconButton(
                      tooltip: 'Close'.tl,
                      onPressed: dismissible ? context.pop : null,
                      icon: const Icon(PhosphorIconsRegular.x),
                    ),
                ],
              ),
            ),
          this.content,
          if (!pinActions && actions.isNotEmpty) footer,
        ],
      ),
    );
    final content = pinActions
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(child: scroll),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: available * 0.4),
                child: SingleChildScrollView(child: footer),
              ),
            ],
          )
        : scroll;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.xl)),
      clipBehavior: Clip.antiAlias,
      surfaceTintColor: context.colorScheme.surface.withValues(alpha: 0),
      insetPadding: const EdgeInsets.all(AppSpacing.lg),
      elevation: 0,
      backgroundColor: context.colorScheme.surfaceContainerLow,
      child: AnimatedSize(
        duration: AppDuration.motion(context, AppDuration.standard),
        alignment: Alignment.topCenter,
        child: IntrinsicWidth(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 560,
              minWidth: math.min(400, context.width - 16),
            ),
            child: MediaQuery.removePadding(
              removeTop: true,
              removeBottom: true,
              context: context,
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showInputDialog({
  required BuildContext context,
  required String title,
  String? hintText,
  required FutureOr<Object?> Function(String) onConfirm,
  String? initialValue,
  String confirmText = "Confirm",
  String cancelText = "Cancel",
  RegExp? inputValidator,
  String? image,
  Uint8List? imageData,
}) {
  var controller = TextEditingController(text: initialValue);
  bool isLoading = false;
  String? error;

  return showDialog(
    context: context,
    animationStyle: AppMotion.dialogStyle(context),
    builder: (context) {
      return StatefulBuilder(
        builder: (context, setState) {
          return ContentDialog(
            title: title,
            content: Column(
              children: [
                if (image != null)
                  SizedBox(
                    height: 108,
                    child: Image.network(image, fit: BoxFit.none),
                  ).paddingBottom(8),
                if (image == null && imageData != null)
                  SizedBox(
                    height: 108,
                    child: Image.memory(imageData, fit: BoxFit.none),
                  ).paddingBottom(8),
                TextField(
                  controller: controller,
                  decoration: InputDecoration(
                    hintText: hintText,
                    border: const OutlineInputBorder(),
                    errorText: error,
                  ),
                ).paddingHorizontal(12),
              ],
            ),
            actions: [
              TextButton(
                onPressed: isLoading ? null : context.pop,
                child: Text(cancelText.tl),
              ),
              FilledButton(
                onPressed: isLoading ? null : () async {
                  if (inputValidator != null &&
                      !inputValidator.hasMatch(controller.text)) {
                    setState(() => error = "Invalid input".tl);
                    return;
                  }
                  var futureOr = onConfirm(controller.text);
                  Object? result;
                  if (futureOr is Future) {
                    setState(() => isLoading = true);
                    result = await futureOr;
                    setState(() => isLoading = false);
                  } else {
                    result = futureOr;
                  }
                  if (result == null) {
                    context.pop();
                  } else {
                    setState(() => error = result.toString());
                  }
                },
                child: LoadingButtonChild(
                  isLoading: isLoading,
                  color: context.colorScheme.onPrimary,
                  child: Text(confirmText.tl),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}

void showInfoDialog({
  required BuildContext context,
  required String title,
  required String content,
  String confirmText = "OK",
}) {
  showDialog(
    context: context,
    animationStyle: AppMotion.dialogStyle(context),
    builder: (context) {
      return ContentDialog(
        title: title,
        content: Text(content).paddingHorizontal(16).paddingVertical(8),
        actions: [
          FilledButton(
            onPressed: context.pop,
            child: Text(confirmText.tl),
          ),
        ],
      );
    },
  );
}

Future<int?> showSelectDialog({
  required String title,
  required List<String> options,
  int? initialIndex,
}) {
  return showOptionsSheet<int>(
    App.rootContext,
    title: title,
    options: {for (var i = 0; i < options.length; i++) i: options[i]},
    selected: initialIndex,
  );
}
