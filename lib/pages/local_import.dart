import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/utils/import_comic.dart';
import 'package:venera/utils/import_video.dart';
import 'package:venera/utils/translations.dart';

enum LocalImportMethod {
  comic(
    'Single Comic',
    'Select a directory which contains the comic files.',
    PhosphorIconsRegular.folder,
    section: 'Comics',
  ),
  comics(
    'Multiple Comics',
    'Select a directory which contains the comic directories.',
    PhosphorIconsRegular.folders,
  ),
  archive(
    'An archive file',
    'Select an archive file (cbz, zip, 7z, cb7)',
    PhosphorIconsRegular.fileZip,
  ),
  archives(
    'Multiple archive files',
    'Select a directory which contains multiple archive files.',
    PhosphorIconsRegular.package,
  ),
  videoFiles(
    'Video files',
    'Select video files. Subtitles and a cover picked with them are matched by name.',
    PhosphorIconsRegular.fileVideo,
    section: 'Video',
  ),
  videoFolder(
    'Video folder',
    'Select a folder of videos. Each video is an episode, in the order of the file names.',
    PhosphorIconsRegular.filmStrip,
  ),
  ehViewer(
    'EhViewer downloads',
    'Select an EhViewer database and a download folder.',
    PhosphorIconsRegular.hardDrives,
    section: 'Other imports',
  ),
  restore(
    'Restore local downloads',
    'Scan the current local path and restore the local database.',
    PhosphorIconsRegular.arrowCounterClockwise,
  );

  const LocalImportMethod(
    this.label,
    this.description,
    this.icon, {
    this.section,
  });

  final String label;
  final String description;
  final IconData icon;
  final String? section;

  bool get supportsFavorites => this != ehViewer && this != restore;

  bool get supportsCopy =>
      !App.isIOS &&
      !App.isMacOS &&
      (this == comic || this == comics || this == ehViewer);

  Future<bool> run({
    required String? selectedFolder,
    required bool copyToLocalFolder,
    ImportComic Function({String? selectedFolder, required bool copyToLocal})
        comicImporter =
        ImportComic.new,
    ImportVideo Function({String? selectedFolder}) videoImporter =
        ImportVideo.new,
  }) {
    final folder = supportsFavorites ? selectedFolder : null;
    late final importer = comicImporter(
      selectedFolder: folder,
      copyToLocal: !supportsCopy || copyToLocalFolder,
    );
    late final video = videoImporter(selectedFolder: folder);
    return switch (this) {
      comic => importer.directory(true),
      comics => importer.directory(false),
      archive => importer.cbz(),
      archives => importer.multipleCbz(),
      ehViewer => importer.ehViewer(),
      restore => importer.localDownloads(),
      videoFiles => video.files(),
      videoFolder => video.folder(),
    };
  }
}

/// One menu for the local toolbar, the empty library and the home card.
class LocalImportButton extends StatelessWidget {
  const LocalImportButton({super.key, this.compact = false}) : _icon = false;
  const LocalImportButton.icon({super.key}) : _icon = true, compact = false;

  final bool compact;
  final bool _icon;

  @override
  Widget build(BuildContext context) {
    final entries = [
      for (final method in LocalImportMethod.values)
        MenuEntry(
          section: method.section?.tl,
          text: method.label.tl,
          icon: method.icon,
          onClick: () {
            if (!context.mounted) return;
            showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (_) => _ImportDialog(method),
            );
          },
        ),
    ];
    if (_icon) {
      return MenuButton(
        icon: PhosphorIconsRegular.fileArrowUp,
        tooltip: 'Import'.tl,
        entries: entries,
      );
    }
    return FilledButton.tonal(
      onPressed: () {
        final box = context.findRenderObject() as RenderBox;
        showMenuX(context, box.localToGlobal(Offset.zero), entries);
      },
      style: compact
          ? FilledButton.styleFrom(
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              visualDensity: VisualDensity.compact,
            )
          : null,
      child: Text('Import'.tl),
    );
  }
}

class _ImportDialog extends StatefulWidget {
  const _ImportDialog(this.method);

  final LocalImportMethod method;

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  late final folders = LocalFavoritesManager().folderNames;
  String? selectedFolder;
  bool copyToLocalFolder = true;
  bool loading = false;

  @override
  Widget build(BuildContext context) {
    final method = widget.method;
    return ContentDialog(
      dismissible: !loading,
      title: method.label.tl,
      content: AbsorbPointer(
        absorbing: loading,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              method.description.tl,
              style: ts.s14.copyWith(
                color: context.colorScheme.onSurfaceVariant,
              ),
            ).paddingHorizontal(AppSpacing.xl),
            if (method.supportsFavorites)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  children: [
                    Text('Add to favorites'.tl),
                    Select(
                      current: selectedFolder ?? 'None'.tl,
                      values: ['None'.tl, ...folders],
                      minWidth: 112,
                      onTap: (index) {
                        if (!mounted) return;
                        setState(() {
                          selectedFolder = index == 0
                              ? null
                              : folders[index - 1];
                        });
                      },
                    ),
                  ],
                ),
              ),
            if (method.supportsCopy)
              CheckboxListTile(
                title: Text('Copy to app local path'.tl),
                value: copyToLocalFolder,
                onChanged: (value) =>
                    setState(() => copyToLocalFolder = value!),
              ).paddingHorizontal(8),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          icon: const Icon(PhosphorIconsRegular.question, size: 18),
          label: Text('help'.tl),
          onPressed: () => launchUrlString(
            'https://github.com/gallhall/venera-v/blob/master/doc/import_comic.md',
          ),
        ),
        FilledButton(
          onPressed: loading ? null : selectAndImport,
          child: LoadingButtonChild(
            isLoading: loading,
            color: context.colorScheme.onPrimary,
            child: Text(
              method == LocalImportMethod.restore ? 'Start'.tl : 'Select'.tl,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> selectAndImport() async {
    setState(() => loading = true);
    try {
      final success = await widget.method.run(
        selectedFolder: selectedFolder,
        copyToLocalFolder: copyToLocalFolder,
      );
      if (mounted && success) context.pop();
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }
}
