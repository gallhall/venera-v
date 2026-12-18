import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/context.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/sync/canonical_json.dart' show canonicalize;
import 'package:venera/foundation/sync/engine/restore_points.dart';
import 'package:venera/foundation/sync/engine/sync_engine.dart';
import 'package:venera/foundation/sync/entity_rules.dart';
import 'package:venera/foundation/sync/local/favorites_adapter.dart';
import 'package:venera/foundation/sync/merger.dart' show display;
import 'package:venera/foundation/sync/remote/dav.dart';
import 'package:venera/foundation/sync/remote/remote_store.dart';
import 'package:venera/foundation/sync/source_vault/crypto.dart';
import 'package:venera/foundation/sync/source_vault/vault.dart' show VaultChoice;
import 'package:venera/foundation/sync/sync_actions.dart';
import 'package:venera/foundation/sync/sync_controller.dart';
import 'package:venera/foundation/sync/sync_state.dart';
import 'package:venera/foundation/sync/sync_store.dart';
import 'package:venera/foundation/sync/version.dart';
import 'package:venera/utils/translations.dart';

/// What the button says while a stage runs (spec §9.2).
String stageText(SyncStage? s) => switch (s) {
  null || SyncStage.scan => 'Checking local changes'.tl,
  SyncStage.download => 'Downloading'.tl,
  SyncStage.merge => 'Merging'.tl,
  SyncStage.check => 'Safety check'.tl,
  SyncStage.plan => 'Preparing changes'.tl,
  SyncStage.apply => 'Writing, please wait'.tl,
  SyncStage.publish => 'Uploading'.tl,
};

String _networkFailureText(SyncReport report) =>
    report.outcome == SyncOutcome.partial && report.stage == SyncStage.publish
    ? 'Local changes saved. Upload interrupted. Try syncing again.'.tl
    : 'WebDAV connection failed. Check your network and try again.'.tl;

/// The reason of a report, for the user.
String reasonText(SyncReport r) {
  var e = r.error;
  if (e is RestorePointFailed) {
    return 'Could not save a safety copy. Check your free space and try again.'.tl;
  }
  var tooLarge = tooLargeOf(r);
  if (tooLarge != null) {
    if (tooLarge.recordTooLarge) {
      return 'A favorites record exceeds the sync size limit'.tl;
    }
    return 'Sync data too large: @a records, @b metadata entries'.tlParams({
      'a': tooLarge.businessRecords,
      'b': tooLarge.metadata,
    });
  }
  if (e is DavException) {
    return switch (e.kind) {
      DavErrorKind.auth =>
        'Authentication failed. Check the account or password'.tl,
      DavErrorKind.forbidden => 'No permission: @p'.tlParams({
        'p': e.path ?? '',
      }),
      DavErrorKind.insufficientStorage => 'Not enough space on the server'.tl,
      DavErrorKind.busy =>
        'The server is busy or requests are too frequent. Try again later'.tl,
      DavErrorKind.network => _networkFailureText(r),
      _ => 'Check your WebDAV settings and try again.'.tl,
    };
  }
  if (e is DavNetworkError) return _networkFailureText(r);
  if (e is ListingUnreliable) {
    return 'The remote listing is unreliable; nothing was merged or published'
        .tl;
  }
  if (e is RemoteFormatNewer) {
    return 'The data on the server is from a newer version. Please update the app'
        .tl;
  }
  return switch (r.reason) {
    null => _vaultIssueText(r.sourceVaultIssue),
    'suspected deletions wait for confirmation' =>
      'Some records are missing. Review them in Advanced management.'.tl,
    'this device identity is in conflict' =>
      'Another device uses the same sync identity'.tl,
    'this device has been retired' =>
      'This device was retired. Rejoin using a new identity'.tl,
    'historical recovery will retry next sync' =>
      'Recovery from older versions will retry on the next sync'.tl,
    'device retirement needs verified acknowledgements' =>
      'Other devices have yet to confirm this device’s latest sync. You can archive it now and try retirement again later'
          .tl,
    'device retirement could not be confirmed' =>
      'The server did not confirm retirement. Check again on the next sync'.tl,
    'writing will finish on the next start' =>
      'Writing will finish on the next start'.tl,
    'the upload could not be confirmed; retried next sync' =>
      'The upload could not be confirmed; it is retried next time'.tl,
    'a restored favorites folder cannot be matched unambiguously' =>
      'The restored favorites folder matches multiple folders. Rename it and try again'
          .tl,
    'the remote state is invalid' =>
      'The sync data on the server is invalid; nothing was changed'.tl,
    'network error' ||
    'network error while publishing' => _networkFailureText(r),
    'sync.db is newer than this app' =>
      'Update the app to continue syncing.'.tl,
    _ => 'Try again or check the sync log in Advanced management.'.tl,
  };
}

