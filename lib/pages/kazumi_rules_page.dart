import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/foundation/comic_source/source_installation.dart';
import 'dart:async';
import 'dart:io' show FileSystemException;

import 'package:flutter/material.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/kazumi/kazumi_source.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/network_error.dart';
import 'package:venera/utils/translations.dart';

import 'source_repo_page.dart';

/// The rules of a Kazumi rule repository, to install or update them.
class KazumiRulesPage extends StatefulWidget {
  const KazumiRulesPage({super.key});

  @override
  State<KazumiRulesPage> createState() => _KazumiRulesPageState();
}

class _KazumiRulesPageState extends State<KazumiRulesPage> {
  List<KazumiRepoItem>? items;

  String? error;

  int generation = 0;
  String loadedRepoUrl = '';
  Map<String, String> ruleFiles = {};
  Map<String, String> ruleErrors = {};

  final controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    controller.text = KazumiSource.repoUrl;
    load(save: false);
  }

  @override
  void dispose() {
    final draft = controller.text;
    final savedUrl = appdata.settings['kazumiRuleRepoUrl'];
    // Disposal can run while Flutter is finalizing the widget tree.
    scheduleMicrotask(() {
      if (appdata.settings['kazumiRuleRepoUrl'] == savedUrl) saveUrl(draft);
    });
    controller.dispose();
    super.dispose();
  }

  void saveUrl(String input) {
    final url = input.trim();
    final value = url == KazumiSource.defaultRepoUrl ? '' : url;
    if (appdata.settings['kazumiRuleRepoUrl'] == value) return;
    appdata.settings['kazumiRuleRepoUrl'] = value;
    appdata.saveData();
  }

  Future<void> load({bool save = true}) async {
    var current = ++generation;
    if (controller.text.trim().isEmpty) {
      controller.text = KazumiSource.defaultRepoUrl;
    }
    if (save) saveUrl(controller.text);
    final repoUrl = KazumiSource.repoUrl;
    setState(() {
      items = null;
      error = null;
      ruleFiles.clear();
      ruleErrors.clear();
    });
    try {
      var list = await KazumiSource.loadRepo();
      final uninstalled = {
        for (final item in list)
          if (ComicSource.find(item.key) == null) item.key: item,
      };
      final failures = <String, String>{};
      final files = await prefetchSourceRepoFiles(
        uninstalled.keys,
        (key) => KazumiSource.download(
          KazumiSource.ruleUrl(uninstalled[key]!.name, repository: repoUrl),
        ),
        shouldContinue: () => mounted && current == generation,
        onFailure: (key, cause, stack) {
          Log.error('Kazumi', '${uninstalled[key]!.name}: $cause\n$stack');
          failures[key] = friendlyError(cause.toString(), cause: cause).summary;
        },
      );
      if (mounted && current == generation) {
        setState(() {
          loadedRepoUrl = repoUrl;
          items = list;
          ruleFiles = files;
          ruleErrors = failures;
        });
      }
    } catch (e, s) {
      Log.error("Kazumi", "Failed to load the rule repository: $e\n$s");
      if (mounted && current == generation) {
        setState(() {
          items = [];
          error = e.toString();
        });
      }
    }
  }

  Future<void> install(
    KazumiRepoItem item,
    String url, {
    bool fromCache = false,
  }) async {
    final installed = ComicSource.find(item.key);
    if (installed != null) {
      if (!fromCache) {
        if (!await SourceInstallation.update(installed, expectedVersion: item.version)) {
          throw const SourceUnchanged();
        }
        App.forceRebuild();
      }
      return;
    }
    final cached = ruleFiles[item.key];
    if (fromCache && cached == null) {
      throw ruleErrors[item.key] ?? 'Download failed'.tl;
    }

    try {
      final json = cached ?? await KazumiSource.download(url);
      if (!mounted || ComicSource.find(item.key) != null) return;
      ruleFiles[item.key] = json;
      await SourceInstallation.installFile(json, item.name, expectedKey: item.key);
      ruleFiles.remove(item.key);
      ruleErrors.remove(item.key);
      App.forceRebuild();
    } catch (cause) {
      if (cause is! FileSystemException) ruleFiles.remove(item.key);
      if (mounted) {
        setState(() {
          ruleErrors[item.key] = friendlyError(
            cause.toString(),
            cause: cause,
          ).summary;
        });
      }
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final repoUrl = loadedRepoUrl;
    return SourceRepoPage(
      title: 'Kazumi Rules'.tl,
      icon: PhosphorIconsRegular.folderSimple,
      urlLabel: 'Repo URL'.tl,
      controller: controller,
      defaultUrl: KazumiSource.defaultRepoUrl,
      helpUrl: 'https://github.com/Predidit/KazumiRules',
      explanation: [
        "The URL should point to a folder with an 'index.json' file and the rules"
            .tl,
        'Kazumi rules play episodes by sniffing their web pages'.tl,
        'Do not report any issues related to sources to App repo.'.tl,
      ].join('\n'),
      error: error,
      load: load,
      entries: items?.map((item) {
        final url = KazumiSource.ruleUrl(item.name, repository: repoUrl);
        return SourceRepoEntry(
          key: item.key,
          name: item.name,
          icon: PhosphorIconsRegular.filmSlate,
          badges: [
            item.version,
            if (item.antiCrawler) 'Anti-crawler'.tl,
            if (item.author.isNotEmpty) item.author,
          ],
          description: [
            if (item.lastUpdate > 0)
              DateTime.fromMillisecondsSinceEpoch(
                item.lastUpdate,
              ).toString().split(' ').first,
            if (item.antiCrawler)
              'Requires captcha verification, not supported yet'.tl,
          ].join('\n'),
          installError: ruleErrors[item.key],
          status: () {
            var installed = ComicSource.find(item.key);
            return SourceRepoStatus(
              isInstalled: installed != null,
              hasUpdate:
                  installed != null &&
                  SourceInstallation.isNewer(installed, item.version),
            );
          },
          perform: () => install(item, url),
          performBatchInstall: () => install(item, url, fromCache: true),
        );
      }).toList(),
    );
  }
}
