part of 'settings_page.dart';

class AppearanceSettings extends StatefulWidget {
  const AppearanceSettings({super.key});

  @override
  State<AppearanceSettings> createState() => _AppearanceSettingsState();
}

class _AppearanceSettingsState extends State<AppearanceSettings> {
  void _choose(String key, String value) {
    if (appdata.settings[key] == value) return;
    setState(() => appdata.settings[key] = value);
    appdata.saveData();
    App.forceRebuild();
  }

  Future<void> _pickCustomColor(BuildContext context) async {
    final picked = await showDialog<Color>(
      context: context,
      builder: (dialog) =>
          _CustomThemeColorDialog(initial: customThemeSeed(appdata.settings)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      appdata.settings['color'] = 'custom';
      appdata.settings['customThemeColor'] = picked.toARGB32();
    });
    appdata.saveData();
    App.forceRebuild();
  }

  @override
  Widget build(BuildContext context) {
    return AppContentWidth(
      maxWidth: 800,
      child: SmoothCustomScrollView(
        slivers: [
          SliverAppbar(title: Text("Appearance".tl)),
          _SettingsGroup(
            children: [
              _ThemeChoices(
                key: _Item.themeMode.key,
                title: _Item.themeMode.label,
                selected: appdata.settings['theme_mode'],
                options: {
                  'system': 'Follow system'.tl,
                  'light': 'Light'.tl,
                  'dark': 'Dark'.tl,
                },
                onChanged: (value) => _choose('theme_mode', value),
              ),
              _SwitchSetting(
                item: _Item.pureBlackDarkMode,
                settingKey: 'pureBlackDarkMode',
                onChanged: App.forceRebuild,
              ),
              _ThemeChoices(
                key: _Item.themeColor.key,
                title: _Item.themeColor.label,
                selected: appdata.settings['color'],
                options: {
                  'system': 'Follow system'.tl,
                  'red': 'Red'.tl,
                  'pink': 'Pink'.tl,
                  'purple': 'Purple'.tl,
                  'green': 'Green'.tl,
                  'orange': 'Orange'.tl,
                  'blue': 'Blue'.tl,
                  'custom': 'Custom'.tl,
                },
                swatches: true,
                onChanged: (value) {
                  if (value == 'custom') {
                    _pickCustomColor(context);
                  } else {
                    _choose('color', value);
                  }
                },
              ),
              InlineSelectTile<double>(
                key: _Item.fontSizeScale.key,
                title: Text(_Item.fontSizeScale.label),
                options: {
                  0.9: 'Small'.tl,
                  1.0: 'Standard'.tl,
                  1.1: 'Large'.tl,
                  1.2: 'Extra large'.tl,
                },
                selected: fontScaleOf(appdata.settings['fontSizeScale']),
                onChanged: (value) {
                  setState(() => appdata.settings['fontSizeScale'] = value);
                  appdata.saveData();
                  App.forceRebuild();
                },
              ),
              _SelectSetting(
                item: _Item.uiCornerRadius,
                settingKey: 'uiCornerRadius',
                optionTranslation: {
                  'sharp': 'Sharp'.tl,
                  'standard': 'Standard'.tl,
                  'rounded': 'Rounded'.tl,
                },
                onChanged: App.forceRebuild,
              ),
            ],
          ),
          _SettingsGroup(
            title: 'Motion and feedback'.tl,
            icon: PhosphorIconsRegular.waveSine,
            children: [
              _SelectSetting(
                item: _Item.motionMode,
                settingKey: 'motionMode',
                optionTranslation: {
                  'system': 'Follow system'.tl,
                  'full': 'Full motion'.tl,
                  'reduced': 'Reduce motion'.tl,
                  'off': 'Off'.tl,
                },
                onChanged: App.forceRebuild,
              ),
              _SelectSetting(
                item: _Item.motionSpeed,
                settingKey: 'motionSpeed',
                optionTranslation: {
                  'slow': 'Slower'.tl,
                  'standard': 'Standard'.tl,
                  'fast': 'Faster'.tl,
                },
                onChanged: App.forceRebuild,
              ),
              _SwitchSetting(
                item: _Item.pressFeedback,
                settingKey: 'pressFeedback',
                onChanged: App.forceRebuild,
              ),
              _SwitchSetting(
                item: _Item.hoverFeedback,
                settingKey: 'hoverFeedback',
                onChanged: App.forceRebuild,
              ),
              _SwitchSetting(
                item: _Item.hapticFeedback,
                settingKey: 'hapticFeedback',
                onChanged: App.forceRebuild,
              ),
              _SwitchSetting(
                item: _Item.chartMotion,
                settingKey: 'chartMotion',
                onChanged: App.forceRebuild,
              ),
              _SwitchSetting(
                item: _Item.smoothScrolling,
                settingKey: 'smoothScrolling',
                onChanged: App.forceRebuild,
              ),
            ],
          ),
          _SettingsGroup(
            children: [_LauncherIconPicker(key: _Item.launcherIcon.key)],
          ),
          SliverToBoxAdapter(
            child: SizedBox(height: context.padding.bottom + 16),
          ),
        ],
      ),
    );
  }
}

