import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/danmaku/bilibili_account.dart';
import 'package:venera/foundation/danmaku/bilibili_sign_in.dart';
import 'package:venera/foundation/context.dart';
import 'package:venera/utils/translations.dart';

class BilibiliAccountButton extends StatefulWidget {
  const BilibiliAccountButton({super.key, this.account}) : _settings = false;
  const BilibiliAccountButton.settings({super.key, this.account})
    : _settings = true;

  final BilibiliAccount? account;
  final bool _settings;

  @override
  State<BilibiliAccountButton> createState() => _BilibiliAccountButtonState();
}

class _BilibiliAccountButtonState extends State<BilibiliAccountButton> {
  bool _busy = false;

  Future<void> _manage(BilibiliAccount account) async {
    if (_busy || (!widget._settings && account.session != null)) return;
    setState(() => _busy = true);
    try {
      if (account.session != null) {
        await account.signOut();
      } else {
        final saved = await showBilibiliLoginDialog(context, account: account);
        if (mounted && saved == false) {
          context.showMessage(
            message: 'Bilibili sign-in lasts until the app closes'.tl,
          );
        }
      }
    } catch (_) {
      if (mounted) {
        context.showMessage(
          message: 'Could not update the Bilibili account'.tl,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.account ?? BilibiliAccount.instance;
    return FutureBuilder<void>(
      future: account.ready,
      builder: (context, snapshot) => ListenableBuilder(
        listenable: account,
        builder: (context, _) {
          final signedIn = account.session != null;
          final ready = snapshot.connectionState == ConnectionState.done;
          final onPressed = _busy || !ready ? null : () => _manage(account);
          if (widget._settings) {
            return AppAccountTile(
              title: 'Bilibili Account'.tl,
              status: (signedIn ? 'Logged in' : 'Not logged in').tl,
              actionLabel: (signedIn ? 'Sign out' : 'Log in').tl,
              onAction: onPressed,
            );
          }
          if (signedIn) return const SizedBox.shrink();
          return TextButton.icon(
            onPressed: onPressed,
            icon: const Icon(PhosphorIconsRegular.signIn),
            label: Text('Sign in to Bilibili'.tl),
          );
        },
      ),
    );
  }
}

Future<bool?> showBilibiliLoginDialog(
  BuildContext context, {
  BilibiliAccount? account,
  BilibiliLoginApi? api,
}) => showDialog<bool>(
  context: context,
  builder: (_) => _BilibiliLoginDialog(
    account: account ?? BilibiliAccount.instance,
    api: api,
  ),
);

class _BilibiliLoginDialog extends StatefulWidget {
  const _BilibiliLoginDialog({required this.account, this.api});

  final BilibiliAccount account;
  final BilibiliLoginApi? api;

  @override
  State<_BilibiliLoginDialog> createState() => _BilibiliLoginDialogState();
}

class _BilibiliLoginDialogState extends State<_BilibiliLoginDialog> {
  late final _signIn = BilibiliSignIn(account: widget.account, api: widget.api);

  @override
  void initState() {
    super.initState();
    _signIn.addListener(_closeAfterSignIn);
    _signIn.start();
  }

  @override
  void dispose() {
    _signIn.dispose();
    super.dispose();
  }

  void _closeAfterSignIn() {
    if (_signIn.phase == BilibiliSignInPhase.done &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(_signIn.persisted);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _signIn,
    builder: (context, _) => _buildDialog(context),
  );

  Widget _buildDialog(BuildContext context) {
    final url = _signIn.qrUrl;
    final phase = _signIn.phase;
    final saving = phase == BilibiliSignInPhase.saving;
    final retry =
        phase == BilibiliSignInPhase.failed ||
        phase == BilibiliSignInPhase.expired;
    final message = switch (phase) {
      BilibiliSignInPhase.failed => 'Could not sign in to Bilibili'.tl,
      BilibiliSignInPhase.scanned => 'Confirm sign-in on your phone'.tl,
      BilibiliSignInPhase.expired => 'The QR code has expired'.tl,
      BilibiliSignInPhase.saving => 'Signing in to Bilibili'.tl,
      _ => 'Scan with the Bilibili app'.tl,
    };
    return PopScope(
      canPop: !saving,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _signIn.cancel();
      },
      child: ContentDialog(
        title: 'Sign in to Bilibili'.tl,
        showCloseButton: false,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!retry)
              SizedBox.square(
                dimension: 210,
                child: url == null || saving
                    ? const AppLoadingView()
                    : QrImageView(
                        data: url.toString(),
                        backgroundColor: Colors.white,
                      ),
              ),
            const SizedBox(height: AppSpacing.md),
            Text(message, textAlign: TextAlign.center),
          ],
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.of(context).pop(),
            child: Text('Cancel'.tl),
          ),
          if (retry)
            FilledButton(onPressed: _signIn.start, child: Text('Refresh'.tl)),
        ],
      ),
    );
  }
}
