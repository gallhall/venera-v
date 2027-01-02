import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/pages/comic_details_page/comic_page.dart';
import 'package:venera/pages/downloading_page.dart';
import 'package:venera/pages/favorites/favorites_page.dart';
import 'package:venera/pages/local_import.dart';
import 'package:venera/pages/video/video_export.dart';
import 'package:venera/pages/open_local_comic.dart';
import 'package:venera/utils/cbz.dart';
import 'package:venera/utils/epub.dart';
import 'package:venera/utils/io.dart';
import 'package:venera/utils/pdf.dart';
import 'package:venera/utils/translations.dart';
import 'package:zip_flutter/zip_flutter.dart';
import 'package:url_launcher/url_launcher_string.dart';

class LocalSelection {
  LocalSelection(Iterable<LocalComic> items) {
    for (final item in items) {
      (item.isVideo ? videos : comics).add(item);
    }
  }

  final videos = <LocalComic>[];
  final comics = <LocalComic>[];

  String get title => mediaSelectionTitle(comics.length, videos.length);
}

String _deletePartsTitle(LocalComic comic) =>
    (comic.isVideo ? 'Delete episodes' : 'Delete Chapters').tl;

class LocalComicsPage extends StatefulWidget {
  const LocalComicsPage({super.key});

  @override
  State<LocalComicsPage> createState() => _LocalComicsPageState();
}

class _LocalComicsPageState extends State<LocalComicsPage> {
  late List<LocalComic> comics;

  late LocalSortType sortType;

  String keyword = "";

  bool searchMode = false;

  final _selection = AppSelection<LocalComic>();
  bool multiSelectMode = false;

  Map<LocalComic, bool> selectedComics = {};

  void update() {
    if (keyword.isEmpty) {
      setState(() {
        comics = LocalManager().getComics(sortType);
      });
    } else {
      setState(() {
        comics = LocalManager().search(keyword);
      });
    }
  }

  @override
  void initState() {
    var sort = appdata.implicitData["local_sort"] ?? "name";
    sortType = LocalSortType.fromString(sort);
    comics = LocalManager().getComics(sortType);
    LocalManager().addListener(update);
    super.initState();
  }

  @override
  void dispose() {
    LocalManager().removeListener(update);
    super.dispose();
  }

  void sort() async {
    final value = await showOptionsSheet<LocalSortType>(
      context,
      title: "Sort".tl,
      selected: sortType,
      options: {
        LocalSortType.name: "Name".tl,
        LocalSortType.timeAsc: "Date".tl,
        LocalSortType.timeDesc: "Date Desc".tl,
      },
    );
    if (!mounted || value == null) {
      return;
    }
    sortType = value;
    appdata.implicitData["local_sort"] = sortType.value;
    appdata.writeImplicitData();
    update();
  }

  Widget buildMultiSelectMenu(LocalSelection selection) {
    return MenuButton(
      entries: [
        if (selectedComics.isNotEmpty)
          MenuEntry(
            icon: PhosphorIconsRegular.bookmarkSimple,
            text: "Add to favorites".tl,
            onClick: () {
              addFavorite(selectedComics.keys.toList());
            },
          ),
        if (selectedComics.length == 1 && !App.isAndroid && !App.isIOS)
          MenuEntry(
            icon: PhosphorIconsRegular.folderOpen,
            text: "Open Folder".tl,
            onClick: () {
              openComicFolder(selectedComics.keys.first);
            },
          ),
        if (selectedComics.length == 1)
          MenuEntry(
            icon: PhosphorIconsRegular.bookOpenText,
            text: "View Detail".tl,
            onClick: () {
              context.to(
                () => ComicPage(
                  id: selectedComics.keys.first.id,
                  sourceKey: selectedComics.keys.first.sourceKey,
                ),
              );
            },
          ),
        if (selectedComics.isNotEmpty) ...exportActions(selection),
        MenuEntry(
          icon: PhosphorIconsRegular.selectionAll,
          text: "Select All".tl,
          onClick: selectAll,
        ),
        MenuEntry(
          icon: PhosphorIconsRegular.selectionSlash,
          text: "Deselect".tl,
          onClick: deSelect,
        ),
        MenuEntry(
          icon: PhosphorIconsRegular.flipHorizontal,
          text: "Invert Selection".tl,
          onClick: invertSelection,
        ),
        if (selectedComics.isNotEmpty)
          MenuEntry.delete(
            context,
            requiresConfirmation: true,
            onClick: () {
              deleteComics(selectedComics.keys.toList()).then((value) {
                if (value && mounted) {
                  setState(() {
                    multiSelectMode = false;
                    selectedComics.clear();
                  });
                }
              });
            },
          ),
      ],
    );
  }

