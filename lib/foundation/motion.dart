import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:venera/foundation/appdata.dart';

/// UI transitions only. Input timeouts and playback clocks are independent.
abstract final class AppDuration {
  static const feedback = Duration(milliseconds: 150);
  static const dismiss = Duration(milliseconds: 120);
  static const fast = Duration(milliseconds: 160);
  static const overlay = Duration(milliseconds: 180);
  static const standard = Duration(milliseconds: 200);
  static const layout = Duration(milliseconds: 250);
  static const page = Duration(milliseconds: 300);
  static const tabExit = Duration(milliseconds: 60);
  static const tabEnter = Duration(milliseconds: 100);
  static const bottomSelection = Duration(milliseconds: 400);
  static const readerTurn = Duration(milliseconds: 200);
  static const photoTurn = Duration(milliseconds: 180);
  static const downloadCycle = Duration(seconds: 2);

  static Duration scaled(Duration duration) =>
      duration *
      switch (appdata.settings['motionSpeed']) {
        'slow' => 1.3,
        'fast' => .75,
        _ => 1.0,
      };

  static Duration motion(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : scaled(duration);

  static Duration fade(BuildContext context, Duration duration) =>
      appdata.settings['motionMode'] == 'reduced'
      ? scaled(tabEnter)
      : motion(context, duration);
}

/// Gesture progress and native platform transitions keep their own curves.
abstract final class AppCurves {
  static const expand = Curves.easeInOutCubic;
  static const layout = Curves.easeInOutCubic;
  static const scroll = Curves.easeInOut;
  static const panel = Curves.easeOutCubic;
  static const menuScale = Curves.easeOutCubic;
  static const fade = Curves.easeOut;
  static const page = Curves.easeOutCubic;
  static const bottomSelection = Curves.easeInOutCubic;
  static const pageTurn = Curves.ease;
}

abstract final class AppMotion {
  static bool reduce(bool system) => switch (appdata.settings['motionMode']) {
    'full' => false,
    'reduced' || 'off' => true,
    _ => system,
  };
  static bool get hover => appdata.settings['hoverFeedback'] != false;
  static bool get press => appdata.settings['pressFeedback'] != false;
  static bool chart(BuildContext context) =>
      appdata.settings['chartMotion'] != false &&
      !MediaQuery.disableAnimationsOf(context);
  static bool smooth(BuildContext context) =>
      appdata.settings['smoothScrolling'] != false &&
      !MediaQuery.disableAnimationsOf(context);

  static AnimationStyle sheetStyle(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : AnimationStyle(
          duration: AppDuration.scaled(AppDuration.layout),
          reverseDuration: AppDuration.scaled(AppDuration.standard),
        );

  static AnimationStyle dialogStyle(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : AnimationStyle(
          duration: AppDuration.scaled(AppDuration.fast),
          curve: AppCurves.fade,
          reverseCurve: Curves.easeIn,
        );

  /// Programmatic positioning only. A zero-duration animateTo is invalid.
  static Future<void> scrollTo(
    BuildContext context,
    ScrollController controller,
    double offset,
  ) async {
    if (!controller.hasClients) return;
    final position = controller.position;
    if (!position.hasContentDimensions) return;
    final target = offset.clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (!smooth(context)) {
      controller.jumpTo(target);
      return;
    }
    await controller.animateTo(
      target,
      duration: AppDuration.scaled(AppDuration.standard),
      curve: AppCurves.scroll,
    );
  }
}

abstract final class AppHaptics {
  static bool get enabled => appdata.settings['hapticFeedback'] != false;
  static void lift() {
    if (enabled) HapticFeedback.mediumImpact();
  }

  static void tick() {
    if (enabled) HapticFeedback.selectionClick();
  }

  static void drop() {
    if (enabled) HapticFeedback.lightImpact();
  }
}

/// Accumulate consecutive wheel deltas without accessing a detached controller
/// when an earlier animation completes.
class AppScrollMotion {
  double? _target;
  int _revision = 0;
  void reset() {
    _revision++;
    _target = null;
  }

  void wheel(
    BuildContext context,
    ScrollController controller,
    double delta, {
    double speed = 1,
  }) {
    if (controller.positions.length != 1 || delta == 0) return;
    final position = controller.position;
    if (!position.hasContentDimensions) return;
    final current = position.pixels;
    final base = _target ?? current;
    final raw = base + delta * speed * (1 + (base - current).abs() / 1600);
    final target = raw.clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (!AppMotion.smooth(context)) {
      reset();
      controller.jumpTo(target);
      return;
    }
    if (target == _target) return;
    _target = target;
    final revision = ++_revision;
    final distance = (raw - current).abs();
    final ratio = distance == 0
        ? 1.0
        : ((target - current).abs() / distance).clamp(.1, 1.0);
    controller
        .animateTo(
          target,
          duration: AppDuration.scaled(AppDuration.fast) * ratio,
          curve: Curves.linear,
        )
        .whenComplete(() {
          if (_revision == revision) reset();
        });
  }
}
