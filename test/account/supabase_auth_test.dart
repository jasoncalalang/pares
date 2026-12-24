import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mealpal_ph/mealpal_ph.dart';
import 'package:test/test.dart';

/// What Supabase Auth v2.200.0 answered to these calls on 2026-12-24.
const _session = {
  'access_token': 'access-1',
  'token_type': 'bearer',
  'expires_in': 3600,
  'expires_at': 1798101566,
  'refresh_token': 'refresh-1',
  'user': {
    'id': '693d3a76-9982-4253-8390-5a6834eb25bf',
    'email': 'ana@example.com',
  },
};

Map<String, Object> _refusal(int code, String error) => {
  'code': code,
  'error_code': error,
  'msg': 'Words for a developer.',
};

(SupabaseAuth, List<http.Request>) _answering(int status, Object? body) {
  final seen = <http.Request>[];
  final auth = SupabaseAuth(
    Uri.parse('http://host:54321/auth/v1'),
    apiKey: 'sb_publishable_x',
    client: MockClient((r) async {
      seen.add(r);
      return http.Response(body == null ? '' : jsonEncode(body), status);
    }),
  );
  return (auth, seen);
}

Matcher _error(AuthErrorKind kind) =>
    throwsA(isA<AuthException>().having((e) => e.kind, 'kind', kind));

void main() {
  test('asks for a code, making the account if there is none', () async {
    final (auth, seen) = _answering(200, <String, Object>{});
    await auth.sendCode('ana@example.com');
    final r = seen.single;
    expect('${r.method} ${r.url}', 'POST http://host:54321/auth/v1/otp');
    expect(r.headers['apikey'], 'sb_publishable_x');
    // The key says which project this is, not who is calling.
    expect(r.headers['Authorization'], isNull);
    expect(jsonDecode(r.body), {
      'email': 'ana@example.com',
      'create_user': true,
    });
  });

  test('trades the code for a session timed on this phone\'s clock', () async {
    final now = DateTime.utc(2020, 1, 1);
    final (auth, seen) = _answering(200, _session);
    final session = await withClock(
      Clock.fixed(now),
      () => auth.verifyCode('ana@example.com', '12345678'),
    );
    expect(seen.single.url.path, '/auth/v1/verify');
    expect(jsonDecode(seen.single.body), {
      'type': 'email',
      'email': 'ana@example.com',
      'token': '12345678',
    });
    expect(session.accessToken, 'access-1');
    expect(session.refreshToken, 'refresh-1');
    expect(session.userId, '693d3a76-9982-4253-8390-5a6834eb25bf');
    expect(session.email, 'ana@example.com');
    // Not expires_at: a phone's clock can be years from the server's.
    expect(session.expiresAt, now.add(const Duration(hours: 1)));
  });

  test('refreshes with the refresh token alone', () async {
    final (auth, seen) = _answering(200, _session);
    expect((await auth.refresh('refresh-0')).refreshToken, 'refresh-1');
    expect(
      seen.single.url.toString(),
      'http://host:54321/auth/v1/token?grant_type=refresh_token',
    );
    expect(jsonDecode(seen.single.body), {'refresh_token': 'refresh-0'});
    expect(seen.single.headers['Authorization'], isNull);
  });

  test('signs out this phone only', () async {
    final (auth, seen) = _answering(204, null);
    await auth.signOut('access-1');
    expect(
      seen.single.url.toString(),
      'http://host:54321/auth/v1/logout?scope=local',
    );
    expect(seen.single.headers['Authorization'], 'Bearer access-1');
  });

  test('a refusal says what the person can do about it', () async {
    Future<void> check(
      int status,
      String error,
      Future<Object?> Function(SupabaseAuth) call,
      AuthErrorKind kind,
    ) async {
      final (auth, _) = _answering(status, _refusal(status, error));
      await expectLater(call(auth), _error(kind), reason: '$status $error');
    }

    Future<Object?> send(SupabaseAuth a) async {
      await a.sendCode('ana@');
      return null;
    }

    Future<Object?> verify(SupabaseAuth a) => a.verifyCode('a@b.c', '1');
    Future<Object?> refresh(SupabaseAuth a) => a.refresh('old');

    await check(400, 'validation_failed', send, AuthErrorKind.badEmail);
    await check(400, 'email_address_invalid', send, AuthErrorKind.badEmail);
    await check(429, 'over_email_send_rate_limit', send, AuthErrorKind.tooMany);
    await check(500, 'unexpected_failure', send, AuthErrorKind.unavailable);
    await check(422, 'otp_disabled', send, AuthErrorKind.unavailable);
    await check(403, 'otp_expired', verify, AuthErrorKind.badCode);
    await check(400, 'validation_failed', verify, AuthErrorKind.badCode);
    await check(429, 'over_request_rate_limit', verify, AuthErrorKind.tooMany);
    await check(503, 'x', verify, AuthErrorKind.unavailable);
    await check(400, 'refresh_token_not_found', refresh, AuthErrorKind.refused);
    await check(403, 'user_banned', refresh, AuthErrorKind.refused);
    // Not the person's doing, so none of these may sign them out.
    await check(401, 'no_authorization', refresh, AuthErrorKind.unavailable);
    await check(429, 'over_request_rate_limit', refresh, AuthErrorKind.tooMany);
    await check(500, 'unexpected_failure', refresh, AuthErrorKind.unavailable);
  });

  test(
    'an answer that is not a session is unavailable, not a sign-in',
    () async {
      for (final body in <Object?>[
        null,
        <Object>[],
        {..._session, 'access_token': null},
        {..._session, 'refresh_token': ''},
        {..._session, 'expires_in': 'soon'},
        {..._session, 'user': null},
        {
          ..._session,
          'user': {'id': 'x'},
        },
      ]) {
        final (auth, _) = _answering(200, body);
        await expectLater(
          auth.refresh('r'),
          _error(AuthErrorKind.unavailable),
          reason: '$body',
        );
      }
    },
  );

  test('no connection is a network error; a bug is not', () async {
    SupabaseAuth failing(Object error) => SupabaseAuth(
      Uri.parse('http://host/auth/v1'),
      apiKey: 'k',
      client: MockClient((_) => throw error),
    );
    await expectLater(
      failing(const SocketException('down')).sendCode('a@b.c'),
      _error(AuthErrorKind.network),
    );
    await expectLater(
      failing(StateError('bug')).sendCode('a@b.c'),
      throwsStateError,
    );
  });

  test('a session survives being written down and read back', () {
    final session = AuthSession(
      accessToken: 'a',
      refreshToken: 'r',
      userId: 'u',
      email: 'ana@example.com',
      expiresAt: DateTime.utc(2026, 12, 24, 9),
    );
    final back = AuthSession.fromJson(jsonDecode(jsonEncode(session.toJson())));
    expect(back!.toJson(), session.toJson());
    expect(back.expiresAt, session.expiresAt);
    // Anything else in storage reads as signed out.
    for (final junk in [
      null,
      7,
      <String, Object>{},
      {...session.toJson(), 'expiresAt': 'x'},
    ]) {
      expect(AuthSession.fromJson(junk), isNull, reason: '$junk');
    }
  });
}
