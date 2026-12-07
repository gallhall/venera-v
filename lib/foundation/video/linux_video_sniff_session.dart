import 'dart:convert';

import 'package:flutter/services.dart';

typedef LinuxSniffReport =
    void Function(
      String url,
      Map<String, String>? headers,
      String? frameUrl,
      String kind,
      String? referrerPolicy,
    );

/// Routes events from a private WebKitGTK context and its nested pages.
class LinuxVideoSniffSession {
  LinuxVideoSniffSession(this._report) : _id = _nextId++ {
    if (_sessions.isEmpty) _channel.setMethodCallHandler(_onEvent);
    _sessions[_id] = this;
  }

  static const _channel = MethodChannel('venera/linux_video_sniffer');
  static final _sessions = <int, LinuxVideoSniffSession>{};
  static int _nextId = 0;

  final int _id;
  final LinuxSniffReport _report;
  String? userAgent;
  bool _closed = false;

  static Future<void> _onEvent(MethodCall call) async {
    final args = call.arguments;
    if (args is! Map) return;
    final session = _sessions[args['job']];
    if (session == null) return;
    if (args['userAgent'] case final String userAgent) {
      session.userAgent = userAgent;
    }
    if (call.method == 'script' && args['json'] is String) {
      final Object? values;
      try {
        values = jsonDecode(args['json'] as String);
      } on FormatException {
        return;
      }
      if (values case [
        final String url,
        final String frame,
        final String kind,
        final String policy,
      ]) {
        if (const {'frame', 'request', 'media', 'm3u8'}.contains(kind)) {
          session._report(url, null, frame, kind, policy);
        }
      }
    }
    if (call.method == 'resource' && args['url'] is String) {
      final url = args['url'] as String;
      final mime = (args['mime'] as String?)?.toLowerCase() ?? '';
      final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
      if (path.endsWith('.ts') ||
          path.endsWith('.m4s') ||
          mime == 'video/mp2t' ||
          mime == 'video/iso.segment') {
        return;
      }
      final kind = switch (mime) {
        'application/vnd.apple.mpegurl' ||
        'application/x-mpegurl' ||
        'audio/mpegurl' ||
        'audio/x-mpegurl' => 'm3u8',
        'application/dash+xml' => 'mpd',
        _ when mime.startsWith('video/') => 'media',
        _ => 'resource',
      };
      session._report(
        url,
        (args['headers'] as Map?)?.cast<String, String>(),
        args['frameUrl'] as String?,
        kind,
        null,
      );
    }
  }

  Future<void> open(
    String url, {
    required String frameScript,
    required Map<String, String> headers,
    String? userAgent,
    String? script,
  }) => _channel.invokeMethod<void>('open', {
    'job': _id,
    'url': url,
    'frameScript': frameScript,
    'headers': headers,
    'userAgent': userAgent,
    'script': script,
  });

  Future<void> setCookies(String url, Map<String, String> cookies) async {
    for (final entry in cookies.entries) {
      if (_closed) return;
      await _channel.invokeMethod<void>('setCookie', {
        'job': _id,
        'url': url,
        'name': entry.key,
        'value': entry.value,
      });
    }
  }

  Future<String?> cookies(String url) =>
      _channel.invokeMethod<String>('cookies', {'job': _id, 'url': url});

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _sessions.remove(_id);
    if (_sessions.isEmpty) _channel.setMethodCallHandler(null);
    await _channel.invokeMethod<void>('close', {'job': _id});
  }
}
