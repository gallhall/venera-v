part of "components.dart";

enum ToastKind { info, success, warning, error }

void showToast({
  ToastKind kind = ToastKind.info,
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
    kind: kind,
    trailingBuilder: (_) => trailing,
    seconds: seconds ?? 2,
  );
}

void _showToast({
  required ToastKind kind,
  required String message,
  required BuildContext context,
  Widget? icon,
  required Widget? Function(VoidCallback dismiss) trailingBuilder,
  required int seconds,
}) {
  final state = context.findAncestorStateOfType<OverlayWidgetState>();
  final duration = Duration(seconds: seconds);
  if (state != null && state._tryDedupeToast(message, duration)) {
    return;
  }
  late OverlayEntry entry;
  Timer? timer;
  Timer? fade;
  var visible = true;
  var dismissed = false;
  void dismiss() {
    if (dismissed) {
      return;
    }
    dismissed = true;
    timer?.cancel();
    fade?.cancel();
    state?.removeToast(entry);
  }

  final key = UniqueKey();
  entry = OverlayEntry(
    builder: (context) => _ToastOverlay(
      key: key,
      visible: visible,
      onDismiss: dismiss,
      kind: kind,
      message: message,
      icon: icon,
      trailing: trailingBuilder(dismiss),
    ),
  );
  final exit = AppDuration.motion(context, AppDuration.dismiss);
  void scheduleTimers() {
    timer?.cancel();
    fade?.cancel();
    if (exit > Duration.zero && duration > exit) {
      fade = Timer(duration - exit, () {
        visible = false;
        if (entry.mounted) entry.markNeedsBuild();
      });
    }
    timer = Timer(duration, dismiss);
  }
  state?.showToastOverlay(
    entry,
    message: message,
    dismiss: dismiss,
    resetTimer: () {
      visible = true;
      if (entry.mounted) entry.markNeedsBuild();
      scheduleTimers();
    },
  );
  scheduleTimers();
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
    kind: ToastKind.success,
    seconds: seconds,
    trailingBuilder: (dismiss) => TextButton(
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        minimumSize: const Size(48, 40),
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
  const _ToastOverlay({
    required super.key,
    required this.message,
    this.icon,
    this.trailing,
    required this.visible,
    required this.onDismiss,
    required this.kind,
  });

  final String message;
  final Widget? icon;
  final Widget? trailing;
  final ToastKind kind;
  final bool visible;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final dark =
        ThemeData.estimateBrightnessForColor(colors.inverseSurface) ==
        Brightness.dark;
    final (symbol, tint) = switch (kind) {
      ToastKind.info => (PhosphorIconsRegular.info, colors.inversePrimary),
      ToastKind.success => (
        PhosphorIconsRegular.checkCircle,
        dark ? const Color(0xff8ee5c1) : const Color(0xff00684b),
      ),
      ToastKind.warning => (
        PhosphorIconsRegular.warning,
        dark ? const Color(0xffffd180) : const Color(0xff894900),
      ),
      ToastKind.error => (
        PhosphorIconsRegular.warningCircle,
        dark ? const Color(0xffffaca6) : const Color(0xffa32924),
      ),
    };
    return ValueListenableBuilder<double>(
      valueListenable: NaviPane.bottomBarHeight,
      builder: (context, bottomBarHeight, child) => Positioned(
        bottom:
            AppSpacing.xl +
            MediaQuery.viewInsetsOf(context).bottom +
            context.padding.bottom +
            bottomBarHeight,
        left: 16,
        right: 16,
        child: Align(alignment: Alignment.bottomCenter, child: child),
      ),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: visible ? 1 : 0),
        curve: AppCurves.fade,
        duration: AppDuration.motion(
          context,
          visible ? AppDuration.overlay : AppDuration.dismiss,
        ),
        builder: (_, value, child) => Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 8 * (1 - value)),
            child: child,
          ),
        ),
        child: Dismissible(
          key: ValueKey(key),
          direction: DismissDirection.horizontal,
          resizeDuration: null,
          movementDuration: AppDuration.motion(context, AppDuration.fast),
          onDismissed: (_) => onDismiss(),
          child: Material(
            color: colors.inverseSurface.withValues(alpha: .97),
            borderRadius: BorderRadius.circular(AppRadius.lg),
            elevation: 3,
            shadowColor: Colors.black38,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520, minHeight: 46),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  14,
                  trailing == null ? 10 : 2,
                  trailing == null ? 16 : 6,
                  trailing == null ? 10 : 2,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconTheme(
                      data: IconThemeData(size: 20, color: tint),
                      child: icon ?? Icon(symbol),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          message,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: colors.onInverseSurface,
                                fontWeight: FontWeight.w500,
                              ),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (trailing != null) ...[
                      const SizedBox(width: 12),
                      Container(
                        width: 1,
                        height: 18,
                        color: colors.onInverseSurface.withValues(alpha: .2),
                      ),
                      const SizedBox(width: 4),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: math.min(180, context.width * .35),
                        ),
                        child: trailing!,
                      ),
                    ],
                  ],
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
  OverlayEntry? _activeToast;
  String? _activeToastMessage;
  VoidCallback? _activeToastDismiss;
  VoidCallback? _activeToastResetTimer;

  void addOverlay(OverlayEntry entry) {
    if (overlayKey.currentState != null) {
      overlayKey.currentState!.insert(entry);
      entries.add(entry);
    }
  }

  bool _tryDedupeToast(String message, Duration _) {
    if (_activeToast != null &&
        _activeToast!.mounted &&
        _activeToastMessage == message) {
      _activeToastResetTimer?.call();
      return true;
    }
    return false;
  }

  /// Shows [entry] as the single active toast, replacing any prior toast so
  /// messages never overlap at the bottom edge.
  void showToastOverlay(
    OverlayEntry entry, {
    required String message,
    required VoidCallback dismiss,
    required VoidCallback resetTimer,
  }) {
    final prevDismiss = _activeToastDismiss;
    _activeToast = null;
    _activeToastMessage = null;
    _activeToastDismiss = null;
    _activeToastResetTimer = null;
    prevDismiss?.call();
    if (overlayKey.currentState != null) {
      overlayKey.currentState!.insert(entry);
      entries.add(entry);
      _activeToast = entry;
      _activeToastMessage = message;
      _activeToastDismiss = dismiss;
      _activeToastResetTimer = resetTimer;
    }
  }

  void removeToast(OverlayEntry entry) {
    if (identical(_activeToast, entry)) {
      _activeToast = null;
      _activeToastMessage = null;
      _activeToastDismiss = null;
      _activeToastResetTimer = null;
    }
    remove(entry);
  }

  void remove(OverlayEntry entry) {
    if (entries.remove(entry)) {
      entry.remove();
    }
  }

  void removeAll() {
    _activeToast = null;
    _activeToastMessage = null;
    _activeToastDismiss = null;
    _activeToastResetTimer = null;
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
  final destructive =
      confirmText == 'Delete' ||
      confirmText == 'Clear' ||
      confirmText == 'Delete'.tl ||
      confirmText == 'Clear'.tl ||
      btnColor == context.colorScheme.error;
  return showDialog(
    context: context,
    animationStyle: AppMotion.dialogStyle(context),
    builder: (context) => ContentDialog(
      title: title,
      icon: destructive
          ? PhosphorIconsRegular.warning
          : PhosphorIconsRegular.question,
      destructive: destructive,
      showCloseButton: false,
      content:
          contentWidget ??
          Text(
            content,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              color: context.colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ).paddingHorizontal(24).paddingVertical(4),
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
            backgroundColor:
                btnColor ?? (destructive ? context.colorScheme.error : null),
            foregroundColor: destructive ? context.colorScheme.onError : null,
          ),
          child: Text(confirmText.tl),
        ),
      ],
    ),
  );
}

