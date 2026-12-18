part of 'components.dart';

/// Corner radii. Pick by role, not by look.
abstract final class AppRadius {
  // Read at build time, including in const widgets. Changing the setting
  // rebuilds the app, so stored shapes must not capture the old scale.
  static double get _scale => radiusScaleOf(
    appdata.settings['uiCornerRadius'] as String?,
  );

  static double get xs => 4 * _scale;
  static double get sm => 8 * _scale; // covers, chips, menu entries
  static double get md => 12 * _scale; // fields, buttons, selected rows
  static double get lg => 16 * _scale; // cards, grouped panels
  static double get xl => 28 * _scale; // dialogs, sheets, side panels

  static OutlineInputBorder get inputBorder =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(md));

  // Tracks, chart bars and intentionally round controls keep their shape.
  static const double track = 4;
  static const double pill = 999;
}

/// 4-dp spacing steps for new code.
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;

  /// Horizontal page gutter.
  static const double gutter = 16;
}
