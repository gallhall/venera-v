part of 'settings_page.dart';

/// The layer a setting row edits: a comic's own reader settings, this
/// device's, or (null) the global setting.
ReaderSettingLayer? _layerOf(String? comicId, bool useDeviceSettings) =>
    comicId != null ? ReaderSettingLayer.comic
        : useDeviceSettings ? ReaderSettingLayer.device : null;

dynamic _readSetting(String key, String? comicId, String? comicSource,
    bool useDeviceSettings) {
  var layer = _layerOf(comicId, useDeviceSettings);
  return layer == null ? appdata.settings[key]
      : appdata.settings.reader(comicId, comicSource).valueAt(layer, key);
}

void _writeSetting(String key, dynamic value, String? comicId,
    String? comicSource, bool useDeviceSettings) {
  var layer = _layerOf(comicId, useDeviceSettings);
  if (layer == null) {
    appdata.settings[key] = value;
  } else {
    appdata.settings.reader(comicId, comicSource).set(layer, key, value);
  }
}


class _SwitchSetting extends StatefulWidget {
  _SwitchSetting({
    required _Item item,
    required this.settingKey,
    this.onChanged,
    this.subtitle,
    this.comicId,
    this.comicSource,
    this.useDeviceSettings = false,
  }) : title = item.label, super(key: item.key);

  final String title;

  final String settingKey;

  final VoidCallback? onChanged;

  final String? subtitle;

  final String? comicId;

  final String? comicSource;

  final bool useDeviceSettings;

  @override
  State<_SwitchSetting> createState() => _SwitchSettingState();
}

class _SwitchSettingState extends State<_SwitchSetting> {
  @override
  Widget build(BuildContext context) {
    var value = _readSetting(widget.settingKey, widget.comicId, widget.comicSource, widget.useDeviceSettings);

    assert(value is bool);

    return AppSwitchTile(
      title: Text(widget.title),
      subtitle: widget.subtitle == null ? null : Text(widget.subtitle!),
      value: value,
      onChanged: (value) {
        setState(() {
          _writeSetting(widget.settingKey, value, widget.comicId, widget.comicSource, widget.useDeviceSettings);
        });
        appdata.saveData().then((_) {
          widget.onChanged?.call();
        });
      },
    );
  }
}

class _SelectSetting extends StatefulWidget {
  _SelectSetting({
    required _Item item,
    required this.settingKey,
    required this.optionTranslation,
    this.onChanged,
    this.help,
    this.comicId,
    this.comicSource,
    this.useDeviceSettings = false,
  }) : title = item.label, super(key: item.key);

  final String title;

  final String settingKey;

  final Map<String, String> optionTranslation;

  final VoidCallback? onChanged;

  final String? help;

  final String? comicId;

  final String? comicSource;

  final bool useDeviceSettings;

  @override
  State<_SelectSetting> createState() => _SelectSettingState();
}

class _SelectSettingState extends State<_SelectSetting> {
  @override
  Widget build(BuildContext context) {
    var value = _readSetting(widget.settingKey, widget.comicId, widget.comicSource, widget.useDeviceSettings);

    return LayoutBuilder(
      builder: (context, constraints) => InlineSelectTile<String>(
        adaptive: true,
        inlineValue: constraints.maxWidth >= MediaQuery.textScalerOf(context).scale(16) * 30,
        title: Row(
          children: [
            Flexible(child: Text(widget.title)),
            const SizedBox(width: 4),
            if (widget.help != null)
              IconButton(
                icon: const Icon(PhosphorIconsRegular.question),
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (context) {
                      return ContentDialog(
                        title: "Help".tl,
                        content: Text(
                          widget.help!,
                        ).paddingHorizontal(16).fixWidth(double.infinity),
                        actions: [
                          FilledButton(
                            onPressed: context.pop,
                            child: Text("OK".tl),
                          ),
                        ],
                      );
                    },
                  );
                },
                iconSize: 18,
                tooltip: "Help".tl,
              ),
          ],
        ),
        options: widget.optionTranslation,
        selected: value,
        sheetTitle: widget.title,
        onChanged: (value) {
          setState(() {
            _writeSetting(widget.settingKey, value, widget.comicId, widget.comicSource, widget.useDeviceSettings);
          });
          appdata.saveData();
          widget.onChanged?.call();
        },
      ),
    );
  }
}

class _SliderSetting extends StatefulWidget {
  _SliderSetting({
    required _Item item,
    required this.settingsIndex,
    required this.interval,
    required this.min,
    required this.max,
    this.onChanged,
    this.comicId,
    this.comicSource,
    this.useDeviceSettings = false,
  }) : title = item.label, super(key: item.key);

  final String title;

  final String settingsIndex;

  final double interval;

  final double min;

  final double max;

  final VoidCallback? onChanged;

  final String? comicId;

  final String? comicSource;

  final bool useDeviceSettings;

  @override
  State<_SliderSetting> createState() => _SliderSettingState();
}

