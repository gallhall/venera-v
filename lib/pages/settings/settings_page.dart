import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'package:crypto/crypto.dart';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:share_plus/share_plus.dart' as share;
import 'package:url_launcher/url_launcher.dart' show LaunchMode, launchUrl;
import 'package:url_launcher/url_launcher_string.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/theme_colors.dart';
import 'package:venera/foundation/launcher_icon.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_caches.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/bangumi/bangumi.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_source/source_speed.dart';
import 'package:venera/foundation/danmaku/bilibili_account.dart';
import 'package:venera/foundation/danmaku/dandanplay_api.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/home_layout.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/platform/platform_capabilities.dart';
import 'package:venera/network/app_dio.dart' show CancelToken;
import 'package:venera/pages/bangumi/bangumi_panel.dart';
import 'package:venera/pages/bilibili/bilibili_account_widgets.dart';
import 'package:venera/pages/settings/storage_cache_page.dart';
import 'package:venera/foundation/sync/sync_controller.dart';
import 'package:venera/pages/sync_page.dart';
import 'package:venera/pages/video/danmaku_icon.dart';
import 'package:venera/pages/video/video_test_page.dart';
import 'package:venera/utils/app_update.dart';
import 'package:venera/utils/portable_update.dart';
import 'package:venera/utils/data.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/translations.dart';

part 'reader.dart';
part 'catalog.dart';
part 'explore_settings.dart';
part 'layout_editor.dart';
part 'setting_components.dart';
part 'appearance.dart';
part 'local_favorites.dart';
part 'app.dart';
part 'backup_history.dart';
part 'about.dart';
part 'update_task.dart';
part 'network.dart';
part 'debug.dart';
part 'danmaku.dart';

enum _SettingsCategory {
  explore('Explore and home', PhosphorIconsRegular.compass),
  reading('Comic reader', PhosphorIconsRegular.bookOpen, ['Reader']),
  appearance('Appearance', PhosphorIconsRegular.palette),
  favorites('Local Favorites', PhosphorIconsRegular.books),
  storage('Storage and cache', PhosphorIconsRegular.hardDrives, [
    'Clear cache',
    'Clear all caches',
  ]),
  network('Network', PhosphorIconsRegular.globe, [
    'Server Name Indication',
    'Enable DNS Overrides',
  ]),
  danmaku('Danmaku', null, [
    'DanDanPlay credentials',
    'DanDanPlay App ID',
    'DanDanPlay App Secret',
  ]),
  about('About', PhosphorIconsRegular.info, ['GitHub', 'Telegram']),
  debug('Advanced settings', PhosphorIconsRegular.bug, ['Debug']),
  language('Language', PhosphorIconsRegular.translate, [
    'English',
    '简体中文',
    '繁體中文',
  ]),
  video('Video playback', PhosphorIconsRegular.videoCamera, ['BT playback']),
  bangumi('Bangumi', PhosphorIconsRegular.televisionSimple, [
    'Bangumi Account',
    '番组计划',
  ]),
  bangumiNetwork('Advanced network settings', PhosphorIconsRegular.globe),
  bilibili('Bilibili', PhosphorIconsRegular.monitorPlay, [
    'Bilibili Account',
    'B站',
    '哔哩哔哩',
  ]),
  downloads('Download settings', PhosphorIconsRegular.downloadSimple),
  sync('Sync and backup', PhosphorIconsRegular.cloudArrowUp, [
    'WebDAV',
    'Data Sync',
    'Two-way Sync',
    'Restore Full Backup',
    'Upload Full Backup Automatically',
    'Skip Setting Fields',
    'Sync settings',
  ]),
  transfer('Import and export', PhosphorIconsRegular.arrowsLeftRight),
  privacy('Privacy and security', PhosphorIconsRegular.shieldCheck, [
    'Biometrics',
    '生物识别',
    '生物辨識',
    'Face ID',
    '指纹',
  ]);

  const _SettingsCategory(this.title, this.icon, [this.aliases = const []]);
  final String title;
  final IconData? icon;
  final List<String> aliases;

  Widget buildPage() => switch (this) {
    explore => const ExploreSettings(),
    reading => const ReaderSettingsPage(),
    appearance => const AppearanceSettings(),
    favorites => const LocalFavoritesSettings(),
    network => const NetworkSettings(),
    danmaku => const DanmakuSettings(),
    about => const AboutSettings(),
    debug => const DebugPage(),
    sync => const WebdavSettings(),
    _ => AppSettings._(this),
  };

