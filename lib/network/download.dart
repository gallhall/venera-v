import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:venera/foundation/video/local_episode.dart';
import 'package:flutter/widgets.dart' show ChangeNotifier;
import 'package:flutter_saf/flutter_saf.dart';
import 'package:path/path.dart' as p;
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/bangumi/bangumi_models.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/comic_type.dart';
import 'package:venera/foundation/consts.dart';
import 'package:venera/foundation/local.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/foundation/torrent/torrent_downloader.dart';
import 'package:venera/foundation/video/download_identity.dart';
import 'package:venera/utils/translations.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/network/cache.dart';
import 'package:venera/network/dash_manifest.dart';
import 'package:venera/network/hls_ad_filter.dart';
import 'package:venera/network/hls_playlist.dart';
import 'package:venera/network/images.dart';
import 'package:venera/network/file_transfer.dart';
import 'package:venera/network/mp4_merge.dart';
import 'package:venera/network/video_quality.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/file_type.dart';
import 'package:venera/utils/io.dart';
import 'package:zip_flutter/zip_flutter.dart';

import 'file_downloader.dart';
import 'package:venera/network/download_queue.dart';

part 'video_download.dart';

abstract class DownloadTask with ChangeNotifier {
  /// 0-1
  double get progress;

  bool get isError;

  bool get isPaused;

  /// bytes per second
  int get speed;

  void cancel();

  void pause();

  void resume();

  String get title;

  String? get cover;

  String get message;

  /// root path for the comic. If null, the task is not scheduled.
  String? path;

  /// The local library moved from [from] to [to], with what this task has
  /// downloaded: it goes on there. The task is paused meanwhile.
  void relocate(String from, String to) {
    var old = path;
    if (old != null) {
      path = relocatedPath(old, from, to);
    }
  }

  /// [value], a path or a `file://` one, under [to] where it was under
  /// [from]; else as it is.
  static String relocatedPath(String value, String from, String to) {
    const scheme = 'file://';
    var prefix = value.startsWith(scheme) ? scheme : '';
    var path = value.substring(prefix.length);
    if (!p.equals(from, path) && !p.isWithin(from, path)) {
      return value;
    }
    return prefix + p.normalize(p.join(to, p.relative(path, from: from)));
  }

  /// convert current state to json, which can be used to restore the task
  Map<String, dynamic> toJson();

  LocalComic toLocalComic();

  String get id;

  ComicType get comicType;

  static DownloadTask? fromJson(Map<String, dynamic> json) {
    switch (json["type"]) {
      case "ImagesDownloadTask":
        return ImagesDownloadTask.fromJson(json);
      case "VideoDownloadTask":
        return VideoDownloadTask.fromJson(json);
      case "ArchiveDownloadTask":
        return ArchiveDownloadTask.fromJson(json);
      default:
        return null;
    }
  }

  @override
  bool operator ==(Object other) {
    return other is DownloadTask &&
        other.id == id &&
        other.comicType == comicType;
  }

  @override
  int get hashCode => Object.hash(id, comicType);
}

class ImagesDownloadTask extends DownloadTask with _TransferSpeedMixin {
  IosComicDownloadSession? _iosSession;
  Future<void>? _iosStopping;
  int _runId = 0;
  final ComicSource source;

  final String comicId;

  /// comic details. If null, the comic details will be fetched from the source.
  ComicDetails? comic;

  /// chapters to download. If null, all chapters will be downloaded.
  final List<String>? chapters;

  @override
  String get id => comicId;

  @override
  ComicType get comicType => ComicType(source.key.hashCode);

  String? comicTitle;

  ImagesDownloadTask({
    required this.source,
    required this.comicId,
    this.comic,
    this.chapters,
    this.comicTitle,
  });

  @override
  void cancel() async {
    _isRunning = false;
    final nativeStop = _iosStopping = _iosSession?.stop(remove: true);
    DownloadQueue().remove(this);
    if (_iosSession != null) {
      await nativeStop;
    }
    var local = LocalManager().find(id, comicType);
    if (path != null) {
      if (local == null) {
        Future.sync(() async {
          var tasks = this.tasks.values.toList();
          for (var i = 0; i < tasks.length; i++) {
            if (!tasks[i].isComplete) {
              tasks[i].cancel();
              await tasks[i].wait();
            }
          }
          try {
            await Directory(path!).delete(recursive: true);
          }
          catch(e) {
            Log.error("Download", "Failed to delete directory: $e");
          }
        });
      } else if (chapters != null) {
        for (var c in chapters!) {
          var dir = Directory(FilePath.join(path!, c));
          if (dir.existsSync()) {
            dir.deleteSync(recursive: true);
          }
        }
      }
    }
  }

