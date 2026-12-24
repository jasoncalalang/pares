import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:http/http.dart' as http;

import '../http_exchange.dart';
import 'auth.dart';

/// [AuthService] over Supabase Auth's REST API. Only the four calls the app
/// needs, so it does without the Supabase SDK.
class SupabaseAuth implements AuthService {
  SupabaseAuth(
    this.url, {
    required this.apiKey,
    http.Client? client,
    this.requestTimeout = const Duration(seconds: 20),
  }) : _client = client ?? http.Client();

  /// The service's root, like `https://<project>.supabase.co/auth/v1`.
  final Uri url;

  /// The project's publishable key. It ships in the app: it names the
  /// project and proves nothing about the caller.
  final String apiKey;

  final Duration requestTimeout;
  final http.Client _client;

  @override
  Future<void> sendCode(String email) async {
    await _post(
      'otp',
      body: {'email': email, 'create_user': true},
      onRefusal: AuthErrorKind.badEmail,
    );
  }

  @override
  Future<AuthSession> verifyCode(String email, String code) async => _session(
    await _post(
      'verify',
      body: {'type': 'email', 'email': email, 'token': code},
      onRefusal: AuthErrorKind.badCode,
    ),
  );

  @override
  Future<AuthSession> refresh(String refreshToken) async => _session(
    await _post(
      'token',
      query: {'grant_type': 'refresh_token'},
      body: {'refresh_token': refreshToken},
      onRefusal: AuthErrorKind.refused,
    ),
  );

  @override
  Future<void> signOut(String accessToken) async {
    await _post(
      'logout',
      query: {'scope': 'local'},
      signIn: accessToken,
      onRefusal: AuthErrorKind.refused,
    );
  }

  void close() => _client.close();

  /// [onRefusal] is what a 400 or 403 means for this call.
  Future<Object?> _post(
    String path, {
    Map<String, String>? query,
    Map<String, Object?>? body,
    String? signIn,
    required AuthErrorKind onRefusal,
  }) async {
    final request = http.Request(
      'POST',
      url.replace(
        pathSegments: [...url.pathSegments.where((s) => s.isNotEmpty), path],
        queryParameters: query,
      ),
    );
    request.headers['apikey'] = apiKey;
    if (signIn != null) request.headers['Authorization'] = 'Bearer $signIn';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.body = jsonEncode(body);
    }

    final response = await exchange(_client, request, requestTimeout);
    if (response == null) throw const AuthException(AuthErrorKind.network);
    final status = response.statusCode;
    if (status >= 200 && status < 300) return jsonBody(response);
    throw AuthException(switch (status) {
      400 || 403 => onRefusal,
      429 => AuthErrorKind.tooMany,
      _ => AuthErrorKind.unavailable,
    });
  }

  /// Timed from `expires_in` on this phone's clock, not `expires_at` on the
  /// server's: the two can be far apart.
  AuthSession _session(Object? json) {
    if (json
        case {
          'access_token': final String accessToken,
          'refresh_token': final String refreshToken,
          'expires_in': final int expiresIn,
          'user': {'id': final String userId, 'email': final String email},
        }
        when accessToken.isNotEmpty && refreshToken.isNotEmpty) {
      return AuthSession(
        accessToken: accessToken,
        refreshToken: refreshToken,
        userId: userId,
        email: email,
        expiresAt: clock.now().add(Duration(seconds: expiresIn)),
      );
    }
    throw const AuthException(AuthErrorKind.unavailable);
  }
}