String _vaultIssueText(VaultIssue? issue) => switch (issue) {
  null => '',
  VaultIssue.locked => 'Unlock source sync in Advanced management.'.tl,
  VaultIssue.authentication => 'The source sync passphrase is wrong or the encrypted data was changed.'.tl,
  VaultIssue.invalid => 'Encrypted sources could not be verified. Check that all devices use the same passphrase.'.tl,
  VaultIssue.interrupted => 'Encrypted source sync was interrupted. Try again.'.tl,
  VaultIssue.approval => 'Tap Sync now to review new source scripts.'.tl,
  VaultIssue.changed => 'Sources changed during sync. Try again.'.tl,
  VaultIssue.conflict => 'There are conflicting source or sign-in changes. Both versions are kept.'.tl,
  VaultIssue.localMissing => 'A source or sign-in disappeared without a recorded removal. Encrypted source sync is paused.'.tl,
  VaultIssue.tooLarge => 'Encrypted source data exceeds the size limit.'.tl,
};

Future<bool> _confirmSyncedScript(
  BuildContext context,
  String source,
  String version,
  String digest,
) async {
  if (!context.mounted) return false;
  var approved = false;
  await showConfirmDialog(
    context: context,
    title: 'Run a synced source script?'.tl,
    content: 'Source @s · Version @v\nSHA-256: @h\nOnly continue if you trust the device that shared this script.'
        .tlParams({'s': source, 'v': version, 'h': digest}),
    onConfirm: () => approved = true,
  );
  return approved;
}

String formatSyncTime(BuildContext context, DateTime time) {
  final local = MaterialLocalizations.of(context);
  final clock = local.formatTimeOfDay(
    TimeOfDay.fromDateTime(time),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return '${local.formatShortDate(time)} $clock';
}

/// One line about the last sync.
String statusText(SyncController c) {
  var r = c.lastReport;
  switch (c.state) {
    case SyncUiState.running:
      return stageText(c.stage);
    case SyncUiState.idle:
      if (r?.outcome == SyncOutcome.cancelled) return 'Sync cancelled'.tl;
      return 'Ready to sync'.tl;
    case SyncUiState.done:
      var n = r?.unrepresentable ?? 0;
      return n == 0
          ? 'Synced'.tl
          : 'Synced; this device cannot store @n records'.tlParams({'n': n});
    case SyncUiState.partial:
      var text = r == null ? '' : reasonText(r);
      if (text.isEmpty && (r?.paused.isNotEmpty ?? false)) {
        text = 'Some kinds were paused: too many records disappeared'.tl;
      }
      if (text.isEmpty && (r?.skipped ?? 0) > 0) {
        text = 'Some records changed during the sync; synced next time'.tl;
      }
      return '${'Partly synced'.tl}${text.isEmpty ? '' : ': $text'}';
    case SyncUiState.needsAttention:
      var text = r == null ? '' : reasonText(r);
      return '${'Needs attention'.tl}${text.isEmpty ? '' : ': $text'}';
    case SyncUiState.failed:
      var text = r == null ? '' : reasonText(r);
      return '${'Sync failed'.tl}${text.isEmpty ? '' : ': $text'}';
  }
}

IconData statusIcon(SyncUiState s) => switch (s) {
  SyncUiState.idle || SyncUiState.running => PhosphorIconsRegular.arrowsClockwise,
  SyncUiState.done => PhosphorIconsRegular.cloudCheck,
  SyncUiState.partial => PhosphorIconsRegular.arrowsClockwise,
  SyncUiState.needsAttention => PhosphorIconsRegular.warningOctagon,
  SyncUiState.failed => PhosphorIconsRegular.warning,
};

/// The home page's sync card: 立即同步 and the button's states.
class SyncStatusCard extends StatefulWidget {
  const SyncStatusCard({super.key, this.opensDetails = false});

  final bool opensDetails;

  @override
  State<SyncStatusCard> createState() => _SyncStatusCardState();
}

class _SyncStatusCardState extends State<SyncStatusCard> {
  @override
  void initState() {
    super.initState();
    SyncController().addListener(_update);
  }

  @override
  void dispose() {
    SyncController().removeListener(_update);
    super.dispose();
  }

  void _update() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    var c = SyncController();
    var error =
        c.state == SyncUiState.failed || c.state == SyncUiState.needsAttention;
    final compact = widget.opensDetails &&
        !error &&
        !c.running &&
        c.state != SyncUiState.partial &&
        (c.lastReport?.unrepresentable ?? 0) == 0 &&
        MediaQuery.textScalerOf(context).scale(16) <= 20;
    final status = Text(
      statusText(c),
      style: Theme.of(context).textTheme.bodyMedium,
      maxLines: widget.opensDetails ? 2 : null,
      overflow: widget.opensDetails ? TextOverflow.ellipsis : null,
    );
    final lastSync = c.lastSuccess;
    final timestamp = lastSync == null
        ? null
        : Text(
            'Last successful sync: @time'.tlParams({
              'time': formatSyncTime(context, lastSync),
            }),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: context.colorScheme.onSurfaceVariant,
            ),
          );
    final action = c.running
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              IconButton(
                key: const ValueKey('sync-cancel'),
                tooltip: 'Cancel'.tl,
                icon: const Icon(PhosphorIconsRegular.x),
                onPressed: c.canCancel ? c.cancel : null,
              ),
            ],
          )
        : FilledButton.tonal(
            key: const ValueKey('sync-now'),
            style: compact
                ? FilledButton.styleFrom(
                    backgroundColor: context.colorScheme.surfaceContainerHigh,
                    foregroundColor: context.colorScheme.primary,
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                  )
                : null,
            onPressed: () => c.syncNow(
              approveSourceScript: (s, v, h) =>
                  _confirmSyncedScript(context, s, v, h),
            ),
            child: Text('Sync now'.tl),
          );
    final title = Text(
      'Two-way Sync'.tl,
      style: compact
          ? null
          : Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
    );
    final open = widget.opensDetails
        ? () => showSubPage(context, const SyncPage())
        : null;
    if (compact) {
      return AppCard(
        onTap: open,
        child: ListTile(
          leading: Icon(statusIcon(c.state), color: context.colorScheme.primary),
          title: title,
          subtitle: Wrap(
            spacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [status, ?timestamp],
          ),
          trailing: action,
        ),
      );
    }
    final colors = context.colorScheme;
    return AppCard(
      onTap: open,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AppIconBox(
                statusIcon(c.state),
                size: 40,
                color: error ? colors.errorContainer : colors.primaryContainer,
                iconColor: error ? colors.onErrorContainer : colors.onPrimaryContainer,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(child: title),
              if (c.running) action,
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Semantics(liveRegion: true, child: status),
          if (timestamp != null) ...[
            const SizedBox(height: AppSpacing.xs),
            timestamp,
          ],
          if (!c.running) ...[
            const SizedBox(height: AppSpacing.md),
            action,
          ],
        ],
      ),
    );
  }
}