  void selectAll() =>
      setState(() => selectedComics = AppSelection.all<LocalComic>(comics));

  void deSelect() {
    setState(() {
      selectedComics.clear();
    });
  }

  void invertSelection() => setState(
    () => selectedComics = AppSelection.inverse<LocalComic>(
      comics,
      selectedComics,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final selection = LocalSelection(selectedComics.keys);
    List<Widget> selectActions = [
      const LocalImportButton.icon(),
      buildMultiSelectMenu(selection),
    ];

    List<Widget> normalActions = [
      Tooltip(
        message: "Search".tl,
        child: IconButton(
          icon: const Icon(PhosphorIconsRegular.magnifyingGlass),
          onPressed: () {
            setState(() {
              searchMode = true;
            });
          },
        ),
      ),
      Tooltip(
        message: "Sort".tl,
        child: IconButton(
          icon: const Icon(PhosphorIconsRegular.sortAscending),
          onPressed: sort,
        ),
      ),
      const LocalImportButton.icon(),
      IconButton(
        icon: const Icon(PhosphorIconsRegular.downloadSimple),
        tooltip: "Downloads".tl,
        onPressed: () => showSubPage(context, const DownloadingPage()),
      ),
    ];

    var body = Scaffold(
      body: AppContentWidth(
        child: SmoothCustomScrollView(
          slivers: [
            if (!searchMode)
              Theme(
                data: Theme.of(context).copyWith(
                  colorScheme: context.colorScheme.copyWith(
                    surface: multiSelectMode
                        ? context.colorScheme.surfaceContainer
                        : context.colorScheme.surface,
                  ),
                  iconButtonTheme: IconButtonThemeData(
                    style: IconButton.styleFrom(shape: const StadiumBorder()),
                  ),
                ),
                child: SliverAppbar(
                  leading: Tooltip(
                    message: multiSelectMode ? "Cancel".tl : "Back".tl,
                    child: IconButton(
                      onPressed: () {
                        if (multiSelectMode) {
                          setState(() {
                            multiSelectMode = false;
                            selectedComics.clear();
                          });
                        } else {
                          context.pop();
                        }
                      },
                      icon: multiSelectMode
                          ? const Icon(PhosphorIconsRegular.x)
                          : const Icon(PhosphorIconsRegular.arrowLeft),
                    ),
                  ),
                  title: multiSelectMode
                      ? Text(selection.title)
                      : Text("Local".tl),
                  actions: multiSelectMode ? selectActions : normalActions,
                ),
              )
            else if (searchMode)
              Theme(
                data: Theme.of(context).copyWith(
                  colorScheme: context.colorScheme.copyWith(
                    surface: multiSelectMode
                        ? context.colorScheme.surfaceContainer
                        : context.colorScheme.surface,
                  ),
                  iconButtonTheme: IconButtonThemeData(
                    style: IconButton.styleFrom(shape: const StadiumBorder()),
                  ),
                ),
                child: SliverAppbar(
                  leading: Tooltip(
                    message: multiSelectMode ? "Cancel".tl : "Cancel".tl,
                    child: IconButton(
                      icon: multiSelectMode
                          ? const Icon(PhosphorIconsRegular.x)
                          : const Icon(PhosphorIconsRegular.x),
                      onPressed: () {
                        if (multiSelectMode) {
                          setState(() {
                            multiSelectMode = false;
                            selectedComics.clear();
                          });
                        } else {
                          setState(() {
                            searchMode = false;
                            keyword = "";
                            update();
                          });
                        }
                      },
                    ),
                  ),
                  title: multiSelectMode
                      ? Text(selection.title)
                      : Align(
                          alignment: Alignment.centerLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1200),
                            child: TextField(
                              autofocus: true,
                              decoration: appSearchDecoration(
                                context,
                                dense: true,
                              ),
                              onChanged: (v) {
                                keyword = v;
                                update();
                              },
                            ),
                          ),
                        ),
                  actions: multiSelectMode
                      ? selectActions
                      : const [LocalImportButton.icon()],
                ),
              ),
            if (comics.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const AppIconBox(PhosphorIconsRegular.folder, size: 56),
                        const SizedBox(height: 16),
                        Text(
                          "No local comics".tl,
                          style: ts.s16.copyWith(
                            color: context.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 16),
                        const LocalImportButton(),
                      ],
                    ),
                  ),
                ),
              )
            else
              SliverGridComics(
                comics: comics,
                selections: selectedComics,
                onLongPressed: (c, heroID) {
                  setState(() {
                    multiSelectMode = _selection.toggle(
                      selectedComics,
                      comics,
                      c as LocalComic,
                      invertRange: multiSelectMode,
                    );
                  });
                },
                onTap: (c, heroID) {
                  if (multiSelectMode || AppSelection.modifier) {
                    setState(() {
                      multiSelectMode = _selection.toggle(
                        selectedComics,
                        comics,
                        c as LocalComic,
                      );
                    });
                  } else {
                    // prevent dirty data
                    var comic = LocalManager().find(
                      c.id,
                      ComicType.fromKey(c.sourceKey),
                    )!;
                    comic.read();
                  }
                },
                menuBuilder: (c) {
                  return [
                    if (!App.isAndroid && !App.isIOS)
                      MenuEntry(
                        icon: PhosphorIconsRegular.folderOpen,
                        text: "Open Folder".tl,
                        onClick: () {
                          openComicFolder(c as LocalComic);
                        },
                      ),
                    MenuEntry.delete(
                      context,
                      requiresConfirmation: true,
                      onClick: () {
                        deleteComics([c as LocalComic]).then((value) {
                          if (value && multiSelectMode) {
                            setState(() {
                              multiSelectMode = false;
                              selectedComics.clear();
                            });
                          }
                        });
                      },
                    ),
                    ...exportActions(LocalSelection([c as LocalComic])),
                  ];
                },
              ),
          ],
        ),
      ),
    );

    return AppSelectionScope(
      active: multiSelectMode,
      selectAll: selectAll,
      canPop: !multiSelectMode && !searchMode,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          return;
        }
        if (multiSelectMode) {
          setState(() {
            multiSelectMode = false;
            selectedComics.clear();
          });
        } else if (searchMode) {
          setState(() {
            searchMode = false;
            keyword = "";
            update();
          });
        }
      },
      child: body,
    );
  }

  Future<bool> deleteComics(List<LocalComic> comics) async {
    bool isDeleted = false;
    final partsTitle = comics.length == 1 && comics.first.hasChapters
        ? _deletePartsTitle(comics.first)
        : null;
    await showDialog(
      context: App.rootContext,
      builder: (context) {
        bool removeComicFile = true;
        bool removeFavoriteAndHistory = true;
        return StatefulBuilder(
          builder: (context, state) {
            return ContentDialog(
              destructive: true,
              icon: PhosphorIconsRegular.warning,
              title: "Delete".tl,
              content: Column(
                children: [
                  CheckboxListTile(
                    title: Text("Remove local favorite and history".tl),
                    value: removeFavoriteAndHistory,
                    onChanged: (v) {
                      state(() {
                        removeFavoriteAndHistory = !removeFavoriteAndHistory;
                      });
                    },
                  ),
                  CheckboxListTile(
                    title: Text("Also remove files on disk".tl),
                    value: removeComicFile,
                    onChanged: (v) {
                      state(() {
                        removeComicFile = !removeComicFile;
                      });
                    },
                  ),
                ],
              ),
              actions: [
                if (partsTitle != null)
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: context.colorScheme.error,
                    ),
                    child: Text(partsTitle),
                    onPressed: () {
                      context.pop();
                      showDeleteChaptersPopWindow(this.context, comics.first);
                    },
                  ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: context.colorScheme.error,
                    foregroundColor: context.colorScheme.onError,
                  ),
                  onPressed: () {
                    context.pop();
                    LocalManager().batchDeleteComics(
                      comics,
                      removeComicFile,
                      removeFavoriteAndHistory,
                    );
                    isDeleted = true;
                  },
                  child: Text("Delete".tl),
                ),
              ],
            );
          },
        );
      },
    );
    return isDeleted;
  }

  List<MenuEntry> exportActions(LocalSelection selection) {
    final videos = selection.videos;
    final comics = selection.comics;
    return [
      if (videos.isNotEmpty)
        MenuEntry(
          icon: PhosphorIconsRegular.filmStrip,
          text: "Export Video".tl,
          onClick: () {
            exportVideos(context, videos);
          },
        ),
      if (comics.isNotEmpty) ...comicExportActions(comics),
    ];
  }

  List<MenuEntry> comicExportActions(List<LocalComic> comics) {
    return [
      MenuEntry(
        icon: PhosphorIconsRegular.export,
        text: "Export as cbz".tl,
        onClick: () {
          exportComics(comics, CBZ.export, ".cbz");
        },
      ),
      MenuEntry(
        icon: PhosphorIconsRegular.filePdf,
        text: "Export as pdf".tl,
        onClick: () async {
          exportComics(comics, createPdfFromComicIsolate, ".pdf");
        },
      ),
      MenuEntry(
        icon: PhosphorIconsRegular.bookOpen,
        text: "Export as epub".tl,
        onClick: () async {
          exportComics(comics, createEpubWithLocalComic, ".epub");
        },
      ),
    ];
  }

  /// Export given comics to a file
  void exportComics(
    List<LocalComic> comics,
    ExportComicFunc export,
    String ext,
  ) async {
    var current = 0;
    var cacheDir = FilePath.join(App.cachePath, 'comics_export');
    var outFile = FilePath.join(App.cachePath, 'comics_export.zip');
    bool canceled = false;
    if (Directory(cacheDir).existsSync()) {
      Directory(cacheDir).deleteSync(recursive: true);
    }
    Directory(cacheDir).createSync();
    var loadingController = showLoadingDialog(
      context,
      allowCancel: true,
      message: "${"Exporting".tl} $current/${comics.length}",
      withProgress: comics.length > 1,
      onCancel: () {
        canceled = true;
      },
    );
    try {
      var fileName = "";
      // For each comic, export it to a file
      for (var comic in comics) {
        fileName = FilePath.join(
          cacheDir,
          sanitizeFileName(comic.title, maxLength: 100) + ext,
        );
        await export(comic, fileName);
        current++;
        if (comics.length > 1) {
          loadingController.setMessage(
            "${"Exporting".tl} $current/${comics.length}",
          );
          loadingController.setProgress(current / comics.length);
        }
        if (canceled) {
          return;
        }
      }
      // For single comic, just save the file
      if (comics.length == 1) {
        await saveFile(file: File(fileName), filename: File(fileName).name);
        Directory(cacheDir).deleteSync(recursive: true);
        loadingController.close();
        return;
      }
      // For multiple comics, compress the folder
      loadingController.setProgress(null);
      loadingController.setMessage("Compressing".tl);
      await ZipFile.compressFolderAsync(cacheDir, outFile);
      if (canceled) {
        File(outFile).deleteIgnoreError();
        return;
      }
    } catch (e, s) {
      Log.error("Export Comics", e, s);
      context.showMessage(message: e.toString());
      loadingController.close();
      return;
    } finally {
      Directory(cacheDir).deleteIgnoreError(recursive: true);
    }
    await saveFile(file: File(outFile), filename: "comics_export.zip");
    loadingController.close();
    File(outFile).deleteIgnoreError();
  }
}

