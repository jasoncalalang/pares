import 'dart:async';

import 'package:clock/clock.dart';
import 'package:mealpal_ph/data/sample_week.dart';
import 'package:mealpal_ph/mealpal_ph.dart';

/// Answers from a queue: a value, an exception, or a Future of either. With
/// nothing queued it falls back to [orElse].
class Replies<T> {
  final _queue = <Object?>[];

  void add(Object? reply) => _queue.add(reply);

  Future<T> next([T Function()? orElse]) async {
    final reply = _queue.isEmpty ? orElse!() : _queue.removeAt(0);
    final value = reply is Future ? await reply : reply;
    if (value is Exception) throw value;
    return value as T;
  }
}

/// Session number [n] of [user]: access-n, refresh-n, good for an hour.
AuthSession session(int n, {String user = 'ana', Duration? lasts}) =>
    AuthSession(
      accessToken: 'access-$n',
      refreshToken: 'refresh-$n',
      userId: user,
      email: '$user@example.com',
      expiresAt: clock.now().add(lasts ?? const Duration(hours: 1)),
    );

class FakeAuth implements AuthService {
  final calls = <String>[];
  final sends = Replies<void>();
  final verifies = Replies<AuthSession>();
  final refreshes = Replies<AuthSession>();
  final signOuts = Replies<void>();

  @override
  Future<void> sendCode(String email) {
    calls.add('send $email');
    return sends.next(() {});
  }

  @override
  Future<AuthSession> verifyCode(String email, String code) {
    calls.add('verify $email $code');
    return verifies.next();
  }

  @override
  Future<AuthSession> refresh(String refreshToken) {
    calls.add('refresh $refreshToken');
    return refreshes.next();
  }

  @override
  Future<void> signOut(String accessToken) {
    calls.add('sign out $accessToken');
    return signOuts.next(() {});
  }
}

/// A phone's storage. [broken] makes every use of it throw.
class FakeStore implements SessionStore {
  FakeStore([this.kept]);

  AuthSession? kept;
  bool broken = false;
  Future<void>? delay;

  Future<T> _do<T>(T Function() run) async {
    await delay;
    if (broken) throw Exception('keystore');
    return run();
  }

  @override
  Future<AuthSession?> read() => _do(() => kept);

  @override
  Future<void> write(AuthSession session) => _do(() => kept = session);

  @override
  Future<void> clear() => _do(() => kept = null);
}

final savedBrief = PlanBrief(
  targetKcal: 1800,
  budgetPhp: 3000,
  goal: Goal.lose,
  storeIds: ['palengke'],
);

SavedWeek savedWeek(String planId, {List<DayPlan>? week}) => SavedWeek(
  planId: planId,
  savedAt: DateTime.utc(2026, 12, 27, 4),
  brief: savedBrief,
  week: week ?? sampleWeek(),
);

/// The server's saved weeks, one list per access token's person.
class FakeSavedWeeks implements SavedWeeks {
  final calls = <String>[];
  final lists = Replies<List<SavedWeekSummary>>();
  final reads = Replies<SavedWeek>();
  final saves = Replies<SavedWeek>();
  final removes = Replies<void>();
  final deletes = Replies<void>();

  @override
  Future<List<SavedWeekSummary>> list(String accessToken) {
    calls.add('list $accessToken');
    return lists.next(() => const []);
  }

  @override
  Future<SavedWeek> read(String accessToken, String planId) {
    calls.add('read $planId $accessToken');
    return reads.next(() => savedWeek(planId));
  }

  @override
  Future<SavedWeek> save(String accessToken, String planId) {
    calls.add('save $planId $accessToken');
    return saves.next(() => savedWeek(planId));
  }

  @override
  Future<void> remove(String accessToken, String planId) {
    calls.add('remove $planId $accessToken');
    return removes.next(() {});
  }

  @override
  Future<void> deleteAccount(String accessToken) {
    calls.add('delete $accessToken');
    return deletes.next(() {});
  }
}

PlannerException refusal(PlannerErrorKind kind) => PlannerException(kind);

/// Someone signed in, over fakes.
class SignedIn {
  SignedIn._(this.auth, this.store, this.weeks);

  final FakeAuth auth;
  final FakeStore store;
  final FakeSavedWeeks weeks;
}

SignedIn signedInFakes() =>
    SignedIn._(FakeAuth(), FakeStore(session(1)), FakeSavedWeeks());
