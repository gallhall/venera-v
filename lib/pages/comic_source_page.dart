import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/foundation/comic_source/source_installation.dart';
import 'dart:convert';
import 'dart:io' as io;
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/animeko/animeko_source.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/sync/source_vault/login_cookies.dart';
import 'package:venera/foundation/sync/source_vault/app_local.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/network/cookie_jar.dart';
import 'package:venera/pages/kazumi_rules_page.dart';
import 'package:venera/pages/animeko_subs_page.dart';
import 'package:venera/pages/webview.dart';
import 'package:venera/pages/source_repo_page.dart';
import 'package:venera/pages/source_health_page.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/network/network_error.dart';
import 'package:venera/utils/translations.dart';

class ComicSourcePage extends StatelessWidget {
  const ComicSourcePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: const _Body());
  }
}

enum _SourceGroup {
  comics('comics', 'Comics', PhosphorIconsRegular.bookOpen),
  video('video', 'Video', PhosphorIconsRegular.televisionSimple),
  kazumi('kazumi', 'Kazumi Rules', PhosphorIconsRegular.filmSlate),
  animeko('animeko', 'Animeko Sources', PhosphorIconsRegular.videoCamera);

  const _SourceGroup(this.id, this.title, this.icon);

  final String id;
  final String title;
  final IconData icon;

  static _SourceGroup of(ComicSource source) {
    if (source.isAnimeko) {
      return animeko;
    }
    if (source.isKazumi) {
      return kazumi;
    }
    return source.isVideoSource ? video : comics;
  }
}

bool _hasSourceUpdate(ComicSource source) {
  var version = ComicSourceManager().availableVersion(source.key);
  return version != null && SourceInstallation.isNewer(source, version);
}

class _SourceGroupHeader extends StatelessWidget {
  const _SourceGroupHeader({
    required this.group,
    required this.count,
    required this.collapsed,
    required this.updateCount,
    required this.onTap,
  });

  final _SourceGroup group;
  final int count;
  final bool collapsed;
  final int updateCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: ListTile(
        onTap: onTap,
        leading: Icon(group.icon, color: context.colorScheme.primary),
        title: Text(group.title.tl, style: ts.s16),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$count', style: ts.s14),
            if (collapsed && updateCount > 0) ...[
              const SizedBox(width: 8),
              Tooltip(
                message: 'New Version'.tl,
                child: AppBadge('$updateCount', highlighted: true),
              ),
            ],
            const SizedBox(width: 8),
            AnimatedChevron(expanded: !collapsed),
          ],
        ),
      ),
    );
  }
}

class _SourceGroupSection extends StatefulWidget {
  const _SourceGroupSection({
    super.key,
    required this.group,
    required this.sources,
    required this.collapsed,
    required this.onTap,
    required this.edit,
    required this.update,
    required this.delete,
  });

  final _SourceGroup group;
  final List<ComicSource> sources;
  final bool collapsed;
  final VoidCallback onTap;
  final void Function(ComicSource source) edit;
  final void Function(ComicSource source) update;
  final void Function(ComicSource source) delete;

  @override
  State<_SourceGroupSection> createState() => _SourceGroupSectionState();
}