  @override
  String? get cover => _cover ?? comic?.cover;

  @override
  void relocate(String from, String to) {
    super.relocate(from, to);
    var cover = _cover;
    if (cover != null) {
      _cover = DownloadTask.relocatedPath(cover, from, to);
    }
  }

  @override
  String get message => _message;

  @override
  void pause() {
    if (isPaused) {
      return;
    }
    _isRunning = false;
    _message = "Paused";
    if (_iosSession != null) {
      unawaited(_iosStopping = _iosSession!.stop());
    }
    _currentSpeed = 0;
    var shouldMove = <int>[];
    for (var entry in tasks.entries) {
      if (!entry.value.isComplete) {
        entry.value.cancel();
        shouldMove.add(entry.key);
      }
    }
    for (var i in shouldMove) {
      tasks.remove(i);
    }
    stopRecorder();
    notifyListeners();
  }

  @override
  double get progress => _totalCount == 0 ? 0 : _downloadedCount / _totalCount;

  bool _isRunning = false;

  bool _isError = false;

  String _message = "Fetching comic info...";

  String? _cover;

  /// All images to download, key is chapter name
  Map<String, List<String>>? _images;

  /// Downloaded image count
  int _downloadedCount = 0;

  /// Total image count
  int _totalCount = 0;

  /// Current downloading image index
  int _index = 0;

  /// Current downloading chapter, index of [_images]
  int _chapter = 0;

  var tasks = <int, _ImageDownloadWrapper>{};

  int get _maxConcurrentTasks =>
      (appdata.settings["downloadThreads"] as num).toInt();

  void _scheduleTasks() {
    var images = _images![_images!.keys.elementAt(_chapter)]!;
    var downloading = 0;
    for (var i = _index; i < images.length; i++) {
      if (downloading >= _maxConcurrentTasks) {
        return;
      }
      if (tasks[i] != null) {
        if (!tasks[i]!.isComplete) {
          downloading++;
        }
        if (tasks[i]!.error == null) {
          continue;
        }
      }
      Directory saveTo;
      if (comic!.chapters != null) {
        saveTo = Directory(FilePath.join(
          path!,
          LocalManager.getChapterDirectoryName(
            _images!.keys.elementAt(_chapter),
          ),
        ));
        if (!saveTo.existsSync()) {
          saveTo.createSync(recursive: true);
        }
      } else {
        saveTo = Directory(path!);
      }
      var task = _ImageDownloadWrapper(
        this,
        _images!.keys.elementAt(_chapter),
        images[i],
        saveTo,
        i,
      );
      tasks[i] = task;
      task.wait().then((task) {
        if (task.isComplete) {
          _scheduleTasks();
        }
      });
      downloading++;
    }
  }

