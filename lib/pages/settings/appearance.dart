part of 'settings_page.dart';

class AppearanceSettings extends StatefulWidget {
  const AppearanceSettings({super.key});

  @override
  State<AppearanceSettings> createState() => _AppearanceSettingsState();
}

class _AppearanceSettingsState extends State<AppearanceSettings> {
  @override
  Widget build(BuildContext context) {
    return AppContentWidth(maxWidth: 800, child: SmoothCustomScrollView(
      slivers: [
        SliverAppbar(title: Text("Appearance".tl)),
        _SettingsGroup(
          children: [
            _SelectSetting(
              item: _Item.themeMode,
              settingKey: "theme_mode",
              optionTranslation: {
                "system": "Follow system".tl,
                "light": "Light".tl,
                "dark": "Dark".tl,
              },
              onChanged: () async {
                App.forceRebuild();
              },
            ),
            _SwitchSetting(
              item: _Item.pureBlackDarkMode,
              settingKey: 'pureBlackDarkMode',
              onChanged: App.forceRebuild,
            ),
            _SelectSetting(
              item: _Item.themeColor,
              settingKey: "color",
              optionTranslation: {
                "system": "Follow system".tl,
                "red": "Red".tl,
                "pink": "Pink".tl,
                "purple": "Purple".tl,
                "green": "Green".tl,
                "orange": "Orange".tl,
                "blue": "Blue".tl,
              },
              onChanged: () async {
                await App.init();
                App.forceRebuild();
              },
            ),
          ],
        ),
        SliverToBoxAdapter(
          child: SizedBox(height: context.padding.bottom + 16),
        ),
      ],
    ));
  }
}
