import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:venera/components/components.dart';
import 'package:venera/network/proxy.dart';
import 'package:venera/pages/webview.dart' show AppWebview;
import 'package:venera/utils/translations.dart';

Future<String?> verifyBangumiComment(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (context) => const _BangumiCommentVerification(),
  );
}

class _BangumiCommentVerification extends StatefulWidget {
  const _BangumiCommentVerification();

  @override
  State<_BangumiCommentVerification> createState() =>
      _BangumiCommentVerificationState();
}

class _BangumiCommentVerificationState
    extends State<_BangumiCommentVerification> {
  static const _origin = 'https://next.bgm.tv';

  // Use Bangumi's public site key, as in Bangumi-iOS's verification view.
  // Run on the real Bangumi origin and let Cloudflare perform verification.
  static const _challenge = r'''
(() => {
  if (location.origin !== 'https://next.bgm.tv' || !document.body) return null;
  const status = window.veneraBangumiVerification;
  if (status === 'error' || (typeof status === 'string' && status.startsWith('ok:'))) {
    return status;
  }
  const existing = document.getElementById('venera-bangumi-turnstile');
  if (existing) {
    const frame = existing.firstElementChild?.firstElementChild;
    const rect = frame?.getBoundingClientRect();
    return rect && rect.width >= 150 && rect.height > 0 ? 'visible' : 'pending';
  }
  window.veneraBangumiVerification = 'pending';
  const container = document.createElement('div');
  container.id = 'venera-bangumi-turnstile';
  container.style.cssText = 'position:fixed;inset:0;z-index:2147483647;'
    + 'background:Canvas;display:grid;place-items:center;overflow:auto';
  const widget = document.createElement('div');
  const compact = window.innerWidth < 320;
  widget.style.width = compact ? '150px' : '300px';
  document.body.style.overflow = 'hidden';
  container.appendChild(widget);
  document.body.appendChild(container);
  const fail = () => {
    window.veneraBangumiVerification = 'error';
    return true;
  };
  const render = () => {
    if (!widget.isConnected) return;
    try {
      turnstile.render(widget, {
        sitekey: '0x4AAAAAAABkMYinukE8nzYS',
        theme: 'auto',
        size: compact ? 'compact' : 'normal',
        callback: token => { window.veneraBangumiVerification = 'ok:' + token; },
        'error-callback': fail,
        'unsupported-callback': fail,
      });
    } catch (_) {
      fail();
    }
  };
  if (typeof window.turnstile?.render === 'function') render();
  else {
    const script = document.createElement('script');
    script.src = 'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit';
    // Dynamically inserted scripts load asynchronously. Their load event
    // already marks the API as available.
    script.onload = render;
    script.onerror = fail;
    document.head.appendChild(script);
  }
  return window.veneraBangumiVerification;
})();
''';

  late Future<bool> _environment;
  Timer? _loadTimeout;
  Webview? _desktop;
  int _attempt = 0;
  bool _polling = false;
  bool _visible = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    final attempt = ++_attempt;
    _closeDesktop();
    _polling = false;
    _visible = false;
    _failed = false;
    _environment = Platform.isLinux
        ? _openDesktop(attempt)
        : AppWebview.prepareEnvironment();
    _loadTimeout?.cancel();
    _loadTimeout = Timer(const Duration(seconds: 18), () {
      if (_isCurrent(attempt) && !_visible) _fail();
    });
  }

  bool _isCurrent(int attempt) => mounted && _attempt == attempt && !_failed;

  void _fail() {
    _loadTimeout?.cancel();
    _closeDesktop();
    setState(() => _failed = true);
  }

  Future<bool> _openDesktop(int attempt) async {
    if (!await WebviewWindow.isWebviewAvailable() || !_isCurrent(attempt)) {
      return false;
    }
    final proxy = await getProxy(host: 'next.bgm.tv');
    if (!_isCurrent(attempt)) return false;
    final window = await WebviewWindow.create(
      configuration: CreateConfiguration(
        title: 'Verify Bangumi comment'.tl,
        windowWidth: 420,
        windowHeight: 300,
        proxy: proxy,
      ),
    );
    if (!_isCurrent(attempt)) {
      window.close();
      return false;
    }
    _desktop = window;
    window.onClose.then((_) {
      if (mounted &&
          identical(_desktop, window) &&
          ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    });
    window.launch('$_origin/', triggerOnUrlRequestEvent: false);
    _poll(attempt, window.evaluateJavaScript);
    return true;
  }

  Future<void> _poll(
    int attempt,
    Future<Object?> Function(String) evaluate,
  ) async {
    if (!_isCurrent(attempt) || _polling) return;
    _polling = true;
    final deadline = DateTime.now().add(const Duration(minutes: 3));
    while (_isCurrent(attempt) && DateTime.now().isBefore(deadline)) {
      Object? result;
      try {
        result = await evaluate(_challenge).timeout(const Duration(seconds: 4));
        if (result is String && result.startsWith('"')) {
          result = jsonDecode(result);
        }
      } catch (_) {
        // The page can be between navigations while it starts.
      }
      if (!_isCurrent(attempt)) return;
      if (result is String && result.startsWith('ok:') && result.length > 3) {
        _loadTimeout?.cancel();
        Navigator.of(context).pop(result.substring(3));
        return;
      }
      if (result == 'error') break;
      if (result == 'visible' && !_visible) {
        _loadTimeout?.cancel();
        setState(() => _visible = true);
      }
      await Future<void>.delayed(const Duration(milliseconds: 600));
    }
    if (_isCurrent(attempt)) _fail();
  }

  void _closeDesktop() {
    final desktop = _desktop;
    _desktop = null;
    desktop?.close();
  }

  @override
  void dispose() {
    _loadTimeout?.cancel();
    _closeDesktop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final attempt = _attempt;
    return ContentDialog(
      title: 'Verify Bangumi comment'.tl,
      showCloseButton: false,
      content: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        child: FutureBuilder<bool>(
          future: _environment,
          builder: (context, snapshot) {
            if (_failed || snapshot.hasError || snapshot.data == false) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Bangumi verification failed. Please try again.'.tl),
                  TextButton(
                    onPressed: () => setState(_start),
                    child: Text('Retry'.tl),
                  ),
                ],
              );
            }
            if (!snapshot.hasData) {
              return const SizedBox(
                height: 48,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (Platform.isLinux) {
              return Text('Complete verification in the Bangumi window'.tl);
            }
            return SizedBox(
              height: 160,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  InAppWebView(
                    key: ValueKey(attempt),
                    webViewEnvironment: AppWebview.webViewEnvironment,
                    initialUrlRequest: URLRequest(url: WebUri('$_origin/')),
                    initialSettings: InAppWebViewSettings(
                      useShouldOverrideUrlLoading: true,
                    ),
                    shouldOverrideUrlLoading: (controller, action) async {
                      final uri = action.request.url;
                      if (action.isForMainFrame &&
                          uri != null &&
                          (uri.scheme != 'https' ||
                              uri.host != 'next.bgm.tv' ||
                              uri.port != 443)) {
                        return NavigationActionPolicy.CANCEL;
                      }
                      return NavigationActionPolicy.ALLOW;
                    },
                    onLoadStop: (controller, _) => _poll(
                      attempt,
                      (script) => controller.evaluateJavascript(source: script),
                    ),
                    onReceivedError: (controller, request, error) {
                      if (_isCurrent(attempt) &&
                          request.isForMainFrame == true) {
                        _fail();
                      }
                    },
                  ),
                  if (!_visible)
                    ColoredBox(
                      color: Theme.of(context).colorScheme.surface,
                      child: const Center(child: CircularProgressIndicator()),
                    ),
                ],
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('Cancel'.tl),
        ),
      ],
    );
  }
}
