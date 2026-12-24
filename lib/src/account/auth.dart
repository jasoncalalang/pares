/// Someone signed in on this phone: who they are, the token that proves it to
/// the server for an hour, and the one that gets the next.
class AuthSession {
  const AuthSession({
    required this.accessToken,
    required this.refreshToken,
    required this.userId,
    required this.email,
    required this.expiresAt,
  });

  final String accessToken;
  final String refreshToken;
  final String userId;
  final String email;

  /// When the access token runs out, by this phone's clock.
  final DateTime expiresAt;

  Map<String, Object?> toJson() => {
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'userId': userId,
    'email': email,
    'expiresAt': expiresAt.toUtc().toIso8601String(),
  };

  /// Reads [toJson] back; null for anything else.
  static AuthSession? fromJson(Object? json) {
    if (json case {
      'accessToken': final String accessToken,
      'refreshToken': final String refreshToken,
      'userId': final String userId,
      'email': final String email,
      'expiresAt': final String expires,
    }) {
      final expiresAt = DateTime.tryParse(expires);
      if (expiresAt == null) return null;
      return AuthSession(
        accessToken: accessToken,
        refreshToken: refreshToken,
        userId: userId,
        email: email,
        expiresAt: expiresAt,
      );
    }
    return null;
  }
}

/// Signs people in with a code sent to their email. A refusal is an
/// [AuthException].
abstract interface class AuthService {
  /// Emails a code, making the account if there is none yet.
  Future<void> sendCode(String email);

  Future<AuthSession> verifyCode(String email, String code);

  Future<AuthSession> refresh(String refreshToken);

  /// Ends this phone's session and no other.
  Future<void> signOut(String accessToken);
}

/// Where a phone keeps its [AuthSession] between runs.
abstract interface class SessionStore {
  Future<AuthSession?> read();

  Future<void> write(AuthSession session);

  Future<void> clear();
}

enum AuthErrorKind {
  /// No connection, or no answer in time.
  network,

  /// Not an address a code can go to.
  badEmail,

  /// The code is wrong, old or already used.
  badCode,

  /// Asked too often: by this person, or by everyone together.
  tooMany,

  /// The session is over; only signing in again helps.
  refused,

  /// The sign-in service failed, or answered in a way the app cannot read.
  unavailable,
}

class AuthException implements Exception {
  const AuthException(this.kind);

  final AuthErrorKind kind;

  @override
  String toString() => 'AuthException(${kind.name})';
}