/// Asks before the first sync (spec §7.1 step 1). True to go on.
Future<bool> showFirstSyncDialog(BuildContext context) async {
  var ok = false;
  await showConfirmDialog(
    context: context,
    title: 'Turn on two-way sync'.tl,
    content:
        'History, Watch Later, and local favorites are merged with your other devices. A safety restore point of this device is made first.\n\nRecords deleted before sync was turned on have no deletion record, so they may come back from other devices on the first sync.'
            .tl,
    onConfirm: () => ok = true,
  );
  return ok;
}

/// Everyday sync controls. Management pages load their data only when opened.
class SyncPage extends StatefulWidget {
  const SyncPage({super.key});

  @override
  State<SyncPage> createState() => _SyncPageState();
}

Future<void> _sourcePassphraseDialog(
  BuildContext context,
  SyncController controller,
) => showDialog<void>(
  context: context,
  builder: (_) => _SourcePassphraseDialog(controller),
);

class _SourcePassphraseDialog extends StatefulWidget {
  const _SourcePassphraseDialog(this.controller);
  final SyncController controller;

  @override
  State<_SourcePassphraseDialog> createState() => _SourcePassphraseDialogState();
}

class _SourcePassphraseDialogState extends State<_SourcePassphraseDialog> {
  final _input = TextEditingController();
  bool _visible = false;
  bool _invalid = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ContentDialog(
    title: 'Encrypted sources and sign-ins'.tl,
    showCloseButton: false,
    content: Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Generate a passphrase on the first device, then enter the same passphrase on your other devices. Save it somewhere safe. It cannot be recovered from WebDAV.'.tl,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _input,
            obscureText: !_visible,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Source sync passphrase'.tl,
              errorText: _invalid ? 'Enter a valid source sync passphrase'.tl : null,
              suffixIcon: IconButton(
                tooltip: (_visible ? 'Hide passphrase' : 'Show passphrase').tl,
                onPressed: () => setState(() => _visible = !_visible),
                icon: Icon(_visible ? PhosphorIconsRegular.eyeSlash : PhosphorIconsRegular.eye),
              ),
            ),
          ),
          TextButton(
            onPressed: () => setState(() {
              _input.text = VaultKey.generatePassphrase();
              _invalid = false;
              _visible = true;
            }),
            child: Text('Generate a passphrase'.tl),
          ),
          Text(
            'Full backups have their own settings and can still contain sign-ins.'.tl,
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text('Cancel'.tl),
      ),
      FilledButton(
        onPressed: () {
          try {
            widget.controller.unlockSourceSync(_input.text);
            Navigator.of(context).pop();
          } on VaultAuthentication {
            setState(() => _invalid = true);
          }
        },
        child: Text('Unlock'.tl),
      ),
    ],
  );
}

/// Rebuilds a page whenever the controller changes: a sync that ends while
/// the page is open shows its results at once.
mixin _FollowsSync<T extends StatefulWidget> on State<T> {
  @override
  void initState() {
    super.initState();
    SyncController().addListener(_update);
  }

  @override
  void dispose() {
    SyncController().removeListener(_update);
    super.dispose();
  }

  void _update() {
    if (mounted) setState(() {});
  }
}