class _SourceGroupSectionState extends State<_SourceGroupSection> {
  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Column(
        children: [
          _SourceGroupHeader(
            group: widget.group,
            count: widget.sources.length,
            collapsed: widget.collapsed,
            updateCount: widget.collapsed
                ? widget.sources.where(_hasSourceUpdate).length
                : 0,
            onTap: widget.onTap,
          ),
          CollapsibleBody(
            expanded: !widget.collapsed,
            builder: (context) => Column(
              children: [
                for (var source in widget.sources)
                  _ComicSourceCard(
                    key: ValueKey(source.key),
                    source: source,
                    edit: widget.edit,
                    update: widget.update,
                    delete: widget.delete,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Body extends StatefulWidget {
  const _Body();

  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  var url = "";
  final _collapsedGroups = <_SourceGroup>{};

  void _saveCollapsedGroups() {
    appdata.implicitData['collapsedSourceGroups'] = _SourceGroup.values
        .where(_collapsedGroups.contains)
        .map((group) => group.id)
        .toList();
    appdata.writeImplicitData();
  }

  void _toggleGroup(_SourceGroup group) {
    setState(() {
      if (!_collapsedGroups.remove(group)) {
        _collapsedGroups.add(group);
      }
    });
    _saveCollapsedGroups();
  }

  void _toggleAllGroups(bool collapse) {
    setState(() {
      _collapsedGroups.clear();
      if (collapse) {
        _collapsedGroups.addAll(_SourceGroup.values);
      }
    });
    _saveCollapsedGroups();
  }

  void updateUI() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    var collapsedGroups = appdata.implicitData['collapsedSourceGroups'];
    if (collapsedGroups is List) {
      _collapsedGroups.addAll(
        _SourceGroup.values.where((group) => collapsedGroups.contains(group.id)),
      );
    }
    ComicSourceManager().addListener(updateUI);
    appdata.settings.addListener(updateUI);
  }

  @override
  void dispose() {
    super.dispose();
    ComicSourceManager().removeListener(updateUI);
    appdata.settings.removeListener(updateUI);
  }

  @override
  Widget build(BuildContext context) {
    var sources = ComicSource.all();
    var groups = {
      for (var group in _SourceGroup.values) group: <ComicSource>[],
    };
    for (var source in sources) {
      groups[_SourceGroup.of(source)]!.add(source);
    }
    var anyExpanded = groups.entries.any(
      (entry) => entry.value.isNotEmpty && !_collapsedGroups.contains(entry.key),
    );
    return AppContentWidth(child: SmoothCustomScrollView(
      slivers: [
        SliverAppbar(title: Text('Comic Source'.tl), style: AppbarStyle.shadow),
        buildCard(context),
        if (sources.isNotEmpty)
          SliverToBoxAdapter(child: ListTile(
            leading: const Icon(PhosphorIconsRegular.pulse),
            title: Text('Source health check'.tl),
            trailing: const Icon(PhosphorIconsRegular.caretRight),
            onTap: () => showSubPage(context, const SourceHealthPage()),
          )),
        SliverToBoxAdapter(
          child: ListTile(
            title: Text(
              'Installed sources'.tl,
              style: ts.s16.copyWith(fontWeight: FontWeight.w600),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppBadge('${sources.length}'),
                IconButton(
                  onPressed: sources.isEmpty
                      ? null
                      : () => _toggleAllGroups(anyExpanded),
                  icon: Icon(
                    anyExpanded ? PhosphorIconsRegular.caretDoubleUp : PhosphorIconsRegular.caretUpDown,
                  ),
                  tooltip: anyExpanded ? 'Collapse all'.tl : 'Expand all'.tl,
                ),
              ],
            ),
          ),
        ),
        for (var group in _SourceGroup.values)
          if (groups[group]!.isNotEmpty)
            _SourceGroupSection(
              key: ValueKey(group),
              group: group,
              sources: groups[group]!,
              collapsed: _collapsedGroups.contains(group),
              onTap: () => _toggleGroup(group),
              edit: edit,
              update: update,
              delete: delete,
            ),
        SliverPadding(padding: EdgeInsets.only(bottom: context.padding.bottom)),
      ],
    ));
  }

  void delete(ComicSource source) {
    showConfirmDialog(
      context: App.rootContext,
      title: "Delete".tl,
      confirmText: 'Delete',
      content: "Delete comic source '@n' ?".tlParams({"n": source.name}),
      btnColor: context.colorScheme.error,
      onConfirm: () {
        var file = File(source.filePath);
        AppVaultLocal.markSourceRemoved(source.key);
        file.deleteSync();
        ComicSourceManager().remove(source.key);
        SourceInstallation.validatePages();
        App.forceRebuild();
      },
    );
  }

  void edit(ComicSource source) async {
    if (App.isDesktop) {
      try {
        final result = await Process.run("code", [source.filePath], runInShell: true);
        if (!mounted) return;
        if (result.exitCode != 0) throw io.ProcessException('code', [source.filePath]);
        await showDialog(
          context: App.rootContext,
          barrierDismissible: false,
          builder: (dialogContext) => _ReloadConfigsDialog(
            onReload: () async {
              await ComicSourceManager().reloadEdited(source);
            },
            onCompleted: () {
              if (mounted) App.forceRebuild();
            },
          ),
        );
        return;
      } catch (e) {
        //
      }
    }
    if (!mounted) return;
    context.to(
      () => _EditFilePage(source.filePath, (contents) async {
        await SourceInstallation.saveEditedSource(source, contents);
        if (mounted) setState(() {});
      }),
    );
  }

  Future<void> update(ComicSource source) async {
    final token = CancelToken();
    final controller = showLoadingDialog(
      context,
      onCancel: token.cancel,
      barrierDismissible: false,
    );
    try {
      if (!await SourceInstallation.update(source, cancelToken: token)) {
        if (mounted && !token.isCancelled) {
          context.showMessage(message: 'No updates found'.tl);
        }
        return;
      }
      if (mounted) App.forceRebuild();
    } catch (error) {
      if (mounted && !token.isCancelled) {
        context.showMessage(message: friendlyError(error.toString(), cause: error).summary);
      }
    } finally {
      if (!token.isCancelled) controller.close();
    }
  }

  Widget buildCard(BuildContext context) {
    return SliverToBoxAdapter(
      child: AppCard(
        margin: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.sm),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: context.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: Icon(
                      PhosphorIconsRegular.layout,
                      color: context.colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text('Add comic source'.tl, style: ts.s18)),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                decoration: appSearchDecoration(
                  context,
                  hint: 'https://...',
                ).copyWith(
                  labelText: 'Source URL'.tl,
                  prefixIcon: const Icon(PhosphorIconsRegular.link),
                  suffixIcon: IconButton(
                    tooltip: 'Add'.tl,
                    onPressed: () => handleAddSource(url),
                    icon: const Icon(PhosphorIconsRegular.arrowRight),
                  ),
                ),
                onChanged: (value) => url = value,
                onSubmitted: handleAddSource,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    icon: const Icon(PhosphorIconsRegular.article),
                    label: Text('Comic Source list'.tl),
                    onPressed: () => showSubPage(
                      App.rootContext,
                      const _ComicSourceList(),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    icon: const Icon(PhosphorIconsRegular.filmSlate),
                    label: Text('Kazumi Rules'.tl),
                    onPressed: () => showSubPage(
                      App.rootContext,
                      const KazumiRulesPage(),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    icon: const Icon(PhosphorIconsRegular.videoCamera),
                    label: Text('Animeko Sources'.tl),
                    onPressed: () => showSubPage(
                      App.rootContext,
                      const AnimekoSubsPage(),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    icon: const Icon(PhosphorIconsRegular.file),
                    label: Text('Use a config file'.tl),
                    onPressed: _selectFile,
                  ),
                  FilledButton.tonalIcon(
                    icon: const Icon(PhosphorIconsRegular.question),
                    label: Text('Help'.tl),
                    onPressed: help,
                  ),
                  const _CheckUpdatesButton(),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _selectFile() async {
    // JSON imports include Kazumi rules and Animeko subscriptions.
    final file = await selectFile(ext: ["js", "json"]);
    if (file == null) return;
    try {
      var fileName = file.name;
      var bytes = await file.readAsBytes();
      var content = utf8.decode(bytes);
      await addSource(content, fileName);
    } catch (e, s) {
      App.rootContext.showMessage(
        message: friendlyError(e.toString(), cause: e).summary,
      );
      Log.error("Add comic source", "$e\n$s");
    }
  }

  void help() {
    launchUrlString(
      "https://github.com/gallhall/venera-v/blob/master/doc/comic_source.md",
    );
  }

  Future<void> handleAddSource(String url) async {
    if (url.isEmpty) {
      return;
    }
    var splits = url.split("/");
    splits.removeWhere((element) => element == "");
    var fileName = splits.last;
    bool cancel = false;
    var controller = showLoadingDialog(
      App.rootContext,
      onCancel: () => cancel = true,
      barrierDismissible: false,
    );
    try {
      var res = await AppDio().get<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          headers: {"cache-time": "no"},
        ),
      );
      if (cancel) return;
      controller.close();
      await addSource(res.data!, fileName, url);
    } catch (e, s) {
      if (cancel) return;
      context.showMessage(
        message: friendlyError(e.toString(), cause: e).summary,
      );
      Log.error("Add comic source", "$e\n$s");
    }
  }

  Future<void> addSource(String js, String fileName, [String subscription = '']) async {
    if (AnimekoSource.isSubscription(js)) {
      var entries = AnimekoSourceConfig.parse(js, subscription)
          .where((e) => e.isSupported && ComicSource.find(e.key) == null).toList();
      if (entries.isEmpty) {
        App.rootContext.showMessage(message: 'No new supported Animeko sources'.tl);
        return;
      }
      var confirmed = false;
      await showConfirmDialog(
        context: App.rootContext,
        title: 'Animeko Sources'.tl,
        content: 'Install @n Animeko sources?'.tlParams({'n': entries.length}),
        onConfirm: () => confirmed = true,
      );
      if (!confirmed) {
        return;
      }
      for (var entry in entries) {
        try {
          await SourceInstallation.installAnimeko(entry);
          App.forceRebuild();
        } catch (e, s) {
          Log.error('Animeko', 'Failed to import ${entry.name}: $e\n$s');
          App.rootContext.showMessage(
            message: friendlyError(e.toString(), cause: e).summary,
          );
        }
      }
      return;
    }
    await SourceInstallation.installFile(js, fileName);
    App.forceRebuild();
  }
}

class _ComicSourceList extends StatefulWidget {
  const _ComicSourceList();

  @override
  State<_ComicSourceList> createState() => _ComicSourceListState();
}

class _ComicSourceListState extends State<_ComicSourceList> {
  List<Map<String, dynamic>>? items;
  String? error;
  int generation = 0;
  String loadedUrl = '';
  final controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    controller.text = appdata.settings['comicSourceListUrl'];
    load();
  }

  @override
  void dispose() {
    saveUrl();
    controller.dispose();
    super.dispose();
  }

  void saveUrl() {
    appdata.settings['comicSourceListUrl'] = controller.text.trim();
    appdata.saveData();
  }

  Future<void> load() async {
    var current = ++generation;
    var url = controller.text.trim();
    if (url.isEmpty) {
      url = defaultSourceListUrl;
      controller.text = url;
    }
    saveUrl();
    setState(() {
      items = null;
      error = null;
    });
    try {
      final list = await SourceInstallation.loadRepoEntries(url);
      if (mounted && current == generation) {
        setState(() {
          loadedUrl = url;
          items = list;
        });
      }
    } catch (e, s) {
      Log.error('Comic sources', 'Failed to load repository: $e\n$s');
      if (mounted && current == generation) {
        setState(() {
          items = [];
          error = e.toString();
        });
      }
    }
  }

  Future<void> install(Map<String, dynamic> item, String repoUrl) async {
    final installed = ComicSource.find(item['key'] as String);
    final url = SourceInstallation.repositorySourceUrl(repoUrl, item);
    if (installed != null) {
      if (!await SourceInstallation.update(
        installed,
        repositoryUrl: repoUrl,
        repositoryEntry: item,
      )) {
        throw const SourceUnchanged();
      }
      App.forceRebuild();
      return;
    }
    final contents = await SourceInstallation.downloadEntry(repoUrl, item);
    await SourceInstallation.installFile(
      contents,
      Uri.parse(url).pathSegments.last,
      expectedKey: item['key'] as String,
      expectedVersion: item['version']?.toString(),
    );
    App.forceRebuild();
  }

  @override
  Widget build(BuildContext context) {
    var repoUrl = loadedUrl;
    return SourceRepoPage(
      title: 'Comic Source list'.tl,
      showInstallAll: false,
      icon: PhosphorIconsRegular.folderSimple,
      urlLabel: 'Repo URL'.tl,
      controller: controller,
      defaultUrl: defaultSourceListUrl,
      helpUrl: 'https://github.com/gallhall/venera-v/blob/master/'
          'doc/comic_source.md',
      explanation: [
        "The URL should point to a 'index.json' file".tl,
        'Do not report any issues related to sources to App repo.'.tl,
      ].join('\n'),
      error: error,
      load: load,
      entries: items?.map((item) {
        var key = item['key'] as String;
        var version = item['version']?.toString() ?? '';
        var description = item['description']?.toString() ?? '';
        // index.json has no type field; video sources say so in their
        // description ("视频源, 需要 venera-v ...").
        var isVideo = item['mediaType'] == 'video' ||
            item['type'] == 'video' ||
            (ComicSource.find(key)?.isVideoSource ?? false) ||
            description.contains('视频源') ||
            description.toLowerCase().contains('video source');
        return SourceRepoEntry(
          key: key,
          name: item['name'] as String,
          icon: isVideo ? PhosphorIconsRegular.televisionSimple : PhosphorIconsRegular.bookOpen,
          badges: [(isVideo ? 'Video' : 'Comic').tl, version],
          description: item['description']?.toString(),
          status: () {
            var installed = ComicSource.find(key);
            return SourceRepoStatus(
              isInstalled: installed != null,
              hasUpdate: installed != null &&
                  SourceInstallation.isNewer(installed, version),
            );
          },
          perform: () => install(item, repoUrl),
        );
      }).toList(),
    );
  }
}

class _ReloadConfigsDialog extends StatefulWidget {
  const _ReloadConfigsDialog({
    required this.onReload,
    required this.onCompleted,
  });

  final Future<void> Function() onReload;
  final VoidCallback onCompleted;

  @override
  State<_ReloadConfigsDialog> createState() => _ReloadConfigsDialogState();
}

class _ReloadConfigsDialogState extends State<_ReloadConfigsDialog> {
  bool _reloading = false;
  String? _error;

  Future<void> _submit() async {
    if (_reloading) return;
    setState(() {
      _reloading = true;
      _error = null;
    });
    try {
      await widget.onReload();
      if (!mounted) return;
      Navigator.pop(context);
      widget.onCompleted();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _reloading = false;
        _error = friendlyError(error.toString(), cause: error).summary;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ContentDialog(
      title: "Reload Configs".tl,
      content: _error == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                _error!,
                style: TextStyle(color: context.colorScheme.error),
              ),
            ),
      actions: [
        TextButton(
          onPressed: _reloading ? null : () => Navigator.pop(context),
          child: Text("Cancel".tl),
        ),
        FilledButton(
          onPressed: _reloading ? null : _submit,
          child: _reloading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text("Continue".tl),
        ),
      ],
    );
  }
}

class _EditFilePage extends StatefulWidget {
  const _EditFilePage(this.path, this.onExit);

  final String path;

  final Future<void> Function(String contents) onExit;

  @override
  State<_EditFilePage> createState() => __EditFilePageState();
}

class __EditFilePageState extends State<_EditFilePage> {
  late final String original = File(widget.path).readAsStringSync();
  late String current = original;
  bool saving = false;
  bool failed = false;

  Future<void> _finish() async {
    if (saving) return;
    setState(() => saving = true);
    try {
      if (current != original) await widget.onExit(current);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        saving = false;
        failed = true;
      });
      context.showMessage(message: friendlyError(error.toString(), cause: error).summary);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finish();
      },
      child: Scaffold(
        appBar: Appbar(
          title: Text("Edit".tl),
          leading: BackButton(onPressed: _finish),
          actions: [
            if (failed)
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(context),
                child: Text("Cancel".tl),
              ),
          ],
        ),
        body: AbsorbPointer(
          absorbing: saving,
          child: CodeEditor(
            initialValue: original,
            onChanged: (value) => current = value,
          ),
        ),
      ),
    );
  }
}

class _CheckUpdatesButton extends StatefulWidget {
  const _CheckUpdatesButton();

