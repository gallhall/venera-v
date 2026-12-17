import 'package:flutter/material.dart';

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

  static Duration motion(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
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
  static const tabExit = Duration(milliseconds: 60);
  static const tabEnter = Duration(milliseconds: 100);
  static const bottomSelection = Curves.easeInOutCubic;
  static const pageTurn = Curves.ease;
}

abstract final class AppMotion {
  static AnimationStyle sheetStyle(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: AppDuration.layout,
          reverseDuration: AppDuration.standard,
        );

  static AnimationStyle dialogStyle(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: AppDuration.fast,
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
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.jumpTo(target);
      return;
    }
    await controller.animateTo(
      target,
      duration: AppDuration.standard,
      curve: AppCurves.scroll,
    );
  }
}
