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
  const _SwitchSetting({
    required this.title,
    required this.settingKey,
    this.onChanged,
    this.subtitle,
    this.comicId,
    this.comicSource,
    this.useDeviceSettings = false,
  });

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

    return ListTile(
      title: Text(widget.title),
      subtitle: widget.subtitle == null ? null : Text(widget.subtitle!),
      trailing: Switch(
        value: value,
        onChanged: (value) {
          setState(() {
            _writeSetting(widget.settingKey, value, widget.comicId, widget.comicSource, widget.useDeviceSettings);
          });
          appdata.saveData().then((_) {
            widget.onChanged?.call();
          });
        },
      ),
    );
  }
}

class SelectSetting extends StatefulWidget {
  const SelectSetting({
    super.key,
    required this.title,
    required this.settingKey,
    required this.optionTranslation,
    this.onChanged,
    this.help,
    this.comicId,
    this.comicSource,
    this.useDeviceSettings = false,
  });

  final String title;

  final String settingKey;

  final Map<String, String> optionTranslation;

  final VoidCallback? onChanged;

  final String? help;

  final String? comicId;

  final String? comicSource;

  final bool useDeviceSettings;

  @override
  State<SelectSetting> createState() => _SelectSettingState();
}

class _SelectSettingState extends State<SelectSetting> {
  @override
  Widget build(BuildContext context) {
    var value = _readSetting(widget.settingKey, widget.comicId, widget.comicSource, widget.useDeviceSettings);

    return LayoutBuilder(
      builder: (context, constraints) => InlineSelectTile<String>(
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
  const _SliderSetting({
    required this.title,
    required this.settingsIndex,
    required this.interval,
    required this.min,
    required this.max,
    this.onChanged,
    this.comicId,
    this.comicSource,
    this.useDeviceSettings = false,
  });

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
  const _PopupWindowSetting({required this.title, required this.builder});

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

class _MultiPagesFilter extends StatefulWidget {
  const _MultiPagesFilter({
    required this.title,
    required this.settingsIndex,
    required this.pages,
    this.visiblePagesOnly = false,
  });

  final String title;

  final String settingsIndex;

  // key - name
  final Map<String, String> pages;
  final bool visiblePagesOnly;

  @override
  State<_MultiPagesFilter> createState() => _MultiPagesFilterState();
}

class _MultiPagesFilterState extends State<_MultiPagesFilter> {
  late List<String> keys;
  List<String>? initialVisibleKeys;

  @override
  void initState() {
    keys = List.from(appdata.settings[widget.settingsIndex]);
    keys.remove("");
    if (widget.visiblePagesOnly) {
      keys.retainWhere(widget.pages.containsKey);
      initialVisibleKeys = List.of(keys);
    }
    super.initState();
  }

  @override
  void dispose() {
    super.dispose();
    Future.microtask(() {
      updateSetting();
    });
  }

  var reorderWidgetKey = UniqueKey();
  var scrollController = ScrollController();
  final _key = GlobalKey();

  @override
  Widget build(BuildContext context) {
    var tiles = keys.map((e) => buildItem(e)).toList();

    var view = ReorderableBuilder<String>(
      key: reorderWidgetKey,
      scrollController: scrollController,
      longPressDelay: App.isDesktop
          ? const Duration(milliseconds: 100)
          : const Duration(milliseconds: 500),
      dragChildBoxDecoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        boxShadow: const [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 5,
            offset: Offset(0, 2),
            spreadRadius: 2,
          ),
        ],
      ),
      onReorder: (reorderFunc) {
        setState(() {
          keys = List.from(reorderFunc(keys));
        });
      },
      children: tiles,
      builder: (children) {
        return GridView(
          key: _key,
          controller: scrollController,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 1,
            mainAxisExtent: MediaQuery.textScalerOf(context).scale(56),
          ),
          children: children,
        );
      },
    );

    return SubPage(
      title: widget.title,
      actions: [
        if (keys.length < widget.pages.length)
          TextButton.icon(
            label: Text("Add".tl),
            icon: const Icon(PhosphorIconsRegular.plus),
            onPressed: showAddDialog,
          ),
      ],
      body: view,
    );
  }

  Widget buildItem(String key) {
    Widget removeButton = Padding(
      padding: const EdgeInsets.only(right: 8),
      child: IconButton(
        tooltip: 'Delete'.tl,
        onPressed: () {
          setState(() {
            keys.remove(key);
          });
        },
        icon: const Icon(PhosphorIconsRegular.trash),
      ),
    );

    return ListTile(
      title: Text(widget.pages[key] ?? "(Invalid) $key"),
      key: Key(key),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [removeButton, const Icon(PhosphorIconsRegular.equals)],
      ),
    );
  }