  @override
  void resume() async {
    if (_isRunning) return;
    _isError = false;
    _message = "Resuming...";
    _isRunning = true;
    final run = ++_runId;
    bool isCurrent() => _isRunning && run == _runId;
    notifyListeners();
    runRecorder();
    if (BackgroundTransfers.instance.supported) {
      await _iosStopping;
      if (!isCurrent()) {
        return;
      }
    }

    if (comic == null) {
      _message = "Fetching comic info...";
      notifyListeners();
      var res = await _runWithRetry(() async {
        var r = await source.loadComicInfo!(comicId);
        if (r.error) {
          throw r.errorMessage!;
        } else {
          return r.data;
        }
      });
      if (!isCurrent()) {
        return;
      }
      if (res.error) {
        _setError("Error: ${res.errorMessage}");
        return;
      } else {
        comic = res.data;
      }
    }

    if (path == null) {
      try {
        var dir = await LocalManager().findValidDirectory(
          comicId,
          comicType,
          comic!.title,
        );
        if (!(await dir.exists())) {
          await dir.create();
        }
        path = dir.path;
      } catch (e, s) {
        Log.error("Download", e.toString(), s);
        _setError("Error: $e");
        return;
      }
    }

    await DownloadQueue().save();

    if (!isCurrent()) {
      return;
    }
    if (BackgroundTransfers.instance.supported) {
      _iosSession = IosComicDownloadSession(path!, onData: onData);
    }
    if (_cover == null) {
      _message = "Downloading cover...";
      notifyListeners();
      var res = await _runWithRetry(() async {
        Uint8List? data;
        final coverStream = _iosSession == null
            ? ImageDownloader.loadThumbnail(comic!.cover, source.key)
            : ImageDownloader.loadDownloadThumbnail(comic!.cover, source.key, _iosSession!);
        await for (var progress in coverStream) {
          if (progress.imageBytes != null) {
            data = progress.imageBytes;
          }
        }
        if (data == null) {
          throw "Failed to download cover";
        }
        if (!isCurrent()) {
          throw StateError('Comic download paused');
        }
        var fileType = detectFileType(data);
        var file = File(FilePath.join(path!, "cover${fileType.ext}"));
        file.writeAsBytesSync(data);
        return "file://${file.path}";
      });
      if (!isCurrent()) {
        return;
      }
      if (res.error) {
        Log.error("Download", res.errorMessage!);
        _setError("Error: ${res.errorMessage}");
        return;
      } else {
        _cover = res.data;
        notifyListeners();
      }
      await DownloadQueue().save();
    }

    if (!isCurrent()) {
      return;
    }

    final available = comic!.chapters?.allChapters;
    final requested = chapters?.toSet();
    final targets = available == null
        ? ['']
        : available.keys.where((id) => requested == null || requested.contains(id)).toList();
    if (targets.isEmpty || (available != null && requested != null && requested.length != targets.length)) {
      _setError('Error: Missing chapters');
      return;
    }
    // Older checkpoints can contain only the first few image lists. Keep
    // completed lists, but never enter the download loop until all are ready.
    final lists = _images ??= {};
    for (final (index, id) in targets.indexed) {
      if (lists[id]?.isNotEmpty == true) continue;
      if (!isCurrent()) return;
      _message = available == null
          ? 'Fetching image list...'
          : 'Fetching image list ($index/${targets.length})...';
      notifyListeners();
      final result = await _runWithRetry(() async {
        if (!isCurrent()) throw StateError('Comic download paused');
        final response = await source.loadComicPages!(comicId, available == null ? null : id);
        if (response.error) throw response.errorMessage!;
        if (response.data.isEmpty) throw StateError('Empty image list');
        return response.data;
      });
      if (!isCurrent()) return;
      if (result.error) {
        _setError('Error: ${result.errorMessage}');
        return;
      }
      lists[id] = result.data;
    }
    _images = {for (final id in targets) id: lists[id]!};
    _totalCount = _images!.values.fold<int>(0, (sum, images) => sum + images.length);
    _message = '$_downloadedCount/$_totalCount';
    notifyListeners();
    await DownloadQueue().save();
    if (!isCurrent()) return;

    if (BackgroundTransfers.instance.supported) {
      final session = _iosSession!;
      try {
        await session.prepare(source, comicId, {
          for (final entry in _images!.entries.skip(_chapter)) entry.key: entry.value,
        });
      } catch (e) {
        if (isCurrent() && identical(_iosSession, session)) {
          _setError('Error: $e');
        }
        return;
      }
      if (!isCurrent() || !identical(_iosSession, session)) {
        return;
      }
    }

    while (_chapter < _images!.length) {
      var images = _images![_images!.keys.elementAt(_chapter)]!;
      tasks.clear();
      while (_index < images.length) {
        _scheduleTasks();
        var task = tasks[_index]!;
        await task.wait();
        if (!isCurrent()) {
          return;
        }
        if (task.error != null) {
          Log.error("Download", task.error.toString());
          _setError("Error: ${task.error}");
          return;
        }
        _index++;
        _downloadedCount++;
        _message = "$_downloadedCount/$_totalCount";
        await DownloadQueue().save();
        if (!isCurrent()) return;
      }
      _index = 0;
      _chapter++;
    }

    await _iosSession?.finish();
    if (!isCurrent()) {
      return;
    }
    DownloadQueue().complete(this);
    stopRecorder();
  }

