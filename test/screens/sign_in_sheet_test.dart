import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mealpal_ph/mealpal_ph.dart';
import 'package:mealpal_ph/screens/sign_in_sheet.dart';
import 'package:mealpal_ph/state/account_controller.dart';
import 'package:mealpal_ph/widgets/widgets.dart';

import '../helpers.dart';
import '../state/fakes.dart';

const _privacy =
    'We keep your email and the weeks you save: calorie target, goal, budget, '
    'stores and meals. You can delete them any time in Your weeks.';

void main() {
  late FakeAuth auth;
  late AccountController account;
  bool? result;

  Future<void> open(WidgetTester tester) async {
    result = null;
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> pump(WidgetTester tester) async {
    await phone(tester);
    auth = FakeAuth();
    account = AccountController(auth, FakeStore());
    addTearDown(account.dispose);
    await account.restore();
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showSignIn(context, account),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await open(tester);
  }

  final field = find.byType(TextField);
  bool enabled(WidgetTester tester, String label) =>
      tester.widget<MpCta>(find.widgetWithText(MpCta, label)).onPressed != null;

  Future<void> send(
    WidgetTester tester, [
    String email = 'ana@example.com',
  ]) async {
    await tester.enterText(field, email);
    await tester.pump();
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
  }

  testWidgets('asks for an email, says what is kept, and waits for an '
      'address', (tester) async {
    await pump(tester);
    expect(find.text('Sign in with email'), findsOneWidget);
    expect(find.text(_privacy), findsOneWidget);
    expect(enabled(tester, 'Send code'), isFalse);
    expect(find.text('Type your email to get a code.'), findsOneWidget);
    for (final (typed, ok) in [
      ('ana', false),
      ('ana@', false),
      ('ana@example', false),
      ('ana @example.com', false),
      (' ana@example.com ', true),
    ]) {
      await tester.enterText(field, typed);
      await tester.pump();
      expect(enabled(tester, 'Send code'), ok, reason: typed);
    }
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
    expect(auth.calls, ['send ana@example.com']);
  });

  testWidgets('the code step names the address, takes focus and signs in', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    await send(tester);
    expect(find.text('Check your email'), findsOneWidget);
    expect(
      find.textContaining('ana@example.com', findRichText: true),
      findsOneWidget,
    );
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    expect(find.bySemanticsLabel('Code'), findsOneWidget);
    expect(enabled(tester, 'Sign in'), isFalse);
    // A code pasted with a space in it still fits.
    await tester.enterText(field, '1234 5678');
    await tester.pump();
    auth.verifies.add(session(1));
    await tester.tap(find.widgetWithText(MpCta, 'Sign in'));
    await tester.pumpAndSettle();
    expect(auth.calls.last, 'verify ana@example.com 12345678');
    expect(account.isSignedIn, isTrue);
    expect(result, isTrue);
    expect(field, findsNothing);
    handle.dispose();
  });

  testWidgets('while a call runs its button waits, and says so', (
    tester,
  ) async {
    await pump(tester);
    final sending = Completer<void>();
    auth.sends.add(sending.future);
    await tester.enterText(field, 'ana@example.com');
    await tester.pump();
    await tester.tap(find.text('Send code'));
    await tester.pump();
    expect(enabled(tester, 'Sending the code'), isFalse);
    sending.complete();
    await tester.pumpAndSettle();

    final checking = Completer<AuthSession>();
    auth.verifies.add(checking.future);
    await tester.enterText(field, '12345678');
    await tester.pump();
    await tester.tap(find.widgetWithText(MpCta, 'Sign in'));
    await tester.pump();
    expect(enabled(tester, 'Signing you in'), isFalse);
    checking.complete(session(1));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('what went wrong is said in place, and typing clears it', (
    tester,
  ) async {
    await pump(tester);
    for (final (kind, copy) in [
      (
        AuthErrorKind.badEmail,
        'That address did not work. Check it and try again.',
      ),
      (
        AuthErrorKind.network,
        'Could not reach the sign-in service. Check your connection and try '
            'again.',
      ),
      (
        AuthErrorKind.tooMany,
        'Too many codes were asked for. Try again later.',
      ),
      (
        AuthErrorKind.unavailable,
        'Sign-in is not working right now. Try again in a minute.',
      ),
    ]) {
      auth.sends.add(AuthException(kind));
      await send(tester);
      expect(find.text(copy), findsOneWidget);
    }
    await tester.enterText(field, 'ben@example.com');
    await tester.pump();
    expect(find.byType(MpNotice), findsNothing);

    await send(tester);
    for (final (kind, copy) in [
      (
        AuthErrorKind.badCode,
        'That code did not work. Use the newest email, or ask for a new code.',
      ),
      (AuthErrorKind.tooMany, 'Too many tries. Wait a minute, then try again.'),
    ]) {
      auth.verifies.add(AuthException(kind));
      await tester.enterText(field, '12345678');
      await tester.pump();
      await tester.tap(find.widgetWithText(MpCta, 'Sign in'));
      await tester.pumpAndSettle();
      expect(find.text(copy), findsOneWidget);
    }
    expect(account.isSignedIn, isFalse);
  });

  testWidgets('a new code can be asked for after a minute, and the address '
      'changed at once', (tester) async {
    await pump(tester);
    await send(tester);
    MpSecondaryButton resend() => tester.widget(
      find.widgetWithText(MpSecondaryButton, 'Send a new code'),
    );
    expect(resend().onPressed, isNull);
    expect(
      find.text('You can ask for a new code a minute after the last one.'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 61));
    expect(resend().onPressed, isNotNull);
    await tester.ensureVisible(find.text('Send a new code'));
    await tester.tap(find.text('Send a new code'));
    await tester.pumpAndSettle();
    expect(auth.calls, ['send ana@example.com', 'send ana@example.com']);
    expect(find.text('A new code is on its way.'), findsOneWidget);
    expect(resend().onPressed, isNull);

    await tester.ensureVisible(find.text('Use a different email'));
    await tester.tap(find.text('Use a different email'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in with email'), findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, 'ana@example.com');
    expect(account.pendingEmail, isNull);
  });

  testWidgets('asked for by keyboard, a new code leaves the focus on its '
      'button', (tester) async {
    await pump(tester);
    await send(tester);
    await tester.enterText(field, '12345678');
    await tester.pump(const Duration(seconds: 61));
    // Past Sign in.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('A new code is on its way.'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(auth.calls, ['send ana@example.com', 'send ana@example.com']);
  });

  testWidgets('closed for the mail app and opened again, it is still on the '
      'code step, until the code is too old', (tester) async {
    await pump(tester);
    await send(tester);
    await tester.tapAt(const Offset(195, 20));
    await tester.pumpAndSettle();
    expect(result, isFalse);
    await open(tester);
    expect(find.text('Check your email'), findsOneWidget);
    await tester.tapAt(const Offset(195, 20));
    await tester.pumpAndSettle();
    await withClock(
      Clock(() => DateTime.now().add(const Duration(minutes: 11))),
      () => open(tester),
    );
    expect(find.text('Sign in with email'), findsOneWidget);
  });

  testWidgets('a check that lands after the sheet closed signs in, but the '
      'sheet had already said no', (tester) async {
    await pump(tester);
    await send(tester);
    final checking = Completer<AuthSession>();
    auth.verifies.add(checking.future);
    await tester.enterText(field, '12345678');
    await tester.pump();
    await tester.tap(find.widgetWithText(MpCta, 'Sign in'));
    await tester.pump();
    await tester.tapAt(const Offset(195, 20));
    await tester.pumpAndSettle();
    expect(result, isFalse);
    checking.complete(session(1));
    await tester.pumpAndSettle();
    expect(account.isSignedIn, isTrue);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('opened again while a code is checked, it closes once that check '
      'signs the person in', (tester) async {
    await pump(tester);
    await send(tester);
    final checking = Completer<AuthSession>();
    auth.verifies.add(checking.future);
    await tester.enterText(field, '12345678');
    await tester.pump();
    await tester.tap(find.widgetWithText(MpCta, 'Sign in'));
    await tester.pump();
    await tester.tapAt(const Offset(195, 20));
    await tester.pumpAndSettle();
    await open(tester);
    expect(find.text('Check your email'), findsOneWidget);
    checking.complete(session(1));
    await tester.pumpAndSettle();
    expect(find.text('Check your email'), findsNothing);
    expect(result, isTrue);
  });

  testWidgets('both steps can be closed from the sheet itself, with a status '
      'bar and the keyboard up', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    tester.view.padding = const FakeViewPadding(top: 47);
    tester.view.viewPadding = const FakeViewPadding(top: 47, bottom: 34);
    tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    final close = find.bySemanticsLabel('Close');

    Future<void> closes() async {
      expect(tester.getSize(close).width, greaterThanOrEqualTo(44));
      expect(tester.getSize(close).height, greaterThanOrEqualTo(44));
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(result, isFalse);
      expect(field, findsNothing);
    }

    await closes();
    await open(tester);
    await send(tester);
    // Scrolled to the last button, the way out is still there.
    await tester.ensureVisible(find.text('Use a different email'));
    await tester.pumpAndSettle();
    await closes();
    handle.dispose();
  });

  testWidgets('the keyboard never covers the field', (tester) async {
    await pump(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(MpFieldBox)).bottom, lessThan(844 - 336));
    expect(tester.takeException(), isNull);
  });
}