  @override
  State<_CheckUpdatesButton> createState() => _CheckUpdatesButtonState();
}

class _CheckUpdatesButtonState extends State<_CheckUpdatesButton> {
  bool isLoading = false;

  Future<void> check() async {
    if (isLoading) return;
    setState(() => isLoading = true);
    try {
      final result = await SourceInstallation.checkDetails();
      if (!mounted) return;
      if (result.allFailed) {
        context.showMessage(message: 'Network error'.tl);
      } else if (result.updates.isEmpty && result.failed.isEmpty) {
        context.showMessage(message: 'No updates'.tl);
      } else {
        await showUpdateDialog(result);
      }
    } catch (error) {
      if (mounted) {
        context.showMessage(message: friendlyError(error.toString(), cause: error).summary);
      }
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> showUpdateDialog(SourceUpdateCheck result) async {
    final sources = result.updates.keys.map(ComicSource.find).nonNulls.toList();
    final text = [
      for (final source in sources) '${source.name}: ${result.updates[source.key]}',
      if (result.failed.isNotEmpty)
        'Checks failed for @names'.tlParams({'names': result.failed.join(', ')}),
    ].join('\n');
    bool doUpdate = false;
    await showDialog(
      context: App.rootContext,
      builder: (context) {
        return ContentDialog(
          title: "Updates".tl,
          content: Text(text).paddingHorizontal(16),
          actions: [
            FilledButton(
              onPressed: () {
                doUpdate = sources.isNotEmpty;
                context.pop();
              },
              child: Text(sources.isEmpty ? 'OK'.tl : 'Update'.tl),
            ),
          ],
        );
      },
    );
    if (!doUpdate || !mounted) return;
    final loading = showLoadingDialog(
      context,
      message: 'Updating'.tl,
      withProgress: true,
      barrierDismissible: false,
    );
    final ({List<String> failures, int skipped}) outcome;
    try {
      final batch = SourceUpdateBatch(expectedVersions: result.updates);
      outcome = await batch.updateAll(sources, loading.setProgress);
    } finally {
      loading.close();
    }
    if (!mounted) return;
    final failures = outcome.failures;
    context.showMessage(
      message: [
        'Updated @n, failed @m, skipped @s'.tlParams({
          'n': sources.length - failures.length - outcome.skipped,
          'm': failures.length,
          's': outcome.skipped,
        }),
        if (failures.isNotEmpty)
          'Updates failed for @names'.tlParams({'names': failures.join(', ')}),
      ].join('\n'),
    );
    App.forceRebuild();
  }

  @override
  Widget build(BuildContext context) {
    return FilledButton.tonalIcon(
      icon: isLoading
          ? SizedBox(
              width: 18,
              height: 18,
              child: AppLoadingIndicator(),
            )
          : Icon(PhosphorIconsRegular.arrowsClockwise),
      label: Text("Check updates".tl),
      onPressed: isLoading ? null : check,
    );
  }
}

class _CallbackSetting extends StatefulWidget {
  const _CallbackSetting({required this.setting, required this.sourceKey});

  final MapEntry<String, Map<String, dynamic>> setting;

  final String sourceKey;

  @override
  State<_CallbackSetting> createState() => _CallbackSettingState();
}

class _CallbackSettingState extends State<_CallbackSetting> {
  String get key => widget.setting.key;

  String get buttonText => widget.setting.value['buttonText'] ?? "Click";

  String get title => widget.setting.value['title'] ?? key;

  bool isLoading = false;

  Future<void> onClick() async {
    var func = widget.setting.value['callback'];
    var result = func([]);
    if (result is Future) {
      setState(() {
        isLoading = true;
      });
      try {
        await result;
      } finally {
        setState(() {
          isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(title.ts(widget.sourceKey)),
      trailing: FilledButton.tonal(
        onPressed: isLoading ? null : onClick,
        child: LoadingButtonChild(
          isLoading: isLoading,
          color: context.colorScheme.onPrimaryContainer,
          child: Text(buttonText.ts(widget.sourceKey)),
        ),
      ).minimumHeight(32),
    );
  }
}

class _ComicSourceCard extends StatefulWidget {
  const _ComicSourceCard({
    super.key,
    required this.source,
    required this.edit,
    required this.update,
    required this.delete,
  });

  final ComicSource source;

  final void Function(ComicSource source) edit;
  final void Function(ComicSource source) update;
  final void Function(ComicSource source) delete;

  @override
  State<_ComicSourceCard> createState() => _ComicSourceCardState();
}

class _ComicSourceCardState extends State<_ComicSourceCard> {
  ComicSource get source => widget.source;

  @override
  Widget build(BuildContext context) {
    var newVersion = ComicSourceManager().availableVersion(source.key);
    bool hasUpdate =
        newVersion != null && SourceInstallation.isNewer(source, newVersion);

    var enabled = source.isEnabled;
    var settings = source.getSettingsDynamic() ?? source.settings;
    var host = Uri.tryParse(source.url)?.host ?? '';
    var type =
        (source.isAnimeko
                ? 'Animeko'
                : source.isKazumi
                ? 'Kazumi'
                : source.isVideoSource
                ? 'Video'
                : 'Comics')
            .tl;
    return AppCard(
      highlighted: hasUpdate,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Opacity(
                  opacity: enabled ? 1 : 0.5,
                  child: AppIconBox(
                    source.isVideoSource
                        ? PhosphorIconsRegular.televisionSimple
                        : PhosphorIconsRegular.bookOpen,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Opacity(
                    opacity: enabled ? 1 : 0.5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          source.name,
                          style: ts.s16.copyWith(fontWeight: FontWeight.w600),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            AppBadge(type),
                            AppBadge(source.version),
                            if (!enabled) AppBadge('Disabled'.tl),
                            if (hasUpdate)
                              Tooltip(
                                message: newVersion,
                                child: AppBadge(
                                  'New Version'.tl,
                                  highlighted: true,
                                ),
                              ),
                          ],
                        ),
                        if (host.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              host,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ts.s12.copyWith(
                                color: context.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Tooltip(
                      message:
                          (enabled ? 'Disable source' : 'Enable source').tl,
                      child: Switch(
                        value: enabled,
                        onChanged: (value) => source.isEnabled = value,
                      ),
                    ),
                    MenuButton(
                      tooltip: 'More'.tl,
                      color: hasUpdate ? context.colorScheme.primary
                          : context.colorScheme.onSurfaceVariant,
                      entries: [
                        MenuEntry(text: 'Edit'.tl, icon: PhosphorIconsRegular.notePencil,
                          onClick: () => widget.edit(source)),
                        MenuEntry(text: 'Update'.tl, icon: PhosphorIconsRegular.arrowsClockwise,
                          color: hasUpdate ? context.colorScheme.primary : null,
                          onClick: () => widget.update(source)),
                        MenuEntry.delete(context,
                          requiresConfirmation: true,
                          onClick: () => widget.delete(source)),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          if ((settings?.isNotEmpty ?? false) || source.account != null)
            ExpansionTile(
              maintainState: true,
              shape: const Border(),
              collapsedShape: const Border(),
              leading: const Icon(PhosphorIconsRegular.slidersHorizontal),
              title: Text('Settings'.tl),
              children: [...buildSourceSettings(), ..._buildAccount()],
            ),
        ],
      ),
    );
  }

  Iterable<Widget> buildSourceSettings() sync* {
    // Try to get dynamic settings first (for getters), fall back to cached settings
    var settingsMap = source.getSettingsDynamic() ?? source.settings;
    
    if (settingsMap == null) {
      return;
    } else if (source.data['settings'] == null) {
      source.data['settings'] = {};
    }
    for (var item in settingsMap.entries) {
      var key = item.key;
      String type = item.value['type'];
      try {
        if (type == "select") {
          var current = source.data['settings'][key] ?? item.value['default'];
          var options = item.value['options'] as List;
          yield InlineSelectTile<int>(
            title: Text((item.value['title'] as String).ts(source.key)),
            sheetTitle: (item.value['title'] as String).ts(source.key),
            selected: options.indexWhere((e) => e['value'] == current),
            options: {
              for (var i = 0; i < options.length; i++)
                i: ((options[i]['text'] ?? options[i]['value']) as String)
                    .ts(source.key),
            },
            onChanged: (i) {
              source.data['settings'][key] = options[i]['value'];
              source.saveData();
              setState(() {});
            },
          );
        } else if (type == "switch") {
          var current = source.data['settings'][key] ?? item.value['default'];
          yield ListTile(
            title: Text((item.value['title'] as String).ts(source.key)),
            trailing: Switch(
              value: current,
              onChanged: (v) {
                source.data['settings'][key] = v;
                source.saveData();
                setState(() {});
              },
            ),
          );
        } else if (type == "input") {
          var current =
              source.data['settings'][key] ?? item.value['default'] ?? '';
          yield ListTile(
            title: Text((item.value['title'] as String).ts(source.key)),
            subtitle: Text(
              current,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: IconButton(
              tooltip: 'Edit'.tl,
              icon: const Icon(PhosphorIconsRegular.pencilSimple),
              onPressed: () {
                showInputDialog(
                  context: context,
                  title: (item.value['title'] as String).ts(source.key),
                  initialValue: current,
                  inputValidator: item.value['validator'] == null
                      ? null
                      : RegExp(item.value['validator']),
                  onConfirm: (value) {
                    source.data['settings'][key] = value;
                    source.saveData();
                    setState(() {});
                    return null;
                  },
                );
              },
            ),
          );
        } else if (type == "callback") {
          yield _CallbackSetting(setting: item, sourceKey: source.key);
        }
      } catch (e, s) {
        Log.error("ComicSourcePage", "Failed to build a setting\n$e\n$s");
      }
    }
  }

  final _reLogin = <String, bool>{};

  Iterable<Widget> _buildAccount() sync* {
    if (source.account == null) return;
    final bool logged = source.isLogged;
    if (!logged) {
      yield ListTile(
        title: Text("Log in".tl),
        trailing: const Icon(PhosphorIconsRegular.caretRight),
        onTap: () async {
          await context.to(
            () => _LoginPage(config: source.account!, source: source),
          );
          source.saveData();
          setState(() {});
        },
      );
    }
    if (logged) {
      for (var item in source.account!.infoItems) {
        if (item.builder != null) {
          yield item.builder!(context);
        } else {
          yield ListTile(
            title: Text(item.title.tl),
            subtitle: item.data == null ? null : Text(item.data!()),
            onTap: item.onTap,
          );
        }
      }
      if (source.data["account"] is List) {
        bool loading = _reLogin[source.key] == true;
        yield ListTile(
          title: Text("Re-login".tl),
          subtitle: Text("Click if login expired".tl),
          onTap: () async {
            if (source.data["account"] == null) {
              context.showMessage(message: "No data".tl);
              return;
            }
            setState(() {
              _reLogin[source.key] = true;
            });
            final List account = source.data["account"];
            var res = await source.account!.login!(account[0], account[1]);
            if (res.error) {
              context.showMessage(
                message: friendlyError(res.errorMessage!, cause: res.errorCause).summary,
              );
            } else {
              context.showMessage(message: "Success".tl);
            }
            setState(() {
              _reLogin[source.key] = false;
            });
          },
          trailing: loading
              ? const SizedBox.square(
                  dimension: 24,
                  child: AppLoadingIndicator(),
                )
              : const Icon(PhosphorIconsRegular.arrowClockwise),
        );
      }
      yield ListTile(
        title: Text("Log out".tl),
        onTap: () {
          final previous = source.data.remove(sourceLoginCookies);
          if (previous is List) {
            SingleInstanceCookieJar.instance?.replaceSourceLoginCookies(
              previous.whereType<Map>().map(Map<String, Object?>.from).toList(),
              const [],
            );
          }
          source.data.remove('_localStorage');
          source.data.remove(sourceLoginInputs);
          source.data.remove(sourceLoginNeedsValidation);
          source.data["account"] = null;
          source.account?.logout();
          source.saveData();
          ComicSourceManager().notifyStateChange();
          setState(() {});
        },
        trailing: const Icon(PhosphorIconsRegular.signOut),
      );
    }
  }
}

class _LoginPage extends StatefulWidget {
  const _LoginPage({required this.config, required this.source});

  final AccountConfig config;

  final ComicSource source;

  @override
  State<_LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<_LoginPage> {
  String username = "";
  String password = "";
  bool loading = false;

  final Map<String, String> _cookies = {};

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const Appbar(title: Text('')),
      body: Center(
        child: Container(
          padding: const EdgeInsets.all(16),
          constraints: const BoxConstraints(maxWidth: 400),
          child: AutofillGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text("Login".tl, style: ts.s24),
                const SizedBox(height: 32),
                if (widget.config.cookieFields == null)
                  TextField(
                    decoration: InputDecoration(
                      labelText: "Username".tl,
                      border: AppRadius.inputBorder,
                    ),
                    enabled: widget.config.login != null,
                    onChanged: (s) {
                      username = s;
                    },
                    autofillHints: const [AutofillHints.username],
                  ).paddingBottom(16),
                if (widget.config.cookieFields == null)
                  TextField(
                    decoration: InputDecoration(
                      labelText: "Password".tl,
                      border: AppRadius.inputBorder,
                    ),
                    obscureText: true,
                    enabled: widget.config.login != null,
                    onChanged: (s) {
                      password = s;
                    },
                    onSubmitted: (s) => login(),
                    autofillHints: const [AutofillHints.password],
                  ).paddingBottom(16),
                for (var field in widget.config.cookieFields ?? <String>[])
                  TextField(
                    decoration: InputDecoration(
                      labelText: field,
                      border: AppRadius.inputBorder,
                    ),
                    obscureText: true,
                    enabled: widget.config.validateCookies != null,
                    onChanged: (s) {
                      _cookies[field] = s;
                    },
                  ).paddingBottom(16),
                if (widget.config.login == null &&
                    widget.config.cookieFields == null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(PhosphorIconsRegular.warningCircle),
                      const SizedBox(width: 8),
                      Text("Login with password is disabled".tl),
                    ],
                  )
                else
                  FilledButton(
                    onPressed: loading ? null : login,
                    child: LoadingButtonChild(
                      isLoading: loading,
                      color: context.colorScheme.onPrimary,
                      child: Text("Continue".tl),
                    ),
                  ),
                if (widget.source.data[sourceLoginInputs] case List values
                    when widget.source.data[sourceLoginNeedsValidation] == true &&
                        widget.config.validateCookies != null &&
                        values.length == widget.config.cookieFields?.length &&
                        values.every((value) => value is String))
                  TextButton(
                    onPressed: loading ? null : () => _loginWithCookies(values.cast<String>()),
                    child: Text('Use synced login credentials'.tl),
                  ),
                const SizedBox(height: 24),
                if (widget.config.loginWebsite != null)
                  TextButton(
                    onPressed: () {
                      if (App.isLinux) {
                        loginWithWebview2();
                      } else {
                        loginWithWebview();
                      }
                    },
                    child: Text("Login with webview".tl),
                  ),
                const SizedBox(height: 8),
                if (widget.config.registerWebsite != null)
                  TextButton(
                    onPressed: () =>
                        launchUrlString(widget.config.registerWebsite!),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(PhosphorIconsRegular.link),
                        const SizedBox(width: 8),
                        Text("Create Account".tl),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void login() {
    if (widget.config.login != null) {
      if (username.isEmpty || password.isEmpty) {
        showToast(
          message: "Cannot be empty".tl,
          icon: const Icon(PhosphorIconsRegular.warningCircle),
          context: context,
        );
        return;
      }
      setState(() {
        loading = true;
      });
      widget.config.login!(username, password).then((value) {
        if (value.error) {
          context.showMessage(
            message: friendlyError(value.errorMessage!, cause: value.errorCause).summary,
          );
          setState(() {
            loading = false;
          });
        } else {
          if (mounted) {
            context.pop();
          }
        }
      });
    } else if (widget.config.validateCookies != null) {
      _loginWithCookies(widget.config.cookieFields!.map((e) => _cookies[e] ?? '').toList());
    }
  }

  Future<void> _loginWithCookies(List<String> values) async {
    setState(() => loading = true);
    final valid = await widget.config.validateCookies!(values);
    if (!mounted) return;
    if (!valid) {
      context.showMessage(message: "Invalid cookies".tl);
      setState(() => loading = false);
      return;
    }
    final origin = Uri.tryParse(widget.config.loginWebsite ?? '');
    final jar = SingleInstanceCookieJar.instance;
    final data = widget.source.data;
    if (origin != null && origin.host.isNotEmpty && jar != null) {
      data[sourceLoginCookies] = captureSourceLoginCookies(
        origin, jar.cookiesMatchingLogin(origin, values),
      );
    } else {
      data.remove(sourceLoginCookies);
    }
    data[sourceLoginInputs] = List.of(values);
    data.remove(sourceLoginNeedsValidation);
    data.remove('_localStorage');
    data['account'] = 'ok';
    await widget.source.saveData();
    if (mounted) context.pop();
  }

  void loginWithWebview() async {
    var url = widget.config.loginWebsite!;
    var title = '';
    bool success = false;

    void validate(InAppWebViewController c) async {
      if (widget.config.checkLoginStatus != null &&
          widget.config.checkLoginStatus!(url, title)) {
        var cookies = (await c.getCookies(url)) ?? [];
        var localStorageItems = await c.webStorage.localStorage.getItems();
        var mappedLocalStorage = <String, dynamic>{};
        for (var item in localStorageItems) {
          if (item.key != null) {
            mappedLocalStorage[item.key!] = item.value;
          }
        }
        widget.source.data['_localStorage'] = mappedLocalStorage;
        widget.source.data.remove(sourceLoginInputs);
        widget.source.data.remove(sourceLoginNeedsValidation);
        widget.source.data[sourceLoginCookies] = captureSourceLoginCookies(
          Uri.parse(url), cookies,
        );
        await widget.source.saveData();
        SingleInstanceCookieJar.instance?.saveFromResponse(
          Uri.parse(url),
          cookies,
        );
        success = true;
        widget.config.onLoginWithWebviewSuccess?.call();
        App.mainNavigatorKey?.currentContext?.pop();
      }
    }

    await context.to(
      () => AppWebview(
        initialUrl: widget.config.loginWebsite!,
        onNavigation: (u, c) {
          url = u;
          validate(c);
          return false;
        },
        onTitleChange: (t, c) {
          title = t;
          validate(c);
        },
      ),
    );
    if (success) {
      widget.source.data['account'] = 'ok';
      widget.source.saveData();
      context.pop();
    }
  }

  // for linux
  void loginWithWebview2() async {
    if (!await DesktopWebview.isAvailable()) {
      context.showMessage(message: "Webview is not available".tl);
    }

    var url = widget.config.loginWebsite!;
    var title = '';
    bool success = false;

    void onClose() {
      if (success) {
        widget.source.data['account'] = 'ok';
        widget.source.saveData();
        context.pop();
      }
    }

    void validate(DesktopWebview webview) async {
      if (widget.config.checkLoginStatus != null &&
          widget.config.checkLoginStatus!(url, title)) {
        var cookiesMap = await webview.getCookies(url);
        var cookies = <io.Cookie>[];
        cookiesMap.forEach((key, value) {
          cookies.add(io.Cookie(key, value));
        });
        SingleInstanceCookieJar.instance?.saveFromResponse(
          Uri.parse(url),
          cookies,
        );
        var localStorageJson = await webview.evaluateJavascript(
          "JSON.stringify(window.localStorage);",
        );
        var localStorage = <String, dynamic>{};
        try {
          var decoded = jsonDecode(localStorageJson ?? '');
          if (decoded is Map<String, dynamic>) {
            localStorage = decoded;
          }
        } catch (e) {
          Log.error("ComicSourcePage", "Failed to parse localStorage JSON\n$e");
        }
        widget.source.data['_localStorage'] = localStorage;
        widget.source.data.remove(sourceLoginInputs);
        widget.source.data.remove(sourceLoginNeedsValidation);
        widget.source.data[sourceLoginCookies] = captureSourceLoginCookies(
          Uri.parse(url), cookies,
        );
        await widget.source.saveData();
        success = true;
        widget.config.onLoginWithWebviewSuccess?.call();
        webview.close();
        onClose();
      }
    }

    var webview = DesktopWebview(
      initialUrl: widget.config.loginWebsite!,
      onTitleChange: (t, webview) {
        title = t;
        validate(webview);
      },
      onNavigation: (u, webview) {
        url = u;
        validate(webview);
      },
      onClose: onClose,
    );

    webview.open();
  }
}