class _LauncherIconPicker extends StatefulWidget {
  const _LauncherIconPicker({super.key});

  @override
  State<_LauncherIconPicker> createState() => _LauncherIconPickerState();
}

class _LauncherIconPickerState extends State<_LauncherIconPicker> {
  @override
  void initState() {
    super.initState();
    unawaited(launcherIcons.confirmSelection());
  }

  Future<void> _choose(BuildContext context, LauncherIcon icon) async {
    try {
      await launcherIcons.select(icon);
    } catch (e) {
      Log.warning('Launcher icon', 'Selection failed: $e');
      if (context.mounted) {
        context.showMessage(message: 'Could not change the app icon'.tl);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    final note = App.isMacOS
        ? 'Changes the Dock and menu bar icons while running.'
        : App.isDesktop
        ? 'Changes the window and tray icons. Existing shortcuts stay the same.'
        : App.isAndroid
        ? 'The icon updates when you leave the app.'
        : null;
    return ListenableBuilder(
      listenable: launcherIcons,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _Item.launcherIcon.label,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final minWidth = MediaQuery.textScalerOf(context).scale(84);
                final columns = width >= 5 * minWidth
                    ? 5
                    : width >= 3 * minWidth
                    ? 3
                    : 2;
                return Wrap(
                  runSpacing: 14,
                  children: [
                    for (final icon in LauncherIcon.values)
                      SizedBox(
                        width: width / columns,
                        child: _choice(context, icon),
                      ),
                  ],
                );
              },
            ),
            if (note != null) ...[
              const SizedBox(height: 12),
              Text(
                note.tl,
                style: ts.s12.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _choice(BuildContext context, LauncherIcon icon) {
    final colors = context.colorScheme;
    final selected = icon == launcherIcons.current;
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: launcherIcons.busy ? null : () => _choose(context, icon),
        child: Column(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 76),
              child: AspectRatio(
                aspectRatio: 1,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    AnimatedContainer(
                      duration: AppDuration.motion(
                        context,
                        AppDuration.feedback,
                      ),
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        border: Border.all(
                          width: 2,
                          color: selected ? colors.primary : Colors.transparent,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        child: Image.asset(
                          icon.preview,
                          excludeFromSemantics: true,
                          filterQuality: FilterQuality.medium,
                        ),
                      ),
                    ),
                    if (selected)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: CircleAvatar(
                          radius: 11,
                          backgroundColor: colors.primary,
                          child: Icon(
                            PhosphorIconsRegular.check,
                            size: 13,
                            color: colors.onPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              icon.label.tl,
              textAlign: TextAlign.center,
              style: ts.s14.copyWith(
                color: selected ? colors.primary : colors.onSurfaceVariant,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemeChoices extends StatelessWidget {
  const _ThemeChoices({
    super.key,
    required this.title,
    required this.selected,
    required this.options,
    required this.onChanged,
    this.swatches = false,
  });

  final String title;
  final String? selected;
  final Map<String, String> options;
  final ValueChanged<String> onChanged;
  final bool swatches;

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              if (swatches)
                Text(
                  options[selected] ?? '',
                  style: ts.s14.copyWith(color: colors.primary),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (swatches)
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final perRow = width >= 44 * options.length
                    ? options.length
                    : 4;
                return Wrap(
                  runSpacing: 6,
                  children: [
                    for (final option in options.entries)
                      SizedBox(
                        width: (width / perRow).clamp(0.0, 60.0),
                        child: Center(
                          child: Tooltip(
                            message: option.value,
                            excludeFromSemantics: true,
                            child: _button(
                              context,
                              option,
                              _swatch(context, option.key),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final option in options.entries)
                  Expanded(
                    child: _button(context, option, _preview(context, option)),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _button(
    BuildContext context,
    MapEntry<String, String> option,
    Widget child,
  ) {
    return Semantics(
      label: option.value,
      selected: selected == option.key,
      inMutuallyExclusiveGroup: true,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(
          swatches ? AppRadius.pill : AppRadius.md,
        ),
        onTap: () => onChanged(option.key),
        child: ExcludeSemantics(child: child),
      ),
    );
  }

  Widget _swatch(BuildContext context, String key) {
    final active = key == selected;
    final isCustom = key == 'custom';
    final color = isCustom
        ? customThemeSeed(appdata.settings)
        : themeSeeds[key];
    final ink = color == null || color.computeLuminance() < .18
        ? Colors.white
        : Colors.black87;
    return AnimatedContainer(
      duration: AppDuration.motion(context, AppDuration.feedback),
      margin: const EdgeInsets.all(3),
      width: 42,
      height: 42,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          width: 2,
          color: active ? context.colorScheme.primary : Colors.transparent,
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          gradient: color == null
              ? const SweepGradient(
                  colors: [
                    Colors.blue,
                    Colors.purple,
                    Colors.pink,
                    Colors.orange,
                    Colors.green,
                    Colors.blue,
                  ],
                )
              : null,
        ),
        child: active
            ? Icon(PhosphorIconsRegular.check, color: ink, size: 17)
            : isCustom
            ? Icon(PhosphorIconsRegular.palette, color: ink, size: 17)
            : null,
      ),
    );
  }

  Widget _preview(BuildContext context, MapEntry<String, String> option) {
    final colors = context.colorScheme;
    final active = option.key == selected;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        children: [
          AnimatedContainer(
            duration: AppDuration.motion(context, AppDuration.feedback),
            constraints: const BoxConstraints(maxWidth: 148),
            height: 84,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(
                color: active ? colors.primary : colors.outlineVariant,
                width: active ? 2 : 1,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.sm),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _MiniScreen(dark: option.key == 'dark'),
                  if (option.key == 'system')
                    const ClipRect(
                      clipper: _RightHalf(),
                      child: _MiniScreen(dark: true),
                    ),
                  if (active)
                    Positioned(
                      right: 5,
                      bottom: 5,
                      child: CircleAvatar(
                        radius: 10,
                        backgroundColor: colors.primary,
                        child: Icon(
                          PhosphorIconsRegular.check,
                          color: colors.onPrimary,
                          size: 12,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            option.value,
            textAlign: TextAlign.center,
            style: ts.s14.copyWith(
              color: active ? colors.primary : colors.onSurfaceVariant,
              fontWeight: active ? FontWeight.w600 : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniScreen extends StatelessWidget {
  const _MiniScreen({required this.dark});
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final accent = context.colorScheme.primary;
    final ink = dark ? Colors.white : Colors.black;
    return ColoredBox(
      color: dark ? const Color(0xff191b21) : const Color(0xfff5f6fa),
      child: Padding(
        padding: const EdgeInsets.all(9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FractionallySizedBox(
              widthFactor: .55,
              child: Container(
                height: 5,
                decoration: BoxDecoration(
                  color: ink.withValues(alpha: .65),
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
              ),
            ),
            const SizedBox(height: 7),
            Expanded(
              child: Row(
                children: [
                  for (final opacity in [.78, .42, .2])
                    Expanded(
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                        decoration: BoxDecoration(
                          color: Color.alphaBlend(
                            accent.withValues(alpha: opacity),
                            dark ? Colors.grey.shade700 : Colors.white,
                          ),
                          borderRadius: BorderRadius.circular(AppRadius.xs),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            FractionallySizedBox(
              widthFactor: .8,
              child: Container(height: 3, color: ink.withValues(alpha: .2)),
            ),
          ],
        ),
      ),
    );
  }
}

class _RightHalf extends CustomClipper<Rect> {
  const _RightHalf();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(size.width / 2, 0, size.width / 2, size.height);

  @override
  bool shouldReclip(_RightHalf oldClipper) => false;
}

class _CustomThemeColorDialog extends StatefulWidget {
  const _CustomThemeColorDialog({required this.initial});

  final Color initial;

  @override
  State<_CustomThemeColorDialog> createState() =>
      _CustomThemeColorDialogState();
}

class _CustomThemeColorDialogState extends State<_CustomThemeColorDialog> {
  static const _presets = <Color>[
    Color(0xFF009688),
    Color(0xFF3F51B5),
    Color(0xFF00BCD4),
    Color(0xFFFFC107),
    Color(0xFFFF5722),
    Color(0xFF795548),
    Color(0xFFE91E63),
    Color(0xFF8BC34A),
  ];

  late HSLColor hsl = HSLColor.fromColor(widget.initial);
  late final TextEditingController hex = TextEditingController(
    text: _formatHex(widget.initial),
  );

  static String _formatHex(Color c) =>
      c.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase();

  @override
  void dispose() {
    hex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = hsl.toColor();
    return ContentDialog(
      title: 'Custom theme color'.tl,
      content: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: current,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: context.colorScheme.outlineVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: hex,
                    decoration: InputDecoration(
                      labelText: 'Hex',
                      prefixText: '#',
                      border: AppRadius.inputBorder,
                      isDense: true,
                    ),
                    maxLength: 6,
                    onChanged: (value) {
                      final parsed = int.tryParse(value.trim(), radix: 16);
                      if (value.trim().length == 6 && parsed != null) {
                        setState(() {
                          hsl = HSLColor.fromColor(Color(0xFF000000 | parsed));
                        });
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final color in _presets)
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() {
                      hsl = HSLColor.fromColor(color);
                      hex.text = _formatHex(color);
                    }),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: current.toARGB32() == color.toARGB32()
                              ? context.colorScheme.onSurface
                              : Colors.transparent,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text('Hue'.tl, style: ts.s12),
            Slider(
              value: hsl.hue,
              min: 0,
              max: 360,
              onChanged: (v) => setState(() {
                hsl = hsl.withHue(v);
                hex.text = _formatHex(hsl.toColor());
              }),
            ),
            Text('Saturation'.tl, style: ts.s12),
            Slider(
              value: hsl.saturation,
              min: 0,
              max: 1,
              onChanged: (v) => setState(() {
                hsl = hsl.withSaturation(v);
                hex.text = _formatHex(hsl.toColor());
              }),
            ),
            Text('Lightness'.tl, style: ts.s12),
            Slider(
              value: hsl.lightness,
              min: 0.15,
              max: 0.85,
              onChanged: (v) => setState(() {
                hsl = hsl.withLightness(v);
                hex.text = _formatHex(hsl.toColor());
              }),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Cancel'.tl),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, hsl.toColor()),
          child: Text('Confirm'.tl),
        ),
      ],
    );
  }
}
