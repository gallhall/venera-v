import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:venera/network/app_dio.dart';

import 'bilibili_account.dart';

enum BilibiliSignInPhase {
  loading,
  waiting,
  scanned,
  expired,
  saving,
  done,
  failed,
}

/// One QR sign-in attempt, including polling and saving a confirmed session.
class BilibiliSignIn extends ChangeNotifier {
  BilibiliSignIn({required BilibiliAccount account, BilibiliLoginApi? api})
    : _account = account,
      _api = api ?? BilibiliLoginApi();

  final BilibiliAccount _account;
  final BilibiliLoginApi _api;
  CancelToken? _request;
  Timer? _timer;
  BilibiliSignInPhase _phase = BilibiliSignInPhase.loading;
  Uri? _qrUrl;
  bool _persisted = false;

  BilibiliSignInPhase get phase => _phase;
  Uri? get qrUrl => _qrUrl;
  bool get persisted => _persisted;

  Future<void> start() async {
    if (_phase == BilibiliSignInPhase.saving ||
        _phase == BilibiliSignInPhase.done) {
      return;
    }
    cancel();
    final request = _request = CancelToken();
    _qrUrl = null;
    _setPhase(BilibiliSignInPhase.loading);
    try {
      final code = await _api.generate(request);
      if (request.isCancelled) return;
      _qrUrl = code.url;
      _setPhase(BilibiliSignInPhase.waiting);
      _schedulePoll(code, request);
    } catch (_) {
      if (!request.isCancelled) _setPhase(BilibiliSignInPhase.failed);
    }
  }

  void _schedulePoll(BilibiliLoginCode code, CancelToken request) {
    if (request.isCancelled) return;
    _timer = Timer(const Duration(seconds: 3), () => _poll(code, request));
  }

  Future<void> _poll(BilibiliLoginCode code, CancelToken request) async {
    try {
      final result = await _api.poll(code, request);
      if (request.isCancelled) return;
      switch (result.status) {
        case BilibiliLoginStatus.waiting:
          _schedulePoll(code, request);
        case BilibiliLoginStatus.scanned:
          _setPhase(BilibiliSignInPhase.scanned);
          _schedulePoll(code, request);
        case BilibiliLoginStatus.expired:
          _setPhase(BilibiliSignInPhase.expired);
        case BilibiliLoginStatus.confirmed:
          final session = result.session;
          if (session == null) {
            _setPhase(BilibiliSignInPhase.failed);
            return;
          }
          _setPhase(BilibiliSignInPhase.saving);
          _persisted = await _account.signIn(session);
          if (!request.isCancelled) _setPhase(BilibiliSignInPhase.done);
      }
    } catch (_) {
      if (!request.isCancelled) _setPhase(BilibiliSignInPhase.failed);
    }
  }

  void _setPhase(BilibiliSignInPhase phase) {
    _phase = phase;
    notifyListeners();
  }

  void cancel() {
    _timer?.cancel();
    _request?.cancel();
  }

  @override
  void dispose() {
    cancel();
    super.dispose();
  }
}