class _SliderSettingState extends State<_SliderSetting> {
  @override
  Widget build(BuildContext context) {
    var value =
        (_readSetting(widget.settingsIndex, widget.comicId, widget.comicSource, widget.useDeviceSettings))
            .toDouble();
    return ListTile(
      title: Text(widget.title, softWrap: true, maxLines: 2),
      trailing: Text(value.toString(), style: ts.s12),
      subtitle: Slider(
        value: value,
        onChanged: (value) {
          if (value.toInt() == value) {
            setState(() {
              _writeSetting(widget.settingsIndex, value.toInt(), widget.comicId, widget.comicSource, widget.useDeviceSettings);
              appdata.saveData();
            });
          } else {
            setState(() {
              _writeSetting(widget.settingsIndex, value, widget.comicId, widget.comicSource, widget.useDeviceSettings);
              appdata.saveData();
            });
          }
          widget.onChanged?.call();
        },
        divisions: ((widget.max - widget.min) / widget.interval).toInt(),
        min: widget.min,
        max: widget.max,
      ),
    );
  }
}

class _PopupWindowSetting extends StatelessWidget {
  _PopupWindowSetting({required _Item item, required this.builder}) : title = item.label, super(key: item.key);

  final Widget Function() builder;

  final String title;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(title),
      trailing: const Icon(PhosphorIconsRegular.caretRight),
      onTap: () {
        showSubPage(App.rootContext, builder());
      },
    );
  }
}

class _CallbackSetting extends StatelessWidget {
  _CallbackSetting({
    required _Item item,
    required this.callback,
    required this.actionTitle,
    this.destructive = false,
    this.subtitle,
  }) : title = item.label, super(key: item.key);

  final String title;

  final String? subtitle;

  final VoidCallback callback;

  final String actionTitle;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(title),
      subtitle: subtitle == null || subtitle!.isEmpty ? null : Text(subtitle!),
      trailing: FilledButton.tonal(
        style: destructive ? FilledButton.styleFrom(
          foregroundColor: context.colorScheme.error,
          backgroundColor: context.colorScheme.errorContainer,
        ) : null,
        onPressed: callback,
        child: Text(actionTitle),
      ).minimumHeight(28),
      onTap: callback,
    );
  }
}

// Carries visibility into the group so its divider collapses with the row.
class _SettingsVisibility extends StatelessWidget {
  const _SettingsVisibility({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) => CollapsibleBody(
    expanded: visible,
    builder: (context) => child,
  );
}

/// Reveal a matching row once, without moving the page on later edits.
class _SearchTarget extends InheritedWidget {
  const _SearchTarget({required this.item, required super.child});
  final _Item? item;

  @override
  bool updateShouldNotify(_SearchTarget oldWidget) => item != oldWidget.item;
}

class _MatchedSetting extends StatefulWidget {
  const _MatchedSetting(this.child);
  final Widget child;

  @override
  State<_MatchedSetting> createState() => _MatchedSettingState();
}

class _MatchedSettingState extends State<_MatchedSetting> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Scrollable.ensureVisible(context, alignment: .35);
    });
  }

  @override
  Widget build(BuildContext context) => Material(
    color: context.colorScheme.secondaryContainer,
    borderRadius: BorderRadius.circular(AppRadius.md),
    child: widget.child,
  );
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({this.title, this.icon, required this.children});

  final String? title;
  final IconData? icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final target = context.dependOnInheritedWidgetOfExactType<_SearchTarget>()?.item;
    Widget highlight(Widget row) => target != null && row.key == target.key
        ? _MatchedSetting(row)
        : row;

    final rows = <Widget>[];
    var hasPrevious = false;
    for (final child in children) {
      if (child is SizedBox && child.width == 0 && child.height == 0) {
        continue;
      }
      final divider = hasPrevious;
      if (child is _SettingsVisibility) {
        rows.add(CollapsibleBody(
          expanded: child.visible,
          builder: (context) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (divider) const Divider(height: 1, indent: 16, endIndent: 16),
              highlight(child.child),
            ],
          ),
        ));
        hasPrevious = hasPrevious || child.visible;
      } else {
        if (divider) {
          rows.add(const Divider(height: 1, indent: 16, endIndent: 16));
        }
        rows.add(highlight(child));
        hasPrevious = true;
      }
    }
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(left: 28, top: 16, bottom: 8),
              child: Row(
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 20, color: context.colorScheme.primary),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      title!,
                      style: ts.s14.copyWith(
                        fontWeight: FontWeight.w600,
                        color: context.colorScheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          AppCard(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: ListTileTheme.merge(
              subtitleTextStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: context.colorScheme.onSurfaceVariant,
              ),
              horizontalTitleGap: AppSpacing.md,
              tileColor: Colors.transparent,
              selectedTileColor: Colors.transparent,
              child: Column(mainAxisSize: MainAxisSize.min, children: rows),
            ),
          ),
        ],
      ),
    );
  }
}