  @override
  void onNextSecond(Timer t) {
    notifyListeners();
    super.onNextSecond(t);
  }

  void _setError(String message) {
    _isRunning = false;
    if (_iosSession != null) {
      unawaited(_iosStopping = _iosSession!.stop());
    }
    _isError = true;
    _message = message;
    notifyListeners();
    stopRecorder();
  }

  @override
  int get speed => currentSpeed;

  @override
  String get title => comic?.title ?? comicTitle ?? "Loading...";

  @override
  Map<String, dynamic> toJson() {
    return {
      "type": "ImagesDownloadTask",
      "source": source.key,
      "comicId": comicId,
      "comic": comic?.toJson(),
      "chapters": chapters,
      "path": path,
      "cover": _cover,
      "images": _images,
      "downloadedCount": _downloadedCount,
      "totalCount": _totalCount,
      "index": _index,
      "chapter": _chapter,
    };
  }

  static ImagesDownloadTask? fromJson(Map<String, dynamic> json) {
    if (json["type"] != "ImagesDownloadTask") {
      return null;
    }

    Map<String, List<String>>? images;
    if (json["images"] != null) {
      images = {};
      for (var entry in json["images"].entries) {
        images[entry.key] = List<String>.from(entry.value);
      }
    }

    return ImagesDownloadTask(
      source: ComicSource.find(json["source"])!,
      comicId: json["comicId"],
      comic:
          json["comic"] == null ? null : ComicDetails.fromJson(json["comic"]),
      chapters: ListOrNull.from(json["chapters"]),
    )
      ..path = json["path"]
      .._cover = json["cover"]
      .._images = images
      .._downloadedCount = json["downloadedCount"]
      .._totalCount = json["totalCount"]
      .._index = json["index"]
      .._chapter = json["chapter"];
  }

  @override
  bool get isError => _isError;

  @override
  bool get isPaused => !_isRunning;

  @override
  LocalComic toLocalComic() {
    return LocalComic(
      id: comic!.id,
      title: title,
      subtitle: comic!.subTitle ?? '',
      tags: comic!.tags.entries.expand((e) {
        return e.value.map((v) => "${e.key}:$v");
      }).toList(),
      directory: Directory(path!).name,
      chapters: comic!.chapters,
      cover: File(_cover!.split("file://").last).name,
      comicType: ComicType(source.key.hashCode),
      downloadedChapters: chapters ?? comic?.chapters?.ids.toList() ?? [],
      createdAt: DateTime.now(),
    );
  }

  @override
  bool operator ==(Object other) {
    if (other is ImagesDownloadTask) {
      return other.comicId == comicId && other.source.key == source.key;
    }
    return false;
  }

  @override
  int get hashCode => Object.hash(comicId, source.key);
}

Future<Res<T>> _runWithRetry<T>(Future<T> Function() task,
    {int retry = 3}) async {
  for (var i = 0; i < retry; i++) {
    try {
      return Res(await task());
    } catch (e) {
      if (i == retry - 1) {
        return Res.error(e.toString());
      }
      await Future.delayed(Duration(seconds: i + 1));
    }
  }
  throw UnimplementedError();
}

class _ImageDownloadWrapper {
  final ImagesDownloadTask task;
  final IosComicDownloadSession? _iosSession;

  final String chapter;

  final int index;

  final String image;

  final Directory saveTo;

  _ImageDownloadWrapper(
    this.task,
    this.chapter,
    this.image,
    this.saveTo,
    this.index,
  ) : _iosSession = task._iosSession {
    start();
  }

  bool isComplete = false;

  String? error;

  bool isCancelled = false;

  void cancel() {
    isCancelled = true;
    for (final completer in completers) {
      if (!completer.isCompleted) {
        completer.complete(this);
      }
    }
    completers.clear();
  }

  var completers = <Completer<_ImageDownloadWrapper>>[];

  var retry = 3;