typedef ExportComicFunc =
    Future<File> Function(LocalComic comic, String outFilePath);

/// Opens the folder containing the comic in the system file explorer
Future<void> openComicFolder(LocalComic comic) async {
  if (App.isAndroid || App.isIOS) {
    return;
  }
  try {
    final folderPath = comic.baseDir;

    if (App.isWindows) {
      await Process.run('explorer', [folderPath]);
    } else if (App.isMacOS) {
      await Process.run('open', [folderPath]);
    } else if (App.isLinux) {
      // Try different file managers commonly found on Linux
      try {
        await Process.run('xdg-open', [folderPath]);
      } catch (e) {
        // Fallback to other common file managers
        try {
          await Process.run('nautilus', [folderPath]);
        } catch (e) {
          try {
            await Process.run('dolphin', [folderPath]);
          } catch (e) {
            try {
              await Process.run('thunar', [folderPath]);
            } catch (e) {
              // Last resort: use the URL launcher with file:// protocol
              await launchUrlString('file://$folderPath');
            }
          }
        }
      }
    }
  } catch (e, s) {
    Log.error("Open Folder", "Failed to open comic folder: $e", s);
    // Show error message to user
    if (App.rootContext.mounted) {
      App.rootContext.showMessage(message: "Failed to open folder: $e");
    }
  }
}