class _SyncPageState extends State<SyncPage> with _FollowsSync {
  @override
  Widget build(BuildContext context) {
    final c = SyncController();
    final report = c.lastReport;
    final reviewDeletes = !c.running &&
        report?.reason == 'suspected deletions wait for confirmation';
    return SubPage(
      title: 'Sync settings'.tl,
      body: ListView(
        children: [
          const SyncStatusCard(),
          AppCard(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(PhosphorIconsRegular.arrowsClockwise),
                  title: Text('Automatic sync'.tl),
                  subtitle: Text('When you open or return to the app, then every 10 minutes while active.'.tl),
                  value: c.automatic,
                  onChanged: c.enabled ? c.setAutomatic : null,
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: const Icon(PhosphorIconsRegular.slidersHorizontal),
                  title: Text('Advanced management'.tl),
                  subtitle: reviewDeletes ? Text('Review missing records'.tl) : null,
                  trailing: const Icon(PhosphorIconsRegular.caretRight),
                  onTap: () => showSubPage(context, const _SyncManagementPage()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SyncManagementPage extends StatefulWidget {
  const _SyncManagementPage();

  @override
  State<_SyncManagementPage> createState() => _SyncManagementPageState();
}

class _SyncManagementPageState extends State<_SyncManagementPage> with _FollowsSync {
  @override
  Widget build(BuildContext context) {
    var c = SyncController();
    final store = c.store?.readOnly == true ? null : c.store;
    var suspects = store?.suspects().length ?? 0;
    var conflictCount = store == null
        ? 0
        : conflicts(store).length +
              retainedFavoriteFolders(store.load()).length;
    var unrepresentable = store?.unrepresentable().length ?? 0;
    var archived = store?.archiveEntries().length ?? 0;
    return SubPage(
      title: 'Advanced management'.tl,
      body: ListTileTheme.merge(
        visualDensity: MediaQuery.sizeOf(context).height <= 680
            ? const VisualDensity(vertical: -2)
            : null,
        horizontalTitleGap: AppSpacing.sm,
        child: ListView(
          children: [
            AppCard(
              child: Column(
                children: [
                  if (c.enabled)
                    ListTile(
                      leading: const Icon(PhosphorIconsRegular.lock),
                      title: Text('Encrypted sources and sign-ins'.tl),
                      subtitle: Text([
                        c.sourceSyncUnlocked
                            ? 'Unlocked until the app closes'.tl
                            : c.sourceSyncEnabled ? 'Locked'.tl : 'Off'.tl,
                        if (c.lastReport?.sourceVaultIssue case final VaultIssue issue)
                          _vaultIssueText(issue),
                      ].join('\n')),
                      onTap: c.running ? null : () => _sourcePassphraseDialog(context, c),
                      trailing: c.sourceSyncEnabled
                          ? IconButton(
                              tooltip: 'Turn off source sync on this device'.tl,
                              onPressed: c.running ? null : c.disableSourceSync,
                              icon: const Icon(PhosphorIconsRegular.linkBreak),
                            )
                          : null,
                    ),
                  if (c.sourceChoices.isNotEmpty)
                    ListTile(
                      leading: const Icon(PhosphorIconsRegular.gitFork),
                      title: Text('Source conflicts and archive'.tl),
                      onTap: () => showSubPage(context, const _SourceConflictsPage()),
                    ),
                  ListTile(
                    leading: const Icon(PhosphorIconsRegular.devices),
                    title: Text('Sync devices'.tl),
                    subtitle: c.identityIsolated
                        ? Text('This device needs a new sync identity'.tl)
                        : null,
                    onTap: () => showSubPage(context, const SyncDevicesPage()),
                  ),
                  if (c.lastReport?.identityConflict ?? false)
                    ListTile(
                      leading: const Icon(PhosphorIconsRegular.warning),
                      title: Text(
                        'Some edits may be unavailable if all copies were lost before the identity conflict was found'
                            .tl,
                      ),
                    ),
                ],
              ),
            ),
            AppCard(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(PhosphorIconsRegular.trash),
                    title: Text('Review missing records'.tl),
                    trailing: AppBadge('$suspects', highlighted: suspects > 0),
                    onTap: store == null ? null : () => showSubPage(context, const SuspectsPage()),
                  ),
                  ListTile(
                    leading: const Icon(PhosphorIconsRegular.gitFork),
                    title: Text('Sync conflicts'.tl),
                    trailing: AppBadge('$conflictCount', highlighted: conflictCount > 0),
                    onTap: store == null ? null : () => showSubPage(context, const ConflictsPage()),
                  ),
                  ListTile(
                    leading: const Icon(PhosphorIconsRegular.hardDrives),
                    title: Text('Cannot be stored on this device'.tl),
                    subtitle: Text(
                      'Kept in sync and on other devices; not a failure'.tl,
                    ),
                    trailing: AppBadge('$unrepresentable'),
                    onTap: store == null ? null : () => showSubPage(context, const UnrepresentablePage()),
                  ),
                ],
              ),
            ),
            AppCard(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(PhosphorIconsRegular.package),
                    title: Text('Sync archive'.tl),
                    subtitle: Text(
                      'Resolved entries are kept @n days'.tlParams({
                        'n': c.archiveDays,
                      }),
                    ),
                    trailing: AppBadge('$archived'),
                    onTap: store == null ? null : () => showSubPage(context, const ArchivePage()),
                  ),
                  ListTile(
                    leading: const Icon(PhosphorIconsRegular.arrowCounterClockwise),
                    title: Text('Restore points'.tl),
                    trailing: const Icon(PhosphorIconsRegular.caretRight),
                    onTap: () => showSubPage(context, const _RestorePointsPage()),
                  ),
                  ListTile(
                    leading: const Icon(PhosphorIconsRegular.receipt),
                    title: Text('Sync log'.tl),
                    trailing: const Icon(PhosphorIconsRegular.caretRight),
                    onTap: () => showSubPage(context, const _SyncLogPage()),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RestorePointsPage extends StatelessWidget {
  const _RestorePointsPage();

  @override
  Widget build(BuildContext context) {
    final store = SyncController().store;
    final points = store == null || store.readOnly
        ? const <RestorePointRow>[]
        : store.restorePoints().reversed;
    return SubPage(
      title: 'Restore points'.tl,
      body: points.isEmpty
          ? AppEmptyView(text: 'No restore points yet'.tl)
          : ListView(
              children: [
                for (final point in points)
                  ExpansionTile(
                    title: Text(formatSyncTime(context, DateTime.fromMillisecondsSinceEpoch(point.createdAt))),
                    subtitle: Text(point.kind == RestoreKind.first
                        ? 'Before the first sync'.tl
                        : 'Before a large change'.tl),
                    children: [
                      ListTile(
                        title: Text(point.verified ? 'Verified when created'.tl : 'Not verified'.tl),
                        subtitle: SelectableText(point.path),
                      ),
                    ],
                  ),
              ],
            ),
    );
  }
}

class _SyncLogPage extends StatefulWidget {
  const _SyncLogPage();

  @override
  State<_SyncLogPage> createState() => _SyncLogPageState();
}

class _SyncLogPageState extends State<_SyncLogPage> with _FollowsSync {
  @override
  Widget build(BuildContext context) {
    final logs = Log.logs.reversed.where((item) => item.title == 'Sync').toList();
    return SubPage(
      title: 'Sync log'.tl,
      body: logs.isEmpty
          ? AppEmptyView(text: 'No sync activity this session'.tl)
          : ListView.builder(
              itemCount: logs.length,
              itemBuilder: (context, index) {
                final item = logs[index];
                return ListTile(
                  title: Text(formatSyncTime(context, item.time)),
                  subtitle: SelectableText(item.content),
                );
              },
            ),
    );
  }
}

class _SourceConflictsPage extends StatefulWidget {
  const _SourceConflictsPage();

  @override
  State<_SourceConflictsPage> createState() => _SourceConflictsPageState();
}

class _SourceConflictsPageState extends State<_SourceConflictsPage> with _FollowsSync {
  @override
  Widget build(BuildContext context) {
    final c = SyncController();
    final items = c.sourceChoices;
    return SubPage(
      title: 'Source conflicts and archive'.tl,
      body: ListView(
        children: [
          if (c.running) const LinearProgressIndicator(),
          for (final choice in items)
            ListTile(
              leading: choice.current
                  ? const Icon(PhosphorIconsRegular.checkCircle)
                  : null,
              title: Text(_choiceTitle(choice)),
              subtitle: Text(_choiceText(choice)),
              trailing: TextButton(
                onPressed: c.running ? null : () => _useVersion(context, c, choice),
                child: Text('Use this version'.tl),
              ),
            ),
        ],
      ),
    );
  }

  String _choiceTitle(VaultChoice choice) => switch (choice.key.entity) {
    ['source-setting', 'comicSourceListUrl'] => 'Comic source list address'.tl,
    ['source-setting', 'kazumiRuleRepoUrl'] =>
      'Kazumi rule repository address'.tl,
    ['source-setting', 'animekoSubscriptionUrl'] =>
      'Animeko subscription address'.tl,
    ['source-account', 'bangumi'] => 'Bangumi',
    ['source', String key] => ComicSource.find(key)?.name ?? 'Unknown source'.tl,
    _ => 'Source settings'.tl,
  };

  String _choiceDevice(VaultChoice choice) {
    final number = choice.peerNumber;
    if (number == null) return 'This device'.tl;
    final platform = switch (choice.deviceName) {
      'windows' => 'Windows',
      'android' => 'Android',
      'ios' => 'iOS',
      'macos' => 'macOS',
      'linux' => 'Linux',
      'fuchsia' => 'Fuchsia',
      _ => null,
    };
    final device = 'Device @n'.tlParams({'n': number});
    return platform == null ? device : '$platform · $device';
  }

  String _choiceText(VaultChoice choice) {
    final kind = switch (choice.key.register) {
      'login' => 'Sign-in'.tl,
      'definition' => 'Source definition'.tl,
      _ => 'Source settings'.tl,
    };
    final operation = choice.archived
        ? 'Archived'.tl
        : choice.current ? 'Currently in use'.tl : 'Concurrent version'.tl;
    final date = choice.at > 0 && choice.at < 8640000000000000
        ? MaterialLocalizations.of(context).formatShortDate(
            DateTime.fromMillisecondsSinceEpoch(choice.at),
          )
        : null;
    return [
      [
        operation,
        _choiceDevice(choice),
        if (choice.deleted) 'Deleted'.tl,
        if (choice.key.entity.first != 'source-setting') kind,
        if (date != null) date,
      ].join(' · '),
      if (choice.address != null) choice.address!,
    ].join('\n');
  }

  Future<void> _useVersion(
    BuildContext context, SyncController controller, VaultChoice choice,
  ) async {
    var confirmed = false;
    await showConfirmDialog(
      context: context,
      title: 'Use this version'.tl,
      content: 'This change will sync to your other devices. Restoring an old sign-in may require logging in again.'.tl,
      onConfirm: () => confirmed = true,
    );
    if (confirmed && context.mounted) {
      await controller.syncNow(
        sourceChoice: choice,
        approveSourceScript: (s, v, h) => _confirmSyncedScript(context, s, v, h),
      );
    }
  }
}

class SyncDevicesPage extends StatefulWidget {
  const SyncDevicesPage({super.key});

  @override
  State<SyncDevicesPage> createState() => _SyncDevicesPageState();
}

enum _DeviceAction { archive, unarchive, retire }

class _SyncDevicesPageState extends State<SyncDevicesPage> with _FollowsSync {
  Future<void> _recover(
    BuildContext context,
    SyncController c,
  ) => showConfirmDialog(
    context: context,
    title: 'Rejoin with a new identity'.tl,
    content:
        'A verified safety restore point is created first. Edits still available on this device are carried over'
            .tl,
    onConfirm: () => c.syncNow(rescueIdentity: true),
  );

  Future<void> _act(
    BuildContext context,
    SyncController c,
    SyncDevice device,
    _DeviceAction action,
  ) async {
    if (action == _DeviceAction.unarchive) {
      c.setDeviceArchived(device.id, false);
      return;
    }
    final retire = action == _DeviceAction.retire;
    await showConfirmDialog(
      context: context,
      title: retire ? 'Retire sync device'.tl : 'Archive sync device'.tl,
      content: retire
          ? 'Retirement requires confirmed copies of this device’s latest sync. The old identity cannot publish again'
                .tl
          : 'Archiving keeps the device’s files and excludes its acknowledgements from this device’s cleanup checks'
                .tl,
      onConfirm: () async {
        if (retire) {
          await c.syncNow(retireDevice: device.id);
        } else {
          c.setDeviceArchived(device.id, true);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = SyncController();
    return SubPage(
      title: 'Sync devices'.tl,
      body: ListView(
        children: [
          if (c.running || c.lastReport != null)
            ListTile(
              title: Text(statusText(c)),
              trailing: c.running
                  ? IconButton(
                      icon: const Icon(PhosphorIconsRegular.x),
                      tooltip: 'Cancel'.tl,
                      onPressed: c.canCancel ? c.cancel : null,
                    )
                  : null,
            ),
          if (c.identityIsolated)
            ListTile(
              title: Text('Rejoin with a new identity'.tl),
              leading: const Icon(PhosphorIconsRegular.warning),
              onTap: c.enabled && !c.running
                  ? () => _recover(context, c)
                  : null,
            ),
          for (final device in c.devices)
            ListTile(
              leading: Icon(
                device.local
                    ? PhosphorIconsRegular.devices
                    : PhosphorIconsRegular.deviceMobile,
              ),
              title: Text(
                device.local
                    ? 'This device'.tl
                    : device.name.isEmpty
                    ? 'Sync device'.tl
                    : device.name,
              ),
              subtitle: Text(
                [
                  device.id,
                  if (device.retired)
                    'Retired'.tl
                  else if (device.archived)
                    'Archived on this device'.tl
                  else if (device.isolated)
                    'Identity conflict'.tl,
                ].join('\n'),
              ),
              trailing: device.local || device.retired || c.running
                  ? null
                  : PopupMenuButton<_DeviceAction>(
                      onSelected: (action) => _act(context, c, device, action),
                      itemBuilder: (_) => [
                        if (device.archived)
                          PopupMenuItem(
                            value: _DeviceAction.unarchive,
                            child: Text('Unarchive sync device'.tl),
                          )
                        else
                          PopupMenuItem(
                            value: _DeviceAction.archive,
                            child: Text('Archive sync device'.tl),
                          ),
                        if (c.enabled && device.generation > 0)
                          PopupMenuItem(
                            value: _DeviceAction.retire,
                            child: Text('Retire sync device'.tl),
                          ),
                      ],
                    ),
            ),
        ],
      ),
    );
  }
}

String _fieldsText(Version v) {
  if (v.deleted) return 'Deleted'.tl;
  return [
    for (var e in v.fields.entries)
      if (e.value != null && e.value != '') '${e.key}: ${e.value}',
  ].join('\n');
}

String _when(Hlc h) =>
    DateTime.fromMillisecondsSinceEpoch(h.physical).toString().split('.')[0];

/// 疑似删除: delete everywhere, or keep and write back.
class SuspectsPage extends StatefulWidget {
  const SuspectsPage({super.key});

  @override
  State<SuspectsPage> createState() => _SuspectsPageState();
}

class _SuspectsPageState extends State<SuspectsPage> with _FollowsSync {
  @override
  Widget build(BuildContext context) {
    var c = SyncController();
    var store = c.store;
    var keys = store?.suspects().keys.toList() ?? const <String>[];
    var state = store?.load();
    var report = c.lastReport;
    final showNotice = keys.isNotEmpty ||
        report?.reason == 'suspected deletions wait for confirmation';
    return SubPage(
      title: 'Review missing records'.tl,
      body: ListView(
        children: [
          if (showNotice)
            ListTile(
              leading: const Icon(PhosphorIconsRegular.info),
              title: Text('Keep restores the record here. Delete removes it from all devices on the next sync.'.tl),
            ),
          if (keys.isEmpty)
            AppEmptyView(text: 'Nothing to handle'.tl)
          else
            for (var ek in keys)
              ListTile(
                title: Text(titleOf(state!, entityOf(ek))),
                subtitle: Text(
                  (switch (entityOf(ek).first) {
                    'h' => 'History',
                    'w' => 'Watch Later',
                    _ => 'Local Favorites',
                  }).tl,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      onPressed: c.running ? null : () {
                        keepRecord(store!, ek);
                        c.changed();
                        setState(() {});
                      },
                      child: Text('Keep'.tl),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: context.colorScheme.error),
                      onPressed: c.running ? null : () {
                        confirmDeletion(store!, ek);
                        c.changed();
                        setState(() {});
                      },
                      child: Text('Delete'.tl),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

String? _orderingTitle(SyncState state, RegisterKey key) {
  if (key.register != 'order') return null;
  switch (key.entity) {
    case ['fo']:
      return 'Favorite folder order'.tl;
    case ['io', String folder]:
      final name = folderName(
        state.branches(RegisterKey(['f', folder], 'folder')),
      );
      return name == null || name.isEmpty
          ? 'Favorite item order'.tl
          : 'Favorite item order in @folder'.tlParams({'folder': name});
    default:
      return null;
  }
}

class _OrderPreview {
  _OrderPreview(this.state);

  final SyncState state;
  late final _aliases = AliasResolution(state.aliases);
  late final _registers = state.aliases.isEmpty
      ? state.registers
      : resolvedRegisters(state);

  String? _workTitle(String folder, String entry) {
    final item = parseFavoriteItemOrderKey(entry);
    if (item == null) return null;
    final (source, work) = item;
    final entity = favoriteEntity(folder, source, work);
    final target = _aliases.active[canonicalize(entity)] ?? entity;
    final shown = display(
      _registers[RegisterKey(target, 'item')] ?? const [],
    ).shown;
    final name = shown?.fields['name'];
    return name is String ? name : null;
  }

  String describe(RegisterKey key, Version version) {
    if (version.deleted || key.register != 'order') return _fieldsText(version);
    final String? Function(String) nameOf;
    final String unknown;
    switch (key.entity) {
      case ['fo']:
        nameOf = (id) =>
            folderName(state.branches(RegisterKey(['f', id], 'folder')));
        unknown = 'Unknown folder'.tl;
      case ['io', String folder]:
        nameOf = (entry) => _workTitle(folder, entry);
        unknown = 'Unknown work'.tl;
      default:
        return _fieldsText(version);
    }

    final order = version.fields['order'];
    if (order is! List || order.isEmpty) return 'Empty order'.tl;
    final lines = <String>[];
    for (final (index, entry) in order.indexed) {
      final name = entry is String ? nameOf(entry) : null;
      final label = name == null || name.trim().isEmpty ? unknown : name;
      lines.add('${index + 1}. $label');
    }
    return lines.join('\n');
  }
}

/// 同步冲突: each lost branch can be restored as a new version.
class ConflictsPage extends StatefulWidget {
  const ConflictsPage({super.key});

  @override
  State<ConflictsPage> createState() => _ConflictsPageState();
}

class _ConflictsPageState extends State<ConflictsPage> with _FollowsSync {
  @override
  Widget build(BuildContext context) {
    var c = SyncController();
    var store = c.store;
    var list = store == null ? const <SyncConflict>[] : conflicts(store);
    final state = store?.load() ?? SyncState.empty;
    final preview = _OrderPreview(state);
    final retained = retainedFavoriteFolders(state);
    return SubPage(
      title: 'Sync conflicts'.tl,
      body: list.isEmpty && retained.isEmpty
          ? AppEmptyView(text: 'No sync conflicts'.tl)
          : ListView(
              children: [
                for (final name in retained.values)
                  ListTile(
                    title: Text(name),
                    subtitle: Text(
                      'This folder was kept because it still has items edited on another device.'
                          .tl,
                    ),
                  ),
                ...list.map((x) {
                  final orderTitle = _orderingTitle(state, x.key);
                  return ExpansionTile(
                    title: Text(orderTitle ?? titleOf(state, x.key.entity)),
                    subtitle: orderTitle == null ? Text(x.key.register) : null,
                    children: [
                      for (var v in [x.shown, ...x.others])
                        ListTile(
                          title: identical(v, x.shown)
                              ? Text(
                                  'Shown now'.tl,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                )
                              : Text(_when(v.hlc)),
                          subtitle: Builder(
                            builder: (_) => Text(preview.describe(x.key, v)),
                          ),
                          trailing: TextButton(
                            onPressed: c.running ? null : () {
                              resolveConflict(store!, x.key, v);
                              c.changed();
                              setState(() {});
                              context.showMessage(
                                message: 'Applied on the next sync'.tl,
                              );
                            },
                            child: Text('Keep this'.tl),
                          ),
                        ),
                    ],
                  );
                }),
              ],
            ),
    );
  }
}

/// 本机无法保存 (spec §9.7).
class UnrepresentablePage extends StatefulWidget {
  const UnrepresentablePage({super.key});

  @override
  State<UnrepresentablePage> createState() => _UnrepresentablePageState();
}

class _UnrepresentablePageState extends State<UnrepresentablePage>
    with _FollowsSync {
  @override
  Widget build(BuildContext context) {
    var store = SyncController().store;
    var keys = store?.unrepresentable().toList() ?? const <String>[];
    var state = store?.load();
    return SubPage(
      title: 'Cannot be stored on this device'.tl,
      body: keys.isEmpty
          ? AppEmptyView(text: 'Nothing here'.tl)
          : ListView(
              children: [
                ListTile(
                  leading: const Icon(PhosphorIconsRegular.info),
                  title: Text(
                    'These records are complete in sync and on your other devices. This device cannot keep them, for example because another source uses the same ID, or the source is not installed here.'
                        .tl,
                  ),
                ),
                for (var ek in keys)
                  ListTile(title: Text(titleOf(state!, entityOf(ek)))),
              ],
            ),
    );
  }
}

/// 同步存档 and its retention.
class ArchivePage extends StatefulWidget {
  const ArchivePage({super.key});

  @override
  State<ArchivePage> createState() => _ArchivePageState();
}

class _ArchivePageState extends State<ArchivePage> with _FollowsSync {
  static const _days = [30, 90, 180, 365, 3650];

  @override
  Widget build(BuildContext context) {
    var c = SyncController();
    var store = c.store;
    var entries = store?.archiveEntries() ?? const <ArchiveEntry>[];
    var state = store?.load() ?? SyncState.empty;
    final preview = _OrderPreview(state);
    return SubPage(
      title: 'Sync archive'.tl,
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(PhosphorIconsRegular.timer),
            title: Text('Keep resolved entries'.tl),
            trailing: Text('@n days'.tlParams({'n': c.archiveDays})),
            onTap: () async {
              var i = await showSelectDialog(
                title: 'Keep resolved entries'.tl,
                options: [
                  for (var d in _days) '@n days'.tlParams({'n': d}),
                ],
                initialIndex: _days.indexOf(c.archiveDays),
              );
              if (i != null) {
                c.archiveDays = _days[i];
                setState(() {});
              }
            },
          ),
          ListTile(
            title: Text(
              'Kept on this device only; not found again on other devices'.tl,
            ),
            dense: true,
          ),
          if (entries.isEmpty)
            AppEmptyView(text: 'The archive is empty'.tl)
          else
            for (var e in entries)
              ListTile(
                title: Text(
                  _orderingTitle(state, e.key) ?? titleOf(state, e.key.entity),
                ),
                subtitle: Builder(
                  builder: (_) => Text(
                    '${_archiveReason(e.reason)} · '
                    '${DateTime.fromMillisecondsSinceEpoch(e.archivedAt).toString().split('.')[0]}\n'
                    '${preview.describe(e.key, e.version)}',
                  ),
                ),
                isThreeLine: true,
              ),
        ],
      ),
    );
  }
}

String _archiveReason(String r) => switch (r) {
  'resolved conflict' => 'Lost in a resolved conflict'.tl,
  'confirmed deletion' => 'Deleted after confirmation'.tl,
  'baseline of a deleted record' => 'Deleted on another device'.tl,
  _ => r,
};