  void start() async {
    int lastBytes = 0;
    try {
      await for (var p in ImageDownloader.loadComicImageUnwrapped(
          image, task.source.key, task.comicId, chapter, iosSession: _iosSession)) {
        if (isCancelled) {
          return;
        }
        if (_iosSession == null) {
          task.onData(p.currentBytes - lastBytes);
        }
        lastBytes = p.currentBytes;
        if (p.imageBytes != null) {
          var fileType = detectFileType(p.imageBytes!);
          var file = saveTo.joinFile("$index${fileType.ext}");
          if (_iosSession != null) {
            await _iosSession!.write(file, p.imageBytes!);
          } else {
            await file.writeAsBytes(p.imageBytes!);
          }
          if (isCancelled) {
            return;
          }
          isComplete = true;
          for (var c in completers) {
            c.complete(this);
          }
          completers.clear();
        }
      }
    } catch (e, s) {
      if (isCancelled) {
        return;
      }
      Log.error("Download", e.toString(), s);
      retry--;
      if (retry > 0) {
        start();
        return;
      }
      error = e.toString();
      for (var c in completers) {
        if (!c.isCompleted) {
          c.complete(this);
        }
      }
    }
  }

  Future<_ImageDownloadWrapper> wait() {
    if (isComplete || isCancelled) {
      return Future.value(this);
    }
    var c = Completer<_ImageDownloadWrapper>();
    completers.add(c);
    return c.future;
  }
}

abstract mixin class _TransferSpeedMixin {
  int _bytesSinceLastSecond = 0;

  int _currentSpeed = 0;

  int get currentSpeed => _currentSpeed;

  Timer? timer;

  void onData(int length) {
    if (timer == null) return;
    if (length < 0) {
      return;
    }
    _bytesSinceLastSecond += length;
  }

  /// Bytes received in each of the last seconds.
  final _lastSeconds = <int>[];

  void onNextSecond(Timer t) {
    // Average over a few seconds: a single second without data (e.g. while
    // a connection is set up) would otherwise show 0.
    _lastSeconds.add(_bytesSinceLastSecond);
    if (_lastSeconds.length > 5) _lastSeconds.removeAt(0);
    _currentSpeed =
        _lastSeconds.fold<int>(0, (a, b) => a + b) ~/ _lastSeconds.length;
    _bytesSinceLastSecond = 0;
  }

  void runRecorder() {
    if (timer != null) {
      timer!.cancel();
    }
    _bytesSinceLastSecond = 0;
    timer = Timer.periodic(const Duration(seconds: 1), onNextSecond);
  }

  void stopRecorder() {
    timer?.cancel();
    timer = null;
    _currentSpeed = 0;
    _bytesSinceLastSecond = 0;
    _lastSeconds.clear();
  }
}

class ArchiveDownloadTask extends DownloadTask {
  final String archiveUrl;

  final ComicDetails comic;

  late ComicSource source;

  /// Download comic by archive url
  ///
  /// ZIP archives are imported as a single local volume.
  ArchiveDownloadTask(this.archiveUrl, this.comic) {
    source = ComicSource.find(comic.sourceKey)!;
  }

  FileDownloader? _downloader;

  String _message = "Fetching comic info...";

  bool _isRunning = false;

  bool _isError = false;

  void _setError(String message) {
    _isRunning = false;
    _isError = true;
    _message = message;
    notifyListeners();
    Log.error("Download", message);
  }

  late final String _archivePath = FilePath.join(App.dataPath,
      'archive_${transferIdentity([comic.sourceKey, comic.id, archiveUrl])}.zip');
  int _generation = 0;
  Future<void> _pending = Future.value();
  bool _cancelled = false;

  @override
  void cancel() async {
    if (_cancelled) return;
    _cancelled = true;
    _isRunning = false;
    _generation++;
    try {
      await _downloader?.stop();
      await _pending;
      await BackgroundTransfers.instance.remove(_archivePath);
      await File(_archivePath).deleteIgnoreError();
      await File('$_archivePath.download').deleteIgnoreError();
    } catch (e, stack) {
      Log.error('Download', 'Failed to clean up archive: $e', stack);
    } finally {
      // A restored task's old path may point into an existing local library.
      DownloadQueue().remove(this);
    }
  }

  @override
  ComicType get comicType => ComicType(source.key.hashCode);

  @override
  String? get cover => comic.cover;

  @override
  String get id => comic.id;

  @override
  bool get isError => _isError;

  @override
  bool get isPaused => !_isRunning;

  @override
  String get message => _message;

  int _currentBytes = 0;

  int _expectedBytes = 0;

