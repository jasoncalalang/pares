import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../mealpal_ph.dart';

enum AccountStatus {
  /// Reading what the phone kept from the last run.
  restoring,
  signedOut,
  signedIn,
}

/// Who is signed in on this phone. Signs in with an emailed code, keeps the
/// session between runs, and hands its access token to calls ([call]),
/// refreshing it when it runs out.
class AccountController extends ChangeNotifier {
  AccountController(this._auth, this._store);

  /// How long an emailed code is and how long it works: `otp_length` and
  /// `otp_expiry` in server/supabase/config.jsonc.
  static const codeDigits = 8;
  static const codeLasts = Duration(minutes: 10);

  /// A token this close to running out is refreshed before it is used.
  static const _spare = Duration(seconds: 30);

  final AuthService _auth;
  final SessionStore _store;

  AccountStatus _status = AccountStatus.restoring;
  AuthSession? _session;
  bool _wasSignedOut = false;
  String? _pendingEmail;
  DateTime? _codeSentAt;

  /// Bumped when someone signs in or out. Work that finds its number stale
  /// drops its answer: it belongs to a session that is over.
  int _generation = 0;
  Future<void>? _refreshing;
  Future<void> _storing = Future.value();
  bool _disposed = false;

  AccountStatus get status => _status;

  bool get isSignedIn => _session != null;

  String? get email => _session?.email;

  String? get userId => _session?.userId;

  /// The service ended the session; no one asked to sign out here.
  bool get wasSignedOut => _wasSignedOut;

  /// Where a code was sent and not used yet. Kept here, not in the sheet, so
  /// that leaving for the mail app and closing the sheet loses nothing.
  String? get pendingEmail => _pendingEmail;

  DateTime? get codeSentAt => _codeSentAt;

  /// A code was sent, and it is not too old to use.
  bool get codeIsWaiting {
    final sent = _codeSentAt;
    return sent != null && clock.now().isBefore(sent.add(codeLasts));
  }

  Future<void> restore() async {
    final gen = _generation;
    AuthSession? kept;
    try {
      kept = await _store.read();
    } on Exception {
      // Storage that cannot be read is the same as none: sign in again.
    }
    if (gen != _generation) return;
    _session = kept;
    _status = kept == null ? AccountStatus.signedOut : AccountStatus.signedIn;
    notifyListeners();
  }

  /// Emails a code. Throws an [AuthException].
  Future<void> sendCode(String email) async {
    await _auth.sendCode(email);
    _pendingEmail = email;
    _codeSentAt = clock.now();
    notifyListeners();
  }

  /// Signs in with the code sent to [pendingEmail]. Throws an
  /// [AuthException].
  Future<void> verifyCode(String code) async {
    final session = await _auth.verifyCode(_pendingEmail!, code);
    _generation++;
    _refreshing = null;
    _wasSignedOut = false;
    _pendingEmail = null;
    _codeSentAt = null;
    await _keep(session);
  }

  void forgetCode() {
    _pendingEmail = null;
    _codeSentAt = null;
    notifyListeners();
  }

  /// Signs out here first, so it works without a connection, then tells the
  /// service.
  Future<void> signOut() async {
    final session = _session;
    if (session == null) return;
    final cleared = forget();
    try {
      await _auth.signOut(session.accessToken);
    } on AuthException {
      // The phone has already let go of the session.
    }
    await cleared;
  }

  /// Signs out on this phone alone, for a sign-in that no longer exists.
  Future<void> forget() => _end(byService: false);

  /// Runs [run] with an access token that holds, and once more with a new
  /// one when the server refuses it. Throws a [PlannerException]: signedOut
  /// when no one is signed in, or no longer the same person.
  Future<T> call<T>(Future<T> Function(String accessToken) run) async {
    final gen = _generation;
    final session = _current(gen);
    if (!clock.now().isBefore(session.expiresAt.subtract(_spare))) {
      await _refresh();
    }
    final used = _current(gen);
    try {
      final answer = await run(used.accessToken);
      _current(gen);
      return answer;
    } on PlannerException catch (e) {
      final now = _current(gen);
      if (e.kind != PlannerErrorKind.signedOut) rethrow;
      // Another call may have refreshed while this one was on its way.
      if (identical(now, used)) await _refresh();
    }
    final answer = await run(_current(gen).accessToken);
    _current(gen);
    return answer;
  }

  /// The session of [gen], or a refusal when that one is over.
  AuthSession _current(int gen) {
    final session = _session;
    if (gen != _generation || session == null) {
      throw const PlannerException(PlannerErrorKind.signedOut);
    }
    return session;
  }

  /// One at a time: the service takes each refresh token once.
  Future<void> _refresh() {
    final running = _refreshing;
    if (running != null) return running;
    late final Future<void> mine;
    mine = _runRefresh(_generation).whenComplete(() {
      if (identical(_refreshing, mine)) _refreshing = null;
    });
    return _refreshing = mine;
  }

  Future<void> _runRefresh(int gen) async {
    final AuthSession session;
    try {
      session = await _auth.refresh(_current(gen).refreshToken);
    } on AuthException catch (e) {
      _current(gen);
      // Only a refusal ends the session. Anything else is trouble on the
      // way, and the same token may work in a minute.
      if (e.kind == AuthErrorKind.refused) {
        await _end(byService: true);
        throw const PlannerException(PlannerErrorKind.signedOut);
      }
      throw PlannerException(
        e.kind == AuthErrorKind.network
            ? PlannerErrorKind.network
            : PlannerErrorKind.unavailable,
      );
    }
    _current(gen);
    await _keep(session);
  }

  Future<void> _keep(AuthSession session) {
    _session = session;
    _status = AccountStatus.signedIn;
    notifyListeners();
    return _inStorage(() => _store.write(session));
  }

  Future<void> _end({required bool byService}) {
    _generation++;
    _refreshing = null;
    _session = null;
    _status = AccountStatus.signedOut;
    _wasSignedOut = byService;
    notifyListeners();
    return _inStorage(_store.clear);
  }

  /// In order, so that a slow write cannot land after the clear that follows
  /// it. A phone that cannot store is signed in until the app closes.
  Future<void> _inStorage(Future<void> Function() change) =>
      _storing = _storing.then((_) async {
        try {
          await change();
        } on Exception {
          // Nothing to tell the person: they are signed in, or out.
        }
      });

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
