import 'dart:async';
import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Windows WebView ignores a JavaScript reply after disposal',
    (tester) async {
      await tester.runAsync(() async {
        const timeout = Duration(seconds: 8);
        final directory = await Directory.systemTemp.createTemp(
          'webview_bridge_',
        );
        try {
          final environment = await WebViewEnvironment.create(
            settings: WebViewEnvironmentSettings(
              userDataFolder: directory.path,
            ),
          );
          final ready = Completer<InAppWebViewController>();
          final entered = Completer<void>();
          final finishReply = Completer<void>();
          final handlerReturned = Completer<void>();
          final view = HeadlessInAppWebView(
            webViewEnvironment: environment,
            initialUrlRequest: URLRequest(url: WebUri('about:blank')),
            onLoadStop: (controller, _) {
              if (!ready.isCompleted) ready.complete(controller);
            },
          );
          var disposed = false;
          try {
            await view.run();
            final controller = await ready.future.timeout(timeout);
            controller.addJavaScriptHandler(
              handlerName: 'bridgeTest',
              callback: (args) async {
                if (args.first == 'immediate') return 'received';
                entered.complete();
                await finishReply.future;
                handlerReturned.complete();
                return 'late';
              },
            );
            await controller.evaluateJavascript(
              source: """
            window.flutter_inappwebview.callHandler('bridgeTest', 'immediate')
              .then(value => window.testBridgeReply = value);
          """,
            );
            final deadline = DateTime.now().add(timeout);
            Object? immediate;
            while (immediate != 'received' &&
                DateTime.now().isBefore(deadline)) {
              immediate = await controller.evaluateJavascript(
                source: 'window.testBridgeReply ?? null',
              );
              if (immediate != 'received') {
                await Future<void>.delayed(const Duration(milliseconds: 20));
              }
            }
            expect(immediate, 'received');

            await controller.evaluateJavascript(
              source:
                  "void window.flutter_inappwebview.callHandler('bridgeTest', 'late');",
            );
            await entered.future.timeout(timeout);
            await view.dispose();
            disposed = true;
            finishReply.complete();
            await handlerReturned.future.timeout(timeout);
            // Give the native platform channel a turn to process the late reply.
            await Future<void>.delayed(const Duration(milliseconds: 250));
          } finally {
            if (!disposed) await view.dispose();
            if (!finishReply.isCompleted) finishReply.complete();
            await environment.dispose();
          }
        } finally {
          // WebView2 may still hold profile files open briefly after disposal.
          try {
            await directory.delete(recursive: true);
          } on FileSystemException {
            // The temporary profile is isolated from the app's browsing data.
          }
        }
      });
    },
    skip: !Platform.isWindows,
  );
}