void showDeleteChaptersPopWindow(BuildContext context, LocalComic comic) {
  var chapters = <String>[];

  showSubPage(
    context,
    SubPage(
      title: _deletePartsTitle(comic),
      body: StatefulBuilder(
        builder: (context, setState) {
          return Column(
            children: [
              Expanded(
                child: ListView.builder(
                  itemCount: comic.downloadedChapters.length,
                  itemBuilder: (context, index) {
                    var id = comic.downloadedChapters[index];
                    final chapter =
                        comic.chapters?[id] ??
                        (comic.isVideo ? 'Unknown episode' : 'Unknown Chapter')
                            .tl;
                    return CheckboxListTile(
                      title: Text(chapter),
                      value: chapters.contains(id),
                      onChanged: (v) {
                        setState(() {
                          if (v == true) {
                            chapters.add(id);
                          } else {
                            chapters.remove(id);
                          }
                        });
                      },
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(8.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: context.colorScheme.error,
                        foregroundColor: context.colorScheme.onError,
                      ),
                      onPressed: chapters.isEmpty
                          ? null
                          : () {
                              Future.delayed(
                                const Duration(milliseconds: 200),
                                () {
                                  LocalManager().deleteComicChapters(
                                    comic,
                                    chapters,
                                  );
                                },
                              );
                              App.rootContext.pop();
                            },
                      child: Text("Delete".tl),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
