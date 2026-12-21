import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/log.dart';

typedef SessionMap = Map<String, dynamic>;

/// Only page-specific, serializable navigation data. Never persist credentials,
/// response bodies, web views or arbitrary editable fields.
abstract interface class SessionParticipant {
  SessionMap get updateLocation;
}

class RestoredLocation extends InheritedWidget {
  const RestoredLocation({super.key, required this.data, required super.child});
  final SessionMap data;
  // A rebuilt list or a newly selected chapter must start at its own position.
  static final _consumed = Expando<Set<String>>();
  static Object? takeField(BuildContext context, String key) {
    final scope = context.getInheritedWidgetOfExactType<RestoredLocation>();
    if (scope == null || !scope.data.containsKey(key)) return null;
    final used = _consumed[scope] ??= <String>{};
    return used.add(key) ? scope.data[key] : null;
  }

  static SessionMap of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<RestoredLocation>()?.data ??
      const {};
  @override
  bool updateShouldNotify(RestoredLocation oldWidget) => false;
}

class SessionObserver extends NavigatorObserver {
  final routes = <Route<dynamic>>[];
  @override
  void didPush(Route route, Route? previousRoute) {
    routes.add(route);
  }

  @override
  void didPop(Route route, Route? previousRoute) {
    routes.remove(route);
    UpdateSession.offerWhenReady();
  }

  @override
  void didRemove(Route route, Route? previousRoute) {
    routes.remove(route);
    UpdateSession.offerWhenReady();
  }

  @override
  void didReplace({Route? oldRoute, Route? newRoute}) {
    if (oldRoute == null) return;
    final index = routes.indexOf(oldRoute);
    if (index >= 0) {
      routes.removeAt(index);
      if (newRoute != null) routes.insert(index, newRoute);
    }
  }
}

abstract final class UpdateSession {
  static final root = SessionObserver();
  static bool Function()? unlocked;
  static bool get canPrompt =>
      (unlocked?.call() ?? true) &&
      App.mainNavigatorKey?.currentState != null &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      !rootBusy &&
      !immersive;

  static bool get rootBusy =>
      root.routes.length > 1 && root.routes.last is! PageRoute;
  static bool Function()? inReader;
  static bool get immersive => inReader?.call() ?? false;
  static SessionMap Function()? snapshot;
  static VoidCallback? pendingOffer;
  static void offerWhenReady() {
    final callback = pendingOffer;
    pendingOffer = null;
    if (callback != null) scheduleMicrotask(callback);
  }

  static File get _file => File('${App.cachePath}/pending-update-session.json');
  static void discard() {
    if (!App.isInitialized) return;
    try {
      if (_file.existsSync()) _file.deleteSync();
    } on FileSystemException catch (e, s) {
      Log.error('Clear update session', e, s);
    }
  }

  static Future<void> prepare(String version) async {
    discard();
    if (!App.isInitialized ||
        appdata.settings['restoreAfterUpdate'] == false ||
        snapshot == null) {
      return;
    }
    try {
      final data = snapshot!();
      final encoded = jsonEncode({
        'target': version,
        'from': App.version,
        'saved': DateTime.now().millisecondsSinceEpoch,
        'state': data,
      });
      await _file.writeAsString(encoded, flush: true);
    } catch (e, s) {
      discard();
      Log.error('Save update session', e, s);
    }
  }

  static SessionMap? decode(String encoded, String version, DateTime now) {
    final data = jsonDecode(encoded) as SessionMap;
    if (data['target'] != version || data['from'] == version) return null;
    final age = now.difference(
      DateTime.fromMillisecondsSinceEpoch(data['saved'] as int),
    );
    if (age.isNegative || age > const Duration(days: 7)) return null;
    return data['state'] as SessionMap;
  }

  /// Consume before constructing routes so a failed restore cannot loop.
  static SessionMap? take() {
    if (!App.isInitialized) return null;
    try {
      if (!_file.existsSync()) return null;
      final encoded = _file.readAsStringSync();
      _file.deleteSync();
      if (appdata.settings['restoreAfterUpdate'] == false) return null;
      return decode(encoded, App.version, DateTime.now());
    } catch (e, s) {
      discard();
      Log.error('Read update session', e, s);
      return null;
    }
  }
}
