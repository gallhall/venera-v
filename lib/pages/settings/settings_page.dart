import 'dart:convert';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_reorderable_grid_view/widgets/reorderable_builder.dart';
import 'package:local_auth/local_auth.dart';
import 'package:share_plus/share_plus.dart' as share;
import 'package:url_launcher/url_launcher.dart' show LaunchMode, launchUrl;
import 'package:url_launcher/url_launcher_string.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/app_caches.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/bangumi/bangumi.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/danmaku/dandanplay_api.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/foundation/local.dart';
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
import 'package:venera/utils/data.dart';
import 'package:venera/utils/data_sync.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/translations.dart';

part 'reader.dart';
part 'explore_settings.dart';
part 'setting_components.dart';
part 'appearance.dart';
part 'local_favorites.dart';
part 'app.dart';
part 'about.dart';
part 'network.dart';
part 'debug.dart';
part 'danmaku.dart';

enum _SettingsCategory {
  explore('Explore', PhosphorIconsRegular.compass, ExploreSettings.new),
  reading('Reader', PhosphorIconsRegular.bookOpen, ReaderSettingsPage.new),
  appearance('Appearance', PhosphorIconsRegular.palette, AppearanceSettings.new),
  favorites('Local Favorites', PhosphorIconsRegular.books, LocalFavoritesSettings.new),
  app('APP', PhosphorIconsRegular.squaresFour, AppSettings.new),
  network('Network', PhosphorIconsRegular.globe, NetworkSettings.new),
  danmaku('Danmaku', null, DanmakuSettings.new),
  about('About', PhosphorIconsRegular.info, AboutSettings.new),
  debug('Debug', PhosphorIconsRegular.bug, DebugPage.new);

  const _SettingsCategory(this.title, this.icon, this.buildPage);

  final String title;
  final IconData? icon;
  final Widget Function() buildPage;
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({this.initialPage = -1, super.key});

  final int initialPage;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  _SettingsCategory? _current;

  ColorScheme get colors => Theme.of(context).colorScheme;

  bool get enableTwoViews => context.width > 720;

  @override
  void initState() {
    final index = widget.initialPage;
    if (index >= 0 && index < _SettingsCategory.values.length) {
      _current = _SettingsCategory.values[index];
    }
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      child: buildBody(),
    );
  }

  Widget buildBody() {
    if (enableTwoViews) {
      return Row(
        children: [
          SizedBox(
            width: 280,
            height: double.infinity,
            child: buildLeft(),
          ),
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
          SizedBox(
            height: MediaQuery.of(context).padding.top,
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Row(children: [
              const SizedBox(
                width: 8,
              ),
              Tooltip(
                message: "Back".tl,
                child: IconButton(
                  icon: const Icon(PhosphorIconsRegular.arrowLeft),
                  onPressed: context.pop,
                ),
              ),
              const SizedBox(
                width: 24,
              ),
              Expanded(child: Text(
                "Settings".tl,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ts.s20,
              ))
            ]),
          ),
          const SizedBox(
            height: 4,
          ),
          Expanded(
            child: buildCategories(),
          )
        ],
      ),
    );
  }

  Widget buildCategories() {
    Widget buildItem(_SettingsCategory category) {
      final selected = enableTwoViews && category == _current;
      return Material(
        key: ValueKey(category.title),
        color: selected ? colors.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.md),
        animationDuration: AppDuration.motion(context, AppDuration.fast),
        child: Semantics(
          selected: selected,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.md),
            overlayColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.pressed) ||
                  states.contains(WidgetState.focused)) {
                return colors.primary.withValues(alpha: .12);
              }
              if (states.contains(WidgetState.hovered)) {
                return colors.primary.withValues(alpha: .06);
              }
              return Colors.transparent;
            }),
            onTap: () {
              if (enableTwoViews) {
                if (_current != category) setState(() => _current = category);
              } else {
                context.to(() => Material(child: category.buildPage()));
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  if (category == _SettingsCategory.danmaku)
                    DanmakuIcon(
                      enabled: null,
                      size: 22,
                      color: selected ? colors.onSecondaryContainer : colors.primary,
                    )
                  else
                    Icon(
                      category.icon,
                      size: 22,
                      color: selected ? colors.onSecondaryContainer : colors.primary,
                    ),
                  const SizedBox(width: AppSpacing.lg),
                  Expanded(
                    child: Text(
                      category.title.tl,
                      style: ts.s16.copyWith(
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected ? colors.onSecondaryContainer : colors.onSurface,
                      ),
                    ),
                  ),
                  if (!enableTwoViews)
                    Icon(PhosphorIconsRegular.caretRight, size: 20, color: colors.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final groups = <List<_SettingsCategory>>[];
    for (final category in _SettingsCategory.values) {
      if (groups.isEmpty ||
          category == _SettingsCategory.app ||
          category == _SettingsCategory.about) {
        groups.add([]);
      }
      groups.last.add(category);
    }
    return ListView(
      padding: EdgeInsets.only(bottom: context.padding.bottom + AppSpacing.lg),
      children: [
        for (final group in groups)
          AppCard(
            padding: const EdgeInsets.all(AppSpacing.xs),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: group.map(buildItem).toList(),
            ),
          ),
      ],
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
      key: ValueKey(category),
      onGenerateRoute: (settings) {
        return PageRouteBuilder(
          pageBuilder: (context, animation, secondaryAnimation) {
            return category.buildPage();
          },
          transitionDuration: Duration.zero,
        );
      },
    );
  }

}
