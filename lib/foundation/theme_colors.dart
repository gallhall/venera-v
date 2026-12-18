import 'package:flutter/material.dart';
import 'package:venera/foundation/appdata.dart';

const themeSeeds = <String, Color>{
  'red': Colors.red,
  'pink': Colors.pink,
  'purple': Colors.purple,
  'green': Colors.green,
  'orange': Colors.orange,
  'blue': Colors.blue,
  'yellow': Colors.yellow,
  'cyan': Colors.cyan,
};

Color customThemeSeed(Settings settings) {
  final raw = settings['customThemeColor'];
  return raw is int ? Color(raw).withAlpha(0xFF) : Colors.blue;
}

Color resolveThemeSeed(Settings settings, Color? systemPrimary) {
  final key = settings['color'];
  if (key == 'custom') return customThemeSeed(settings);
  if (key == 'system' && systemPrimary != null) return systemPrimary;
  return themeSeeds[key] ?? Colors.blue;
}

double radiusScaleOf(String? mode) => switch (mode) {
  'sharp' => 0.15,
  'rounded' => 1.75,
  _ => 1.0,
};

double fontScaleOf(dynamic value) =>
    value is num ? value.toDouble().clamp(0.85, 1.25) : 1.0;
