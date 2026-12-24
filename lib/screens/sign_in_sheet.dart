import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design_system/design_system.dart';
import '../mealpal_ph.dart';
import '../state/account_controller.dart';
import '../widgets/widgets.dart';

/// Signs in with a code sent to an email address. Returns true when the
/// person signed in while the sheet was open.
Future<bool> showSignIn(BuildContext context, AccountController account) async {
  final signedIn = await showMpSheet<bool>(
    context,
    barrierLabel: 'Close sign-in',
    tall: true,
    builder: (_) => _SignIn(account),
  );
  return signedIn ?? false;
}

class _SignIn extends StatefulWidget {
  const _SignIn(this.account);

  final AccountController account;

  @override
  State<_SignIn> createState() => _SignInState();
}

class _SignInState extends State<_SignIn> {
  /// The service sends one address a code at most this often.
  static const _resendAfter = Duration(seconds: 60);

  static final _address = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  late final TextEditingController _email = TextEditingController(
    text: _account.pendingEmail,
  );
  final TextEditingController _code = TextEditingController();
  final FocusNode _emailFocus = FocusNode();
  final FocusNode _codeFocus = FocusNode();

  /// Someone who left for the mail app comes back to the code step.
  late bool _onCode = _account.codeIsWaiting;
  bool _busy = false;
  bool _resent = false;
  String? _error;
  Timer? _resendTimer;

  AccountController get _account => widget.account;

  @override
  void initState() {
    super.initState();
    _account.addListener(_signedIn);
    _email.addListener(_typed);
    _code.addListener(_typed);
    if (_onCode) _waitToResend();
    _focusField();
  }