  void showAddDialog() {
    var canAdd = <String, String>{};
    widget.pages.forEach((key, value) {
      if (!keys.contains(key)) {
        canAdd[key] = value;
      }
    });
    var selected = <String>[];
    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return ContentDialog(
              title: "Add".tl,
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: canAdd.entries
                    .map(
                      (e) => CheckboxListTile(
                        value: selected.contains(e.key),
                        title: Text(e.value),
                        key: Key(e.key),
                        onChanged: (value) {
                          setState(() {
                            if (value!) {
                              selected.add(e.key);
                            } else {
                              selected.remove(e.key);
                            }
                          });
                        },
                      ),
                    )
                    .toList(),
              ),
              actions: [
                if (selected.length < canAdd.length)
                  TextButton(
                    child: Text("Select All".tl),
                    onPressed: () {
                      setState(() {
                        selected = canAdd.keys.toList();
                      });
                    },
                  )
                else
                  TextButton(
                    child: Text("Deselect All".tl),
                    onPressed: () {
                      setState(() {
                        selected.clear();
                      });
                    },
                  ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: selected.isNotEmpty
                      ? () {
                          this.setState(() {
                            keys.addAll(selected);
                          });
                          Navigator.pop(context);
                        }
                      : null,
                  child: Text("Add".tl),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void updateSetting() {
    var updated = keys;
    if (widget.visiblePagesOnly) {
      if (listEquals(initialVisibleKeys, keys)) return;
      final configured = List<String>.from(appdata.settings[widget.settingsIndex]);
      final remaining = keys.iterator;
      // The same setting supplies animation sources to Bangumi playback.
      updated = [
        for (final key in configured)
          if (!widget.pages.containsKey(key))
            key
          else if (remaining.moveNext())
            remaining.current,
      ];
      while (remaining.moveNext()) {
        updated.add(remaining.current);
      }
    }
    appdata.settings[widget.settingsIndex] = updated;
    appdata.saveData();
  }
}

class _CallbackSetting extends StatelessWidget {
  const _CallbackSetting({
    required this.title,
    required this.callback,
    required this.actionTitle,
    this.subtitle,
  });

  final String title;

  final String? subtitle;

  final VoidCallback callback;

  final String actionTitle;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(title),
      subtitle: subtitle == null || subtitle!.isEmpty ? null : Text(subtitle!),
      trailing: FilledButton.tonal(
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
  const _SearchTarget({required this.label, required super.child});
  final String? label;

  @override
  bool updateShouldNotify(_SearchTarget oldWidget) => label != oldWidget.label;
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
    final target = context.dependOnInheritedWidgetOfExactType<_SearchTarget>()?.label;
    Widget highlight(Widget row) {
      if (target == null) return row;
      final title = switch (row) {
        _SwitchSetting(:final title) ||
        SelectSetting(:final title) ||
        _SliderSetting(:final title) ||
        _PopupWindowSetting(:final title) ||
        _CallbackSetting(:final title) => title,
        ListTile(title: Text(:final data)) => data,
        _ => null,
      };
      return title == target ? _MatchedSetting(row) : row;
    }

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
