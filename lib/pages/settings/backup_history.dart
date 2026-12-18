part of 'settings_page.dart';

Future<void> showBackupHistory(BuildContext context) async {
  final selected = await showDialog<BackupChoice>(
    context: context,
    builder: (_) => const _BackupHistoryDialog(),
  );
  if (!context.mounted || selected == null) return;
  showConfirmDialog(
    context: context,
    title: 'Restore Full Backup'.tl,
    content:
        '${selected.file.name}\n\n${'Replace the data on this device with this full backup?'.tl}',
    btnColor: context.colorScheme.error,
    confirmText: 'Restore Full Backup',
    onConfirm: () async {
      final result = await DataSync().downloadData(
        allowOlder: true,
        selected: selected,
      );
      if (context.mounted) {
        context.showMessage(
          message:
              result.errorMessage ??
              (result.data
                  ? 'Done'.tl
                  : 'No backup operation was completed'.tl),
        );
      }
    },
  );
}

class _BackupHistoryDialog extends StatefulWidget {
  const _BackupHistoryDialog();

  @override
  State<_BackupHistoryDialog> createState() => _BackupHistoryDialogState();
}

class _BackupHistoryDialogState extends State<_BackupHistoryDialog> {
  late Future<List<BackupChoice>> listing = DataSync().listBackups();
  bool deleting = false;

  void reload() => setState(() => listing = DataSync().listBackups());

  void confirmDelete(BackupChoice entry) {
    showConfirmDialog(
      context: context,
      title: 'Delete'.tl,
      confirmText: 'Delete',
      content: '${entry.file.name}\n\n${'Delete this backup from WebDAV?'.tl}',
      btnColor: context.colorScheme.error,
      onConfirm: () async {
        if (!mounted || deleting) return;
        setState(() => deleting = true);
        try {
          await DataSync().deleteBackup(entry);
          if (mounted) reload();
        } catch (error) {
          if (mounted) context.showMessage(message: error.toString());
        } finally {
          if (mounted) setState(() => deleting = false);
        }
      },
    );
  }

  Widget row(BackupChoice entry) {
    final details = [
      if (entry.file.modified case final time?)
        formatSyncTime(context, time.toLocal()),
      if (entry.file.size case final size?) bytesToReadableString(size),
    ];
    return ListTile(
      leading: const Icon(PhosphorIconsRegular.clockCounterClockwise),
      title: Text(entry.file.name),
      subtitle: details.isEmpty ? null : Text(details.join(' · ')),
      trailing: IconButton(
        tooltip: 'Delete'.tl,
        color: context.colorScheme.error,
        icon: const Icon(PhosphorIconsRegular.trash),
        onPressed: deleting ? null : () => confirmDelete(entry),
      ),
      onTap: deleting ? null : () => Navigator.pop(context, entry),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<BackupChoice>>(
      future: listing,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState != ConnectionState.done;
        final entries = snapshot.data ?? const <BackupChoice>[];
        return ContentDialog(
          title: 'Backup history'.tl,
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 400),
            child: SingleChildScrollView(
              child: loading || snapshot.hasError || entries.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        loading
                            ? 'Loading backup history…'.tl
                            : snapshot.error?.toString() ??
                                  'No backups found'.tl,
                      ),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: entries.map(row).toList(),
                    ),
            ),
          ),
          actions: [
            if (!loading && snapshot.hasError)
              TextButton(onPressed: reload, child: Text('Retry'.tl)),
            TextButton(
              onPressed: deleting ? null : () => Navigator.pop(context),
              child: Text('Cancel'.tl),
            ),
          ],
        );
      },
    );
  }
}
