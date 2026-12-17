/// Kept independent of Flutter and native plugins for deterministic tests.
enum DesktopCloseDecision { close, ask, minimize, quit, cancel }

DesktopCloseDecision desktopCloseDecision({
  required bool hasActiveDownloads,
  required bool trayAvailable,
  String? preference,
}) {
  if (!hasActiveDownloads) {
    return DesktopCloseDecision.close;
  }
  if (preference == 'quit') {
    return DesktopCloseDecision.quit;
  }
  if (preference == 'minimize' && trayAvailable) {
    return DesktopCloseDecision.minimize;
  }
  return DesktopCloseDecision.ask;
}

List<DesktopCloseDecision> desktopCloseOptions(bool trayAvailable) => [
  if (trayAvailable) DesktopCloseDecision.minimize,
  DesktopCloseDecision.quit,
  DesktopCloseDecision.cancel,
];

String? rememberedDesktopCloseChoice(
  DesktopCloseDecision choice, {
  required bool remember,
  required bool trayAvailable,
}) {
  if (!remember) {
    return null;
  }
  if (choice == DesktopCloseDecision.quit) {
    return 'quit';
  }
  if (choice == DesktopCloseDecision.minimize && trayAvailable) {
    return 'minimize';
  }
  return null;
}

/// The caller supplies monotonic elapsed time, including in tests.
class TrayUpdateLimiter {
  Duration? _lastUpdate;

  Duration delayAt(Duration now) {
    final last = _lastUpdate;
    if (last == null) {
      return Duration.zero;
    }
    final remaining = const Duration(seconds: 1) - (now - last);
    return remaining > Duration.zero ? remaining : Duration.zero;
  }

  void didUpdateAt(Duration now) {
    _lastUpdate = now;
  }
}

typedef DesktopCloseChoice = (DesktopCloseDecision, bool remember);

/// Serializes native, tray and title-bar requests through the same veto
/// and persistence sequence. A failed operation leaves the app running.
class DesktopCloseCoordinator {
  bool _closing = false;

  Future<void> request({
    required bool quit,
    required bool Function() active,
    required String? Function() preference,
    required Future<bool> Function()? ensureTray,
    required Future<void> Function()? showWindow,
    required Future<void> Function()? minimize,
    required Future<DesktopCloseChoice> Function(bool trayAvailable) ask,
    required Iterable<bool Function()> listeners,
    required Future<void> Function() pauseAndSave,
    required Future<void> Function(String) remember,
    required void Function() exitApp,
  }) async {
    if (_closing) return;
    _closing = true;
    try {
      if (quit) await showWindow?.call();
      final tray =
          !quit &&
          active() &&
          minimize != null &&
          ensureTray != null &&
          await ensureTray();
      // Downloads can finish while the tray is being installed.
      var decision = desktopCloseDecision(
        hasActiveDownloads: active(),
        trayAvailable: tray,
        preference: quit ? 'quit' : preference(),
      );
      var saveChoice = false;
      if (decision == DesktopCloseDecision.ask) {
        await showWindow?.call();
        (decision, saveChoice) = await ask(tray);
      }
      if (decision == DesktopCloseDecision.cancel ||
          decision == DesktopCloseDecision.ask) {
        return;
      }
      if (decision == DesktopCloseDecision.minimize) {
        if (!tray) return;
        await minimize();
      } else {
        for (final allow in listeners.toList()) {
          if (!allow()) return;
        }
        if (quit || decision == DesktopCloseDecision.quit) await pauseAndSave();
      }
      final choice = rememberedDesktopCloseChoice(
        decision,
        remember: saveChoice,
        trayAvailable: tray,
      );
      if (choice != null) await remember(choice);
      if (decision != DesktopCloseDecision.minimize) exitApp();
    } finally {
      _closing = false;
    }
  }
}
