import 'dart:typed_data';

import '../comic_type.dart';
import '../log.dart';

/// Share metadata and replacement bytes across history and saved cover tiles.
/// A replacement must not depend on the first tile remaining mounted.
abstract final class CoverRecovery {
  static final _pending =
      <(int, String, String), Future<(String, Uint8List)?>>{};

  static Future<(String, Uint8List)?> refresh(
    ComicType type,
    String id,
    String expired,
    Future<Uint8List> Function(String) download,
  ) {
    final key = (type.value, id, expired);
    return _pending.putIfAbsent(
      key,
      () => _load(type, id, expired, download).whenComplete(() {
        _pending.remove(key);
      }),
    );
  }

  static Future<(String, Uint8List)?> _load(
    ComicType type,
    String id,
    String expired,
    Future<Uint8List> Function(String) download,
  ) async {
    try {
      final load = type.comicSource?.loadComicInfo;
      if (load == null) return null;
      final details = await load(id);
      if (details.error) return null;
      final url = details.data.cover.trim();
      if (url == expired || !url.contains('/')) return null;
      final bytes = await download(url);
      if (bytes.isNotEmpty) return (url, bytes);
    } catch (e, s) {
      Log.error('Cover recovery', e, s);
    }
    return null;
  }
}