  int _speed = 0;

  @override
  void pause() {
    _isRunning = false;
    _message = "Paused";
    _generation++;
    _downloader?.stop();
    notifyListeners();
  }

  @override
  double get progress =>
      _expectedBytes == 0 ? 0 : _currentBytes / _expectedBytes;

  @override
  void resume() {
    if (_isRunning || _cancelled) return;
    _isError = false;
    _isRunning = true;
    _message = "Downloading...";
    final generation = ++_generation;
    _pending = _pending.then((_) => _run(generation));
    notifyListeners();
  }

  Future<void> _run(int generation) async {
    if (generation != _generation) return;
    Directory? created;
    try {
      if (LocalManager().find(id, comicType) != null) {
        throw StateError('The comic is downloaded'.tl);
      }
      final downloader = _downloader = FileDownloader(archiveUrl, _archivePath);
      var finished = false;
      await for (final status in downloader.start()) {
        if (generation != _generation) return;
        _currentBytes = status.downloadedBytes;
        _expectedBytes = status.totalBytes;
        _message = "${bytesToReadableString(_currentBytes)}/${bytesToReadableString(_expectedBytes)}";
        _speed = status.bytesPerSecond;
        finished = status.isFinished;
        notifyListeners();
      }
      if (generation != _generation) return;
      if (!finished) throw StateError('Incomplete archive');
      if (LocalManager().find(id, comicType) != null) {
        throw StateError('The comic is downloaded'.tl);
      }
      // Allocate only after the download. Never extract into a restored path.
      created = await LocalManager().findValidDirectory(id, comicType, comic.title);
      if (generation != _generation) return;
      await _extractArchive(_archivePath, created.path);
      if (generation != _generation) return;
      if (LocalManager().find(id, comicType) != null) {
        throw StateError('The comic is downloaded'.tl);
      }
      path = created.path;
      DownloadQueue().complete(this);
      created = null;
      await File(_archivePath).deleteIgnoreError();
    } catch (e) {
      if (generation == _generation) _setError('Error: $e');
    } finally {
      _downloader = null;
      if (created != null && LocalManager().find(id, comicType) == null) {
        await created.deleteIgnoreError(recursive: true);
      }
    }
  }

  static Future<void> _extractArchive(String archive, String outDir) async {
    var out = Directory(outDir);
    if (out is AndroidDirectory) {
      // Saf directory can't be accessed by native code.
      final temp = await Directory(App.cachePath).createTemp('archive_');
      final cacheDir = temp.path;
      try {
        await Isolate.run(() {
          ZipFile.openAndExtract(archive, cacheDir);
        });
        await copyDirectoryIsolate(temp, out);
      } finally {
        await temp.deleteIgnoreError(recursive: true);
      }
    } else {
      await Isolate.run(() {
        ZipFile.openAndExtract(archive, outDir);
      });
    }
  }

  @override
  int get speed => _speed;

  @override
  String get title => comic.title;

  @override
  Map<String, dynamic> toJson() {
    return {
      "type": "ArchiveDownloadTask",
      "archiveUrl": archiveUrl,
      "comic": comic.toJson(),
      "path": path,
    };
  }

  static ArchiveDownloadTask? fromJson(Map<String, dynamic> json) {
    if (json["type"] != "ArchiveDownloadTask") {
      return null;
    }
    return ArchiveDownloadTask(
      json["archiveUrl"],
      ComicDetails.fromJson(json["comic"]),
    )..path = json["path"];
  }

  String _findCover() {
    var files = Directory(path!).listSync();
    for (var f in files) {
      if (f.name.startsWith('cover')) {
        return f.name;
      }
    }
    files.sort((a, b) {
      return a.name.compareTo(b.name);
    });
    return files.first.name;
  }

  @override
  LocalComic toLocalComic() {
    return LocalComic(
      id: comic.id,
      title: title,
      subtitle: comic.subTitle ?? '',
      tags: comic.tags.entries.expand((e) {
        return e.value.map((v) => "${e.key}:$v");
      }).toList(),
      directory: Directory(path!).name,
      chapters: null,
      cover: _findCover(),
      comicType: ComicType(source.key.hashCode),
      downloadedChapters: [],
      createdAt: DateTime.now(),
    );
  }
}