/// Closing the dialog (including back or barrier) stops consuming progress.
Future<bool> runProgressTask<T>(
  BuildContext context,
  String message,
  Stream<T> Function(bool Function() cancelled) start,
  double? Function(T event) progress,
) async {
  final dialog = showLoadingDialog(
    context,
    withProgress: true,
    message: message,
  );
  bool cancelled() => dialog.closed || !context.mounted;
  try {
    await for (final event in start(cancelled)) {
      if (cancelled()) return false;
      dialog.setProgress(progress(event));
    }
    return !cancelled();
  } catch (error) {
    if (!cancelled()) context.showMessage(message: error.toString());
    return false;
  } finally {
    dialog.close();
  }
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
      Future.microtask(() => _closeDialog?.call());
    } else {
      _closeDialog!();
    }
  }

  void setProgress(double? value) {
    if (closed) {
      return;
    }
    _progress = value;
    _serProgress?.call(value);
  }

  void setMessage(String message) {
    if (closed) {
      return;
    }
    _message = message;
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
      return StatefulBuilder(
        builder: (context, setState) {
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
            showCloseButton: false,
            title: controller._message ?? 'Loading'.tl,
            content: AppAnimatedProgress(
              borderRadius: BorderRadius.circular(AppRadius.track),
              value: controller._progress,
              backgroundColor: context.colorScheme.surfaceContainer,
            ).paddingHorizontal(AppSpacing.xl).paddingVertical(AppSpacing.md),
            actions: [
              if (allowCancel)
                FilledButton(
                  onPressed: () {
                    controller.close();
                    onCancel?.call();
                  },
                  child: Text(cancelButtonText.tl),
                ),
            ],
          );
        },
      );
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
    this.pinHeader = false,
    this.icon,
    this.destructive = false,
    this.actions = const [],
  });

  final String? title;

  final Widget content;

  final List<Widget> actions;

  final bool dismissible;
  final bool showCloseButton;
  final bool pinHeader;
  final IconData? icon;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final available =
        media.size.height - media.viewInsets.vertical - media.padding.vertical;
    // Keep the actions reachable while reading a long message. With a keyboard
    // or little vertical room, scroll the entire dialog instead.
    final pinActions =
        actions.isNotEmpty &&
        available >= 360 &&
        actions.length <= 2 &&
        media.textScaler.scale(14) <= 18;
    final footer = Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: Wrap(
        alignment: WrapAlignment.end,
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        children: actions,
      ),
    );
    final fixed = pinHeader && title != null && available >= 160;
    final header = title == null
        ? null
        : Padding(
            padding: EdgeInsets.fromLTRB(24, 0, showCloseButton ? 12 : 24, 12),
            child: Row(
              children: [
                if (icon != null) ...[
                  AppIconBox(
                    icon!,
                    size: 38,
                    color: destructive
                        ? context.colorScheme.errorContainer
                        : context.colorScheme.secondaryContainer,
                    iconColor: destructive
                        ? context.colorScheme.onErrorContainer
                        : context.colorScheme.onSecondaryContainer,
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Text(
                    title!,
                    maxLines: fixed ? 1 : null,
                    overflow: fixed ? TextOverflow.ellipsis : null,
                    style: ts.s18.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                if (showCloseButton)
                  IconButton(
                    tooltip: 'Close'.tl,
                    style: IconButton.styleFrom(
                      foregroundColor: context.colorScheme.onSurfaceVariant,
                      iconSize: 20,
                    ),
                    onPressed: dismissible ? context.pop : null,
                    icon: const Icon(PhosphorIconsRegular.x),
                  ),
              ],
            ),
          );
    final scroll = SingleChildScrollView(
      padding: EdgeInsets.only(
        top: fixed
            ? 0
            : showCloseButton
            ? 12
            : 24,
        bottom: actions.isEmpty ? 20 : 0,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!fixed && header != null) header,
          this.content,
          if (!pinActions && actions.isNotEmpty) footer,
        ],
      ),
    );
    final content = pinActions || fixed
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (fixed)
                Padding(padding: const EdgeInsets.only(top: 12), child: header),
              Flexible(child: scroll),
              if (pinActions)
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: available * 0.4),
                  child: SingleChildScrollView(child: footer),
                ),
            ],
          )
        : scroll;
    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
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
            icon: PhosphorIconsRegular.pencilSimple,
            showCloseButton: false,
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
                  enabled: !isLoading,
                  onChanged: (_) {
                    if (error != null) setState(() => error = null);
                  },
                  decoration: InputDecoration(
                    hintText: hintText,
                    filled: true,
                    fillColor: context.colorScheme.surfaceContainerHigh,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      borderSide: BorderSide.none,
                    ),
                    errorMaxLines: 3,
                    errorText: error,
                  ),
                ).paddingHorizontal(24),
              ],
            ),
            actions: [
              TextButton(
                onPressed: isLoading ? null : context.pop,
                child: Text(cancelText.tl),
              ),
              FilledButton(
                onPressed: isLoading
                    ? null
                    : () async {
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
                          if (!context.mounted) return;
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
        icon: PhosphorIconsRegular.info,
        showCloseButton: false,
        content: Text(
          content,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            color: context.colorScheme.onSurfaceVariant,
            height: 1.5,
          ),
        ).paddingHorizontal(24).paddingVertical(4),
        actions: [
          FilledButton(onPressed: context.pop, child: Text(confirmText.tl)),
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