  ({String label, _Item? item})? match(String query) {
    bool matches(String text) =>
        text.toLowerCase().contains(query) ||
        text.tl.toLowerCase().contains(query);
    if (matches(title)) return (label: title.tl, item: null);
    for (final item in _Item.values) {
      if (item.category == this && matches(item.title) && item.visible()) {
        return (label: item.label, item: item);
      }
    }
    for (final alias in aliases) {
      if (matches(alias)) return (label: alias.tl, item: null);
    }
    return null;
  }
}

Widget? restoredSetting(String name) {
  final entry = _SettingsCategory.values
      .where((e) => e.name == name)
      .firstOrNull;
  return entry == null ? null : Material(child: entry.buildPage());
}

String? settingName(Widget page) {
  if (page is AppSettings) return page._category.name;
  for (final category in _SettingsCategory.values) {
    if (category.buildPage().runtimeType == page.runtimeType) {
      return category.name;
    }
  }
  return null;
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({this.initialPage = -1, super.key});

  final int initialPage;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage>
    implements SessionParticipant {
  @override
  SessionMap get updateLocation => {
    'kind': 'settings',
    'category': _current?.name,
  };

  _SettingsCategory? _current;
  _Item? _target;

  final _search = TextEditingController();
  final _scroll = ScrollController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void filter(String value) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _query = value.trim().toLowerCase());
  }

  ColorScheme get colors => Theme.of(context).colorScheme;

  bool get enableTwoViews => context.width > 720;

  @override
  void initState() {
    final saved = RestoredLocation.of(context)['category'];
    _current = _SettingsCategory.values
        .where((c) => c.name == saved)
        .firstOrNull;
    final index = widget.initialPage;
    if (index >= 0 && index <= _SettingsCategory.debug.index) {
      _current = _SettingsCategory.values[index];
    }
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return Material(child: buildBody());
  }

  Widget buildBody() {
    if (enableTwoViews) {
      return Row(
        children: [
          SizedBox(width: 280, height: double.infinity, child: buildLeft()),
          Container(
            height: double.infinity,
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: context.colorScheme.outlineVariant,
                  width: 0.6,
                ),
              ),
            ),
          ),
          Expanded(child: AppContentWidth(maxWidth: 800, child: buildRight())),
        ],
      );
    } else {
      return buildLeft();
    }
  }

  Widget buildLeft() {
    return Material(
      child: Column(
        children: [
          SizedBox(height: MediaQuery.of(context).padding.top),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Row(
              children: [
                const SizedBox(width: 8),
                Tooltip(
                  message: "Back".tl,
                  child: IconButton(
                    icon: const Icon(PhosphorIconsRegular.arrowLeft),
                    onPressed: context.pop,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    "Settings".tl,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ts.s20,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: TextField(
              controller: _search,
              onChanged: filter,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                hintText: 'Search settings'.tl,
                prefixIcon: const Icon(
                  PhosphorIconsRegular.magnifyingGlass,
                  size: 20,
                ),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear'.tl,
                        icon: const Icon(PhosphorIconsRegular.x, size: 18),
                        onPressed: () {
                          _search.clear();
                          filter('');
                        },
                      ),
                filled: true,
                fillColor: colors.surfaceContainerHigh,
                border: OutlineInputBorder(
                  borderSide: BorderSide.none,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
              ),
            ),
          ),
          Expanded(child: buildCategories()),
        ],
      ),
    );
  }

  Widget? summary(_SettingsCategory category) {
    Widget label(String text) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: ts.s14.copyWith(color: colors.onSurfaceVariant),
    );
    switch (category) {
      case _SettingsCategory.about:
        return label('v${App.version}');
      case _SettingsCategory.language:
        return label(switch (appdata.settings['language']) {
          'zh-CN' => '简体中文',
          'zh-TW' => '繁體中文',
          'en-US' => 'English',
          _ => 'Follow system'.tl,
        });
      case _SettingsCategory.appearance:
        return label(switch (appdata.settings['theme_mode']) {
          'light' => 'Light'.tl,
          'dark' => 'Dark'.tl,
          _ => 'Follow system'.tl,
        });
      case _SettingsCategory.bangumi:
        return ListenableBuilder(
          listenable: BangumiManager(),
          builder: (_, _) => label(
            (BangumiManager().isLoggedIn ? 'Logged in' : 'Not logged in').tl,
          ),
        );
      case _SettingsCategory.bilibili:
        final account = BilibiliAccount.instance;
        return FutureBuilder<void>(
          future: account.ready,
          builder: (_, snapshot) =>
              snapshot.connectionState != ConnectionState.done
              ? const SizedBox.shrink()
              : ListenableBuilder(
                  listenable: account,
                  builder: (_, _) => label(
                    (account.session != null ? 'Logged in' : 'Not logged in')
                        .tl,
                  ),
                ),
        );
      default:
        return null;
    }
  }

  Widget buildCategories() {
    final groups = {
      'Personalization': [
        _SettingsCategory.appearance,
        _SettingsCategory.explore,
        _SettingsCategory.language,
      ],
      'Reading and playback': [
        _SettingsCategory.reading,
        _SettingsCategory.video,
        _SettingsCategory.danmaku,
        _SettingsCategory.favorites,
      ],
      'Accounts and services': [
        _SettingsCategory.bangumi,
        if (_query.isNotEmpty) _SettingsCategory.bangumiNetwork,
        _SettingsCategory.bilibili,
      ],
      'Data and storage': [
        _SettingsCategory.downloads,
        _SettingsCategory.storage,
        _SettingsCategory.sync,
        _SettingsCategory.transfer,
      ],
      'System': [
        _SettingsCategory.network,
        if (!App.isLinux) _SettingsCategory.privacy,
        _SettingsCategory.debug,
        _SettingsCategory.about,
      ],
    };
    Widget buildItem(_SettingsCategory category, Color accent) {
      final selected = enableTwoViews && category == _current;
      final result = _query.isEmpty ? null : category.match(_query);
      final hint = result?.label;
      final value = summary(category);
      return Material(
        key: ValueKey(category.title),
        color: selected ? colors.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Semantics(
          selected: selected,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: () {
              FocusScope.of(context).unfocus();
              if (category == _SettingsCategory.sync) {
                showSubPage(context, category.buildPage());
              } else if (enableTwoViews) {
                setState(() {
                  _current = category;
                  _target = result?.item;
                });
              } else {
                context.to(
                  () => Material(
                    child: _SearchTarget(
                      item: result?.item,
                      child: category.buildPage(),
                    ),
                  ),
                );
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: .11),
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: category.icon == null
                        ? DanmakuIcon(enabled: null, size: 20, color: accent)
                        : Icon(category.icon, size: 20, color: accent),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          category.title.tl,
                          style: ts.s16.copyWith(
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: selected
                                ? colors.onSecondaryContainer
                                : colors.onSurface,
                          ),
                        ),
                        if (hint != null && hint != category.title.tl)
                          Text(
                            hint,
                            style: ts.s14.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (value != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: enableTwoViews ? 72 : context.width * .27,
                        ),
                        child: value,
                      ),
                    ),
                  if (!enableTwoViews)
                    Icon(
                      PhosphorIconsRegular.caretRight,
                      size: 18,
                      color: colors.onSurfaceVariant,
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final sections = <Widget>[];
    for (final (index, group) in groups.entries.indexed) {
      final items = group.value
          .where((c) => _query.isEmpty || c.match(_query) != null)
          .toList();
      if (items.isEmpty) continue;
      final accent = [
        colors.primary,
        colors.tertiary,
        colors.secondary,
        colors.primary,
        colors.onSurfaceVariant,
      ][index];
      sections.add(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 16, 16, 6),
              child: Text(
                group.key.tl,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            Card(
              elevation: 0,
              margin: const EdgeInsets.symmetric(horizontal: 16),
              color: colors.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Column(
                  children: [
                    for (final (i, item) in items.indexed) ...[
                      if (i > 0)
                        Divider(
                          indent: 58,
                          endIndent: 12,
                          height: 1,
                          thickness: .6,
                          color: colors.outlineVariant,
                        ),
                      buildItem(item, accent),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }
    if (sections.isEmpty) {
      return AppEmptyView(
        text: 'No matching settings'.tl,
        icon: PhosphorIconsRegular.magnifyingGlass,
      );
    }
    return ListView(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.only(bottom: context.padding.bottom + AppSpacing.xl),
      children: sections,
    );
  }

  Widget buildRight() {
    final category = _current;
    if (category == null) {
      return AppEmptyView(
        icon: PhosphorIconsRegular.slidersHorizontal,
        text: 'Select a settings category'.tl,
      );
    }
    return Navigator(
      key: ValueKey((category, _target)),
      onGenerateRoute: (settings) {
        return PageRouteBuilder(
          pageBuilder: (context, animation, secondaryAnimation) {
            return _SearchTarget(item: _target, child: category.buildPage());
          },
          transitionDuration: Duration.zero,
        );
      },
    );
  }
}
