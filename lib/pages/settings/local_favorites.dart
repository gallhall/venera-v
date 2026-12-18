part of 'settings_page.dart';

class LocalFavoritesSettings extends StatefulWidget {
  const LocalFavoritesSettings({super.key});

  @override
  State<LocalFavoritesSettings> createState() => _LocalFavoritesSettingsState();
}

class _LocalFavoritesSettingsState extends State<LocalFavoritesSettings> {
  @override
  Widget build(BuildContext context) {
    return AppContentWidth(maxWidth: 800, child: SmoothCustomScrollView(
      slivers: [
        SliverAppbar(title: Text("Local Favorites".tl)),
        _SettingsGroup(
          children: [
            _SwitchSetting(
              item: _Item.showLocalFavoritesBeforeNetworkFavorites,
              settingKey: "localFavoritesFirst",
            ),
            _SwitchSetting(
              item: _Item.autoCloseFavoritePanelAfterOperation,
              settingKey: "autoCloseFavoritePanel",
            ),
            _SelectSetting(
              item: _Item.addNewFavoriteTo,
              settingKey: "newFavoriteAddTo",
              optionTranslation: {
                "start": "Start".tl,
                "end": "End".tl,
              },
            ),
            _SelectSetting(
              item: _Item.moveFavoriteAfterReading,
              settingKey: "moveFavoriteAfterRead",
              optionTranslation: {
                "none": "None".tl,
                "end": "End".tl,
                "start": "Start".tl,
              },
            ),
            _SelectSetting(
              item: _Item.quickFavorite,
              settingKey: "quickFavorite",
              help:
                  "Long press on the favorite button to quickly add to this folder"
                      .tl,
              optionTranslation: {
                for (var e in LocalFavoritesManager().folderNames) e: e
              },
            ),
            _CallbackSetting(
              item: _Item.deleteAllUnavailableLocalFavoriteItems,
              callback: () async {
                var controller = showLoadingDialog(context);
                var count = await LocalFavoritesManager().removeInvalid();
                controller.close();
                context.showMessage(
                    message: "Deleted @a favorite items.".tlParams({'a': count}));
              },
              actionTitle: 'Delete'.tl,
              destructive: true,
            ),
            _SelectSetting(
              item: _Item.clickFavorite,
              settingKey: "onClickFavorite",
              optionTranslation: {
                "viewDetail": "View Detail".tl,
                "read": "Read".tl,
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
