import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

String _key(String url, String user) =>
    sha256.convert(utf8.encode(jsonEncode([url, user]))).toString();

String? webDavAccount(Object? config) {
  if (config case [String url, String user, String _]) {
    // A slash in a query value is part of the server configuration.
    final base = url.contains(RegExp(r'[?#]'))
        ? url
        : url.replaceFirst(RegExp(r'/+$'), '');
    return _key(base, user);
  }
  return null;
}

// Keep an existing SQLite database in place, including its WAL and SHM.
// Remember only the old slash count, never a path from preferences.
String sourceStorePath(
  String directory,
  List config,
  Map<String, dynamic> state,
) {
  final key = webDavAccount(config)!;
  final aliases = state['sourceStoreSlashes'];
  final count = aliases is Map ? aliases[key] : null;
  final url = config[0] as String;
  final base = url.replaceFirst(RegExp(r'/+$'), '');
  final id =
      count is int &&
          count > 0 &&
          count <= 8192 &&
          !url.contains(RegExp(r'[?#]'))
      ? _key(base + '/' * count, config[1] as String)
      : key;
  return '$directory/source-sync-$id.db';
}

/// Run before either sync service reads device-local state. Only migrate
/// records belonging to the configured server, directory and username.
bool migrateWebDavAccount(
  Object? config,
  Map<String, dynamic> state, {
  String? directory,
}) {
  final key = webDavAccount(config);
  if (key == null || config is! List) return false;
  final old = _key(config[0] as String, config[1] as String);
  var changed = false;
  final aliases = state['sourceStoreSlashes'];
  if (directory != null &&
      (aliases is! Map || !aliases.containsKey(key)) &&
      File('$directory/source-sync-$old.db').existsSync()) {
    final url = config[0] as String;
    state['sourceStoreSlashes'] = {
      if (aliases is Map) ...aliases,
      key: old == key
          ? 0
          : url.length - url.replaceFirst(RegExp(r'/+$'), '').length,
    };
    changed = true;
  }
  if (old == key) return changed;
  for (final name in [
    'pendingFullBackup',
    'automaticTwoWaySync',
    'webdavSourceSync',
  ]) {
    if (state[name] == old) {
      state[name] = key;
      changed = true;
    }
  }
  for (final name in [
    'lastFullBackupSuccess',
    'fullBackupFingerprint',
    'lastTwoWaySync',
  ]) {
    final record = state[name];
    final field = name == 'lastTwoWaySync' ? 'profile' : 'account';
    if (record is Map && record[field] == old) {
      state[name] = {...record, field: key};
      changed = true;
    }
  }
  final temps = state['pendingWebdavTempUploads'];
  if (temps is Map && temps[old] is List) {
    final merged = <String>{
      if (temps[key] case final List current) ...current.whereType<String>(),
      ...(temps[old] as List).whereType<String>(),
    };
    state['pendingWebdavTempUploads'] = {...temps, key: merged.toList()}
      ..remove(old);
    changed = true;
  }
  return changed;
}
