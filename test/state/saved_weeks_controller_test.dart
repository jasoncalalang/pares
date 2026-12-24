import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mealpal_ph/mealpal_ph.dart';
import 'package:mealpal_ph/state/account_controller.dart';
import 'package:mealpal_ph/state/saved_weeks_controller.dart';

import 'fakes.dart';

void main() {
  late SignedIn fakes;
  late AccountController account;
  late SavedWeeksController weeks;

  setUp(() async {
    fakes = signedInFakes();
    account = AccountController(fakes.auth, fakes.store);
    weeks = SavedWeeksController(account, fakes.weeks);
    await account.restore();
  });

  tearDown(() {
    weeks.dispose();
    account.dispose();
  });

  Future<void> signInAs(String user) async {
    await account.sendCode('$user@example.com');
    fakes.auth.verifies.add(session(9, user: user));
    await account.verifyCode('12345678');
  }

  group('the list', () {
    test('is loading, then the weeks', () async {
      fakes.weeks.lists.add([savedWeek('p1')]);
      final loading = weeks.load();
      expect(weeks.loading, isTrue);
      expect(weeks.weeks, isNull);
      await loading;
      expect(weeks.loading, isFalse);
      expect(weeks.weeks!.single.planId, 'p1');
      expect(weeks.failure, isNull);
    });

    test('a failure is said, and a second try clears it', () async {
      fakes.weeks.lists.add(refusal(PlannerErrorKind.network));
      await weeks.load();
      expect(
        weeks.failure,
        'Could not load your weeks. Check your connection and try again.',
      );
      final again = weeks.load();
      expect(weeks.failure, isNull);
      await again;
      expect(weeks.weeks, isEmpty);
    });

    test('a week it lists is known to be saved', () async {
      expect(weeks.stateOf('p1'), SaveState.unsaved);
      fakes.weeks.lists.add([savedWeek('p1')]);
      await weeks.load();
      expect(weeks.stateOf('p1'), SaveState.saved);
    });

    test('someone else signing in starts from nothing', () async {
      fakes.weeks.lists.add([savedWeek('p1')]);
      await weeks.load();
      await account.signOut();
      expect(weeks.weeks, isNull);
      expect(weeks.stateOf('p1'), SaveState.unsaved);
      await signInAs('ben');
      expect(weeks.weeks, isNull);
    });

    test('an answer for the person before is dropped', () async {
      final answer = Completer<List<SavedWeekSummary>>();
      fakes.weeks.lists.add(answer.future);
      final loading = weeks.load();
      await Future<void>.delayed(Duration.zero);
      await account.signOut();
      await signInAs('ben');
      answer.complete([savedWeek('p1')]);
      await loading;
      expect(weeks.weeks, isNull);
      expect(weeks.loading, isFalse);
      expect(weeks.failure, isNull);
    });
  });

  group('saving', () {
    test('goes from unsaved through saving to saved', () async {
      final saving = weeks.save('p1');
      expect(weeks.stateOf('p1'), SaveState.saving);
      expect(weeks.stateOf('p2'), SaveState.unsaved);
      await saving;
      expect(weeks.stateOf('p1'), SaveState.saved);
      expect(fakes.weeks.calls, ['save p1 access-1']);
    });

    SavedWeek savedOn(String id, int day) => SavedWeek(
      planId: id,
      savedAt: DateTime.utc(2026, 12, day),
      brief: savedBrief,
      week: const [],
    );

    test('puts the week in the list, in its place, once', () async {
      fakes.weeks.lists.add([savedOn('new', 27), savedOn('old', 20)]);
      await weeks.load();
      fakes.weeks.saves.add(savedOn('mid', 24));
      await weeks.save('mid');
      expect([for (final w in weeks.weeks!) w.planId], ['new', 'mid', 'old']);
      fakes.weeks.saves.add(savedOn('mid', 24));
      await weeks.save('mid');
      expect([for (final w in weeks.weeks!) w.planId], ['new', 'mid', 'old']);
    });

    test('before the list has loaded there is none to add to', () async {
      await weeks.save('p1');
      expect(weeks.weeks, isNull);
    });

    test('the last of two saves decides what is said', () async {
      final first = Completer<Object?>();
      fakes.weeks.saves
        ..add(first.future)
        ..add(savedWeek('p1'));
      final one = weeks.save('p1');
      final two = weeks.save('p1');
      first.complete(refusal(PlannerErrorKind.network));
      await one;
      expect(weeks.stateOf('p1'), SaveState.saving);
      expect(weeks.saveFailureOf('p1'), isNull);
      await two;
      expect(weeks.stateOf('p1'), SaveState.saved);
      expect(weeks.saveFailureOf('p1'), isNull);
    });

    test('the list does not call a week saved whose last save failed, until '
        'the saved copy is opened', () async {
      await weeks.save('p1');
      fakes.weeks.saves.add(refusal(PlannerErrorKind.network));
      weeks.weekChanged('p1');
      await pumpEventQueue();
      expect(weeks.stateOf('p1'), SaveState.unsaved);
      fakes.weeks.lists.add([savedWeek('p1')]);
      await weeks.load();
      expect(weeks.stateOf('p1'), SaveState.unsaved);
      expect(weeks.saveFailureOf('p1'), isNotNull);
      await weeks.open('p1');
      expect(weeks.stateOf('p1'), SaveState.saved);
      expect(weeks.saveFailureOf('p1'), isNull);
    });

    test('a plan that is gone is passed on, and only then', () async {
      final gone = <String>[];
      weeks.onPlanGone = gone.add;
      fakes.weeks.saves
        ..add(refusal(PlannerErrorKind.network))
        ..add(refusal(PlannerErrorKind.notFound));
      await weeks.save('p1');
      expect(gone, isEmpty);
      await weeks.save('p1');
      expect(gone, ['p1']);
      expect(
        weeks.saveFailureOf('p1'),
        'The planner no longer has this week, so it cannot be saved. Go back '
        'and build it again to save it.',
      );
    });

    test('a refusal goes back to unsaved and says why', () async {
      for (final (kind, copy) in [
        (
          PlannerErrorKind.network,
          'Could not save this week. Check your connection and try again.',
        ),
        (
          PlannerErrorKind.busy,
          'This week is still being changed. Save it again in a moment.',
        ),
        (
          PlannerErrorKind.notFound,
          'The planner no longer has this week, so it cannot be saved. Go '
              'back and build it again to save it.',
        ),
        (
          PlannerErrorKind.unavailable,
          'Could not save this week right now. Try again in a minute.',
        ),
      ]) {
        fakes.weeks.saves.add(refusal(kind));
        await weeks.save('p1');
        expect(weeks.stateOf('p1'), SaveState.unsaved);
        expect(weeks.saveFailureOf('p1'), copy);
        expect(weeks.saveFailureOf('p2'), isNull);
      }
      final again = weeks.save('p1');
      expect(weeks.saveFailureOf('p1'), isNull);
      await again;
    });

    test('only a saved week is saved again when it changes', () async {
      weeks.weekChanged('p1');
      await Future<void>.delayed(Duration.zero);
      expect(fakes.weeks.calls, isEmpty);

      await weeks.save('p1');
      weeks.weekChanged('p1');
      expect(weeks.stateOf('p1'), SaveState.saving);
      await Future<void>.delayed(Duration.zero);
      expect(fakes.weeks.calls, hasLength(2));
      expect(weeks.stateOf('p1'), SaveState.saved);
    });

    test('a change during a save is saved after it, not beside it', () async {
      final first = Completer<SavedWeek>();
      fakes.weeks.saves.add(first.future);
      final saving = weeks.save('p1');
      await Future<void>.delayed(Duration.zero);
      weeks.weekChanged('p1');
      await Future<void>.delayed(Duration.zero);
      expect(fakes.weeks.calls, hasLength(1));
      first.complete(savedWeek('p1'));
      await saving;
      await Future<void>.delayed(Duration.zero);
      expect(fakes.weeks.calls, hasLength(2));
      expect(weeks.stateOf('p1'), SaveState.saved);
    });

    test('a change that could not be saved offers Save week again', () async {
      await weeks.save('p1');
      fakes.weeks.saves.add(refusal(PlannerErrorKind.network));
      weeks.weekChanged('p1');
      await Future<void>.delayed(Duration.zero);
      expect(weeks.stateOf('p1'), SaveState.unsaved);
      expect(weeks.saveFailureOf('p1'), isNotNull);
    });

    test('a sign-in that ran out is said where the week was saved', () async {
      fakes.weeks.saves.add(refusal(PlannerErrorKind.signedOut));
      fakes.auth.refreshes.add(const AuthException(AuthErrorKind.refused));
      await weeks.save('p1');
      expect(account.status, AccountStatus.signedOut);
      expect(weeks.stateOf('p1'), SaveState.unsaved);
      expect(
        weeks.saveFailureOf('p1'),
        'You were signed out. Sign in again to save this week.',
      );
      await signInAs('ana');
      expect(weeks.saveFailureOf('p1'), isNull);
    });

    test('a save that lands after sign-out marks nothing', () async {
      final answer = Completer<SavedWeek>();
      fakes.weeks.saves.add(answer.future);
      final saving = weeks.save('p1');
      await Future<void>.delayed(Duration.zero);
      await account.signOut();
      answer.complete(savedWeek('p1'));
      await saving;
      expect(weeks.stateOf('p1'), SaveState.unsaved);
      expect(weeks.saveFailureOf('p1'), isNull);
    });
  });

  group('removing', () {
    setUp(() async {
      fakes.weeks.lists.add([savedWeek('p1'), savedWeek('p2')]);
      await weeks.load();
    });

    test('takes the week off the list and its mark with it', () async {
      expect(await weeks.remove('p1'), isNull);
      expect([for (final w in weeks.weeks!) w.planId], ['p2']);
      expect(weeks.stateOf('p1'), SaveState.unsaved);
    });

    test('a swap that lands while it goes does not bring it back', () async {
      final gone = Completer<void>();
      fakes.weeks.removes.add(gone.future);
      final removing = weeks.remove('p1');
      weeks.weekChanged('p1');
      gone.complete();
      await removing;
      await Future<void>.delayed(Duration.zero);
      expect(fakes.weeks.calls, isNot(contains(startsWith('save'))));
    });

    test('waits for a save in flight, so the save cannot undo it', () async {
      final saved = Completer<SavedWeek>();
      fakes.weeks.saves.add(saved.future);
      weeks.weekChanged('p1');
      final removing = weeks.remove('p1');
      await Future<void>.delayed(Duration.zero);
      expect(fakes.weeks.calls.last, startsWith('save p1'));
      saved.complete(savedWeek('p1'));
      await removing;
      expect(fakes.weeks.calls.last, startsWith('remove p1'));
      expect(weeks.stateOf('p1'), SaveState.unsaved);
    });

    test('a failure keeps the week and says so', () async {
      fakes.weeks.removes.add(refusal(PlannerErrorKind.network));
      expect(
        await weeks.remove('p1'),
        'Could not remove that week. Check your connection and try again.',
      );
      expect(weeks.weeks, hasLength(2));
      expect(weeks.stateOf('p1'), SaveState.saved);
    });
  });

  group('opening', () {
    test('reads the week and knows it is saved', () async {
      final (week, failure) = await weeks.open('p1');
      expect(week!.planId, 'p1');
      expect(failure, isNull);
      expect(weeks.stateOf('p1'), SaveState.saved);
    });

    test('a week removed on another phone leaves the list', () async {
      fakes.weeks.lists.add([savedWeek('p1')]);
      await weeks.load();
      fakes.weeks.reads.add(refusal(PlannerErrorKind.notFound));
      final (week, failure) = await weeks.open('p1');
      expect(week, isNull);
      expect(failure, 'That week is no longer saved.');
      expect(weeks.weeks, isEmpty);
    });

    test('a failure keeps the list', () async {
      fakes.weeks.lists.add([savedWeek('p1')]);
      await weeks.load();
      fakes.weeks.reads.add(refusal(PlannerErrorKind.unavailable));
      final (week, failure) = await weeks.open('p1');
      expect(week, isNull);
      expect(
        failure,
        'Could not open that week right now. Try again in a minute.',
      );
      expect(weeks.weeks, hasLength(1));
    });
  });

  group('deleting the account', () {
    test('signs out without asking a sign-in that is gone', () async {
      expect(await weeks.deleteAccount(), isNull);
      expect(fakes.weeks.calls, ['delete access-1']);
      expect(account.status, AccountStatus.signedOut);
      expect(account.wasSignedOut, isFalse);
      expect(fakes.auth.calls, isEmpty);
      expect(fakes.store.kept, isNull);
    });

    test('a failure keeps everything and says so', () async {
      fakes.weeks.deletes.add(refusal(PlannerErrorKind.network));
      expect(
        await weeks.deleteAccount(),
        'Could not delete your account. Check your connection and try again.',
      );
      expect(account.status, AccountStatus.signedIn);
    });
  });
}
