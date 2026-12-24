import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mealpal_ph/mealpal_ph.dart';
import 'package:mealpal_ph/state/account_controller.dart';

import 'fakes.dart';

const _stale = PlannerException(PlannerErrorKind.signedOut);

Matcher _planner(PlannerErrorKind kind) =>
    throwsA(isA<PlannerException>().having((e) => e.kind, 'kind', kind));

Matcher _auth(AuthErrorKind kind) =>
    throwsA(isA<AuthException>().having((e) => e.kind, 'kind', kind));

void main() {
  late FakeAuth auth;
  late FakeStore store;

  setUp(() {
    auth = FakeAuth();
    store = FakeStore();
  });

  AccountController controller() {
    final c = AccountController(auth, store);
    addTearDown(c.dispose);
    return c;
  }

  Future<AccountController> signedIn({Duration? lasts}) async {
    store.kept = session(1, lasts: lasts);
    final c = controller();
    await c.restore();
    expect(c.status, AccountStatus.signedIn);
    return c;
  }

  group('restoring', () {
    test('a kept session signs in without a call', () async {
      store.kept = session(1);
      final c = controller();
      expect(c.status, AccountStatus.restoring);
      await c.restore();
      expect(c.status, AccountStatus.signedIn);
      expect(c.email, 'ana@example.com');
      expect(c.userId, 'ana');
      expect(auth.calls, isEmpty);
    });

    test('nothing kept, or storage that fails, is signed out', () async {
      final c = controller();
      await c.restore();
      expect(c.status, AccountStatus.signedOut);
      expect(c.wasSignedOut, isFalse);

      store.broken = true;
      final d = controller();
      await d.restore();
      expect(d.status, AccountStatus.signedOut);
    });
  });

  group('signing in', () {
    test('a code is sent, then traded for a session that is kept', () async {
      final c = controller();
      await c.restore();
      final now = DateTime(2026, 12, 24, 9);
      await withClock(Clock.fixed(now), () => c.sendCode('ana@example.com'));
      expect(c.pendingEmail, 'ana@example.com');
      expect(c.codeSentAt, now);
      expect(c.status, AccountStatus.signedOut);

      auth.verifies.add(session(1));
      await c.verifyCode('12345678');
      expect(auth.calls.last, 'verify ana@example.com 12345678');
      expect(c.status, AccountStatus.signedIn);
      expect(store.kept!.refreshToken, 'refresh-1');
      expect(c.pendingEmail, isNull);
    });

    test('a refused address is not waited on', () async {
      final c = controller();
      await c.restore();
      auth.sends.add(const AuthException(AuthErrorKind.badEmail));
      await expectLater(c.sendCode('ana@'), _auth(AuthErrorKind.badEmail));
      expect(c.pendingEmail, isNull);
    });

    test(
      'a code asked for again too soon keeps the first one usable',
      () async {
        final c = controller();
        await c.restore();
        final now = DateTime(2026, 12, 24, 9);
        await withClock(Clock.fixed(now), () => c.sendCode('ana@example.com'));
        auth.sends.add(const AuthException(AuthErrorKind.tooMany));
        await expectLater(
          c.sendCode('ana@example.com'),
          _auth(AuthErrorKind.tooMany),
        );
        expect(c.pendingEmail, 'ana@example.com');
        expect(c.codeSentAt, now);
      },
    );

    test('a wrong code leaves the code step open', () async {
      final c = controller();
      await c.restore();
      await c.sendCode('ana@example.com');
      auth.verifies.add(const AuthException(AuthErrorKind.badCode));
      await expectLater(c.verifyCode('0'), _auth(AuthErrorKind.badCode));
      expect(c.status, AccountStatus.signedOut);
      expect(c.pendingEmail, 'ana@example.com');
    });

    test('the address can be changed', () async {
      final c = controller();
      await c.restore();
      await c.sendCode('ana@example.com');
      c.forgetCode();
      expect(c.pendingEmail, isNull);
      expect(c.codeSentAt, isNull);
    });

    test('a phone that cannot keep the session is still signed in', () async {
      final c = controller();
      await c.restore();
      await c.sendCode('ana@example.com');
      store.broken = true;
      auth.verifies.add(session(1));
      await c.verifyCode('12345678');
      expect(c.status, AccountStatus.signedIn);
    });
  });

  group('calls', () {
    test('carry the access token', () async {
      final c = await signedIn();
      expect(await c.call((token) async => token), 'access-1');
      expect(auth.calls, isEmpty);
    });

    test('are refused when no one is signed in', () async {
      final c = controller();
      await c.restore();
      await expectLater(
        c.call((_) async => fail('no token to call with')),
        _planner(PlannerErrorKind.signedOut),
      );
    });

    test('a token about to run out is refreshed first, and kept', () async {
      final c = await signedIn(lasts: const Duration(seconds: 20));
      auth.refreshes.add(session(2));
      expect(await c.call((token) async => token), 'access-2');
      expect(auth.calls, ['refresh refresh-1']);
      expect(store.kept!.refreshToken, 'refresh-2');
    });

    test('a refused token is refreshed once and the call repeated', () async {
      final c = await signedIn();
      auth.refreshes.add(session(2));
      final tokens = <String>[];
      final answer = await c.call((token) async {
        tokens.add(token);
        if (token == 'access-1') throw _stale;
        return 'done';
      });
      expect(answer, 'done');
      expect(tokens, ['access-1', 'access-2']);
    });

    test('a call refused again with a new token is not repeated', () async {
      final c = await signedIn();
      auth.refreshes.add(session(2));
      var calls = 0;
      await expectLater(
        c.call((_) async {
          calls++;
          throw _stale;
        }),
        _planner(PlannerErrorKind.signedOut),
      );
      expect(calls, 2);
      expect(auth.calls, ['refresh refresh-1']);
    });

    test('other refusals are left alone', () async {
      final c = await signedIn();
      await expectLater(
        c.call((_) async => throw refusal(PlannerErrorKind.unavailable)),
        _planner(PlannerErrorKind.unavailable),
      );
      expect(auth.calls, isEmpty);
    });

    test('two at once share one refresh', () async {
      final c = await signedIn(lasts: Duration.zero);
      auth.refreshes.add(session(2));
      expect(
        await Future.wait([
          c.call((t) async => '$t a'),
          c.call((t) async => '$t b'),
        ]),
        ['access-2 a', 'access-2 b'],
      );
      expect(auth.calls, hasLength(1));
    });

    test('one refused after another refreshed uses the new token', () async {
      final c = await signedIn();
      auth.refreshes.add(session(2));
      final slow = Completer<void>();
      Future<String> run(String token, Future<void> wait) async {
        await wait;
        if (token == 'access-1') throw _stale;
        return token;
      }

      final after = c.call((t) => run(t, slow.future));
      expect(await c.call((t) => run(t, Future.value())), 'access-2');
      slow.complete();
      expect(await after, 'access-2');
      expect(auth.calls, ['refresh refresh-1']);
    });
  });

  group('when a refresh fails', () {
    test('a refusal signs out and says so', () async {
      final c = await signedIn(lasts: Duration.zero);
      auth.refreshes.add(const AuthException(AuthErrorKind.refused));
      await expectLater(
        c.call((_) async => 1),
        _planner(PlannerErrorKind.signedOut),
      );
      expect(c.status, AccountStatus.signedOut);
      expect(c.wasSignedOut, isTrue);
      expect(store.kept, isNull);

      await c.sendCode('ana@example.com');
      auth.verifies.add(session(3));
      await c.verifyCode('12345678');
      expect(c.wasSignedOut, isFalse);
    });

    test('trouble on the way does not sign anyone out', () async {
      for (final (kind, seen) in [
        (AuthErrorKind.network, PlannerErrorKind.network),
        (AuthErrorKind.unavailable, PlannerErrorKind.unavailable),
        (AuthErrorKind.tooMany, PlannerErrorKind.unavailable),
      ]) {
        final c = await signedIn(lasts: Duration.zero);
        auth.refreshes.add(AuthException(kind));
        await expectLater(c.call((_) async => 1), _planner(seen));
        expect(c.status, AccountStatus.signedIn);
        expect(store.kept, isNotNull);
        // And the next call tries again.
        auth.refreshes.add(session(2));
        expect(await c.call((t) async => t), 'access-2');
      }
    });
  });

  group('signing out', () {
    test('clears the phone at once, whatever the service answers', () async {
      final c = await signedIn();
      auth.signOuts.add(const AuthException(AuthErrorKind.network));
      final done = c.signOut();
      expect(c.status, AccountStatus.signedOut);
      expect(c.wasSignedOut, isFalse);
      await done;
      expect(store.kept, isNull);
      expect(auth.calls, ['sign out access-1']);
    });

    test('an answer that lands afterwards is dropped', () async {
      final c = await signedIn();
      final answer = Completer<String>();
      final call = c.call((_) => answer.future);
      final dropped = expectLater(call, _planner(PlannerErrorKind.signedOut));
      await c.signOut();
      answer.complete('late');
      await dropped;
    });

    test('a refresh that lands afterwards does not sign back in', () async {
      final c = await signedIn(lasts: Duration.zero);
      final refreshed = Completer<AuthSession>();
      auth.refreshes.add(refreshed.future);
      final dropped = expectLater(
        c.call((_) async => 1),
        _planner(PlannerErrorKind.signedOut),
      );
      await Future<void>.delayed(Duration.zero);
      await c.signOut();
      refreshed.complete(session(2));
      await dropped;
      expect(c.status, AccountStatus.signedOut);
      expect(store.kept, isNull);
    });

    test('a slow write of an old session cannot outlive it', () async {
      final c = controller();
      await c.restore();
      await c.sendCode('ana@example.com');
      auth.verifies.add(session(1));
      final writing = Completer<void>();
      store.delay = writing.future;
      final verified = c.verifyCode('12345678');
      await Future<void>.delayed(Duration.zero);
      expect(c.status, AccountStatus.signedIn);
      final out = c.signOut();
      writing.complete();
      await Future.wait([verified, out]);
      expect(store.kept, isNull);
    });

    test('a deleted account is forgotten without a sign-out call', () async {
      final c = await signedIn();
      await c.forget();
      expect(c.status, AccountStatus.signedOut);
      expect(c.wasSignedOut, isFalse);
      expect(store.kept, isNull);
      expect(auth.calls, isEmpty);
    });
  });

  test('nothing is announced after it is disposed', () async {
    store.kept = session(1);
    final c = AccountController(auth, store);
    final restored = c.restore();
    c.dispose();
    await restored;
  });
}