  @override
  void dispose() {
    _account.removeListener(_signedIn);
    _resendTimer?.cancel();
    _email.dispose();
    _code.dispose();
    _emailFocus.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  /// Closes the sheet, also when it was a check from before it was closed and
  /// opened again that signed the person in. Someone who is elsewhere by then
  /// stays there.
  void _signedIn() {
    if (_account.isSignedIn && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.of(context).pop(true);
    }
  }

  void _typed() => setState(() => _error = null);

  void _focusField() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) (_onCode ? _codeFocus : _emailFocus).requestFocus();
    });
  }

  bool get _canResend => _resendTimer == null;

  /// Counted from when the code was sent, not from when this sheet opened.
  void _waitToResend() {
    _resendTimer?.cancel();
    final due = _account.codeSentAt!.add(_resendAfter);
    final left = due.difference(clock.now());
    _resendTimer = left <= Duration.zero
        ? null
        : Timer(left, () => setState(() => _resendTimer = null));
  }

  Future<void> _run(
    Future<void> Function() call,
    String Function(AuthErrorKind) copy, [
    VoidCallback? done,
  ]) async {
    setState(() {
      _busy = true;
      _resent = false;
      _error = null;
    });
    String? error;
    try {
      await call();
    } on AuthException catch (e) {
      error = copy(e.kind);
    }
    // Signed in, the sheet is on its way out as it is.
    if (!mounted || _account.isSignedIn) return;
    setState(() {
      _busy = false;
      _error = error;
    });
    if (error == null) done?.call();
  }

  bool get _emailReady => !_busy && _address.hasMatch(_email.text.trim());

  bool get _codeReady =>
      !_busy && _code.text.length == AccountController.codeDigits;

  void _send() {
    if (!_emailReady) return;
    _run(() => _account.sendCode(_email.text.trim()), _sendCopy, () {
      setState(() {
        _onCode = true;
        _code.clear();
        _waitToResend();
      });
      _focusField();
    });
  }

  void _resend() => _run(
    () => _account.sendCode(_account.pendingEmail!),
    _sendCopy,
    () => setState(() {
      _resent = true;
      _waitToResend();
    }),
  );

  void _check() {
    if (_codeReady) _run(() => _account.verifyCode(_code.text), _checkCopy);
  }

  void _close() => Navigator.of(context).pop();

  void _changeEmail() {
    _resendTimer?.cancel();
    _resendTimer = null;
    _account.forgetCode();
    setState(() {
      _onCode = false;
      _resent = false;
      _error = null;
    });
    _focusField();
  }

  static String _sendCopy(AuthErrorKind kind) => switch (kind) {
    AuthErrorKind.badEmail =>
      'That address did not work. Check it and try again.',
    AuthErrorKind.tooMany => 'Too many codes were asked for. Try again later.',
    _ => _copy(kind),
  };

  static String _checkCopy(AuthErrorKind kind) => switch (kind) {
    AuthErrorKind.badCode =>
      'That code did not work. Use the newest email, or ask for a new code.',
    AuthErrorKind.tooMany => 'Too many tries. Wait a minute, then try again.',
    _ => _copy(kind),
  };

  static String _copy(AuthErrorKind kind) => kind == AuthErrorKind.network
      ? 'Could not reach the sign-in service. Check your connection and try '
            'again.'
      : 'Sign-in is not working right now. Try again in a minute.';

  @override
  Widget build(BuildContext context) =>
      _onCode ? _codeStep(context) : _emailStep(context);

  Widget _emailStep(BuildContext context) {
    final c = context.mp;
    return MpSheetBody(
      key: const ValueKey('email'),
      title: 'Sign in with email',
      onClose: _close,
      children: [
        Text(
          'We email you a code, so there is no password to remember. A new '
          'address makes a new account.',
          style: MpTypography.body().copyWith(color: c.muted),
        ),
        const SizedBox(height: MpSpacing.xl),
        MpTextField(
          label: 'Email',
          controller: _email,
          focusNode: _emailFocus,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.email],
          onSubmitted: (_) => _send(),
          error: _error,
        ),
        const SizedBox(height: MpSpacing.lg),
        Text(
          'We keep your email and the weeks you save: calorie target, goal, '
          'budget, stores and meals. You can delete them any time in Your '
          'weeks.',
          style: MpTypography.small().copyWith(color: c.muted),
        ),
        const SizedBox(height: MpSpacing.lg),
        MpCta(
          label: _busy ? 'Sending the code' : 'Send code',
          onPressed: _emailReady ? _send : null,
        ),
        if (!_busy && !_emailReady)
          const MpCtaNote('Type your email to get a code.'),
      ],
    );
  }

  Widget _codeStep(BuildContext context) {
    final c = context.mp;
    final minutes = AccountController.codeLasts.inMinutes;
    return MpSheetBody(
      key: const ValueKey('code'),
      title: 'Check your email',
      onClose: _close,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            'We sent a code to ${_account.pendingEmail ?? _email.text}. It '
            'works for $minutes minutes.',
            style: MpTypography.body().copyWith(color: c.muted),
          ),
        ),
        const SizedBox(height: MpSpacing.xl),
        MpTextField(
          label: 'Code',
          controller: _code,
          focusNode: _codeFocus,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(AccountController.codeDigits),
          ],
          style: MpTypography.macroValue(),
          onSubmitted: (_) => _check(),
          error: _error,
        ),
        const SizedBox(height: MpSpacing.lg),
        MpCta(
          label: _busy ? 'Signing you in' : 'Sign in',
          onPressed: _codeReady ? _check : null,
        ),
        if (!_busy && !_codeReady)
          const MpCtaNote(
            'The code has ${AccountController.codeDigits} digits.',
          ),
        const SizedBox(height: MpSpacing.xl),
        if (_resent) ...[
          const MpNotice('A new code is on its way.'),
          const SizedBox(height: MpSpacing.md),
        ],
        MpSecondaryButton(
          // The lines around it come and go, and the focus must stay on it.
          key: const ValueKey('resend'),
          label: 'Send a new code',
          onPressed: _busy || !_canResend ? null : _resend,
        ),
        if (!_canResend)
          const MpCtaNote(
            'You can ask for a new code a minute after the last one.',
          ),
        const SizedBox(height: MpSpacing.tileGap),
        MpSecondaryButton(
          label: 'Use a different email',
          onPressed: _busy ? null : _changeEmail,
        ),
      ],
    );
  }
}
