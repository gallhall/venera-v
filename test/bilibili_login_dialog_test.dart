import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:venera/foundation/danmaku/bilibili_account.dart';
import 'package:venera/foundation/danmaku/bilibili_sign_in.dart';
import 'package:venera/network/app_dio.dart';
import 'package:venera/pages/bilibili/bilibili_account_widgets.dart';
import 'package:venera/utils/translations.dart';

class _LoginApi extends BilibiliLoginApi {
  _LoginApi() : super(dio: Dio());

  final code = Completer<BilibiliLoginCode>();

  @override
  Future<BilibiliLoginCode> generate(CancelToken cancelToken) => code.future;
}

class _PollingApi extends BilibiliLoginApi {
  _PollingApi() : super(dio: Dio());

  final responses =
      <Future<({BilibiliLoginStatus status, BilibiliSession? session})>>[];
  int generated = 0;
  CancelToken? pollRequest;

  @override
  Future<BilibiliLoginCode> generate(CancelToken cancelToken) async {
    final key = 'mock-${++generated}';
    return (
      url: Uri.parse('https://account.bilibili.com/?qrcode_key=$key'),
      key: key,
    );
  }

  @override
  Future<({BilibiliLoginStatus status, BilibiliSession? session})> poll(
    BilibiliLoginCode code,
    CancelToken cancelToken,
  ) {
    pollRequest = cancelToken;
    return responses.removeAt(0);
  }
}

void main() {
  setUpAll(AppTranslation.init);

  testWidgets(
    'sign-in handles an expired code and saves the next confirmation',
    (tester) async {
      final account = BilibiliAccount.inMemory();
      final api = _PollingApi()
        ..responses.addAll([
          Future.value((status: BilibiliLoginStatus.scanned, session: null)),
          Future.value((status: BilibiliLoginStatus.expired, session: null)),
          Future.value((
            status: BilibiliLoginStatus.confirmed,
            session: const BilibiliSession('mock-session', null),
          )),
        ]);
      final signIn = BilibiliSignIn(account: account, api: api);
      addTearDown(account.dispose);
      addTearDown(signIn.dispose);
      await signIn.start();
      expect(signIn.phase, BilibiliSignInPhase.waiting);
      await tester.pump(const Duration(seconds: 3));
      expect(signIn.phase, BilibiliSignInPhase.scanned);
      await tester.pump(const Duration(seconds: 3));
      expect(signIn.phase, BilibiliSignInPhase.expired);
      expect(account.session, isNull);
      await signIn.start();
      expect(api.generated, 2);
      await tester.pump(const Duration(seconds: 3));
      expect(signIn.phase, BilibiliSignInPhase.done);
      expect(account.session?.value, 'mock-session');
    },
  );

  testWidgets('cancelled sign-in cannot save a late confirmation', (
    tester,
  ) async {
    final account = BilibiliAccount.inMemory();
    final pending =
        Completer<({BilibiliLoginStatus status, BilibiliSession? session})>();
    final api = _PollingApi()..responses.add(pending.future);
    final signIn = BilibiliSignIn(account: account, api: api);
    addTearDown(account.dispose);
    addTearDown(signIn.dispose);
    await signIn.start();
    await tester.pump(const Duration(seconds: 3));
    signIn.cancel();
    expect(api.pollRequest?.isCancelled, isTrue);
    pending.complete((
      status: BilibiliLoginStatus.confirmed,
      session: const BilibiliSession('late', null),
    ));
    await tester.pump();
    expect(account.session, isNull);
  });

  testWidgets('the login dialog lays out a generated QR code', (tester) async {
    final semantics = tester.ensureSemantics();
    final api = _LoginApi();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showBilibiliLoginDialog(context, api: api),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    api.code.complete((
      url: Uri.parse(
        'https://account.bilibili.com/auth/scan-web?qrcode_key=mock',
      ),
      key: 'mock',
    ));
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancel'.tl));
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('the login dialog closes after storing the confirmed account', (
    tester,
  ) async {
    final account = BilibiliAccount.inMemory();
    addTearDown(account.dispose);
    final api = _PollingApi()
      ..responses.add(
        Future.value((
          status: BilibiliLoginStatus.confirmed,
          session: const BilibiliSession('qr-session', null),
        )),
      );
    bool? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => saved = await showBilibiliLoginDialog(
              context,
              api: api,
              account: account,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsNothing);
    expect(account.session?.value, 'qr-session');
    expect(saved, isFalse, reason: 'The in-memory account clears on app exit');
  });
}
