import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mealpal_ph/app.dart';
import 'package:mealpal_ph/data/sample_planner.dart';
import 'package:mealpal_ph/data/sample_week.dart';
import 'package:mealpal_ph/mealpal_ph.dart';
import 'package:mealpal_ph/widgets/widgets.dart';

import 'helpers.dart';
import 'state/fakes.dart';

/// The app with accounts, from the outside: what a person taps and sees.
void main() {
  group('accountsFor', () {
    Accounts? build({
      String server = 'http://192.168.42.202:8090',
      String url = 'http://192.168.42.202:54321/auth/v1',
      String key = 'sb_publishable_x',
      bool release = false,
    }) => accountsFor(
      serverUrl: server,
      authUrl: url,
      authKey: key,
      release: release,
    );

    test('needs the server and the sign-in service', () {
      expect(build(), isNotNull);
      expect(build(url: '', key: ''), isNull);
      expect(build(server: '', url: '', key: ''), isNull);
    });

    test('a half-made build says what is missing', () {
      expect(() => build(url: ''), throwsArgumentError);
      expect(() => build(key: ''), throwsArgumentError);
      expect(() => build(server: ''), throwsArgumentError);
    });

    test('the project address alone is not the sign-in service', () {
      expect(
        () => build(url: 'http://192.168.42.202:54321'),
        throwsA(
          isA<ArgumentError>().having(
            (e) => '$e',
            'message',
            contains('/auth/v1'),
          ),
        ),
      );
    });

    test('a release build refuses a sign-in service that is not https', () {
      const server = 'https://x.run.app';
      expect(() => build(server: server, release: true), throwsArgumentError);
      expect(
        build(
          server: server,
          url: 'https://x.supabase.co/auth/v1',
          release: true,
        ),
        isNotNull,
      );
    });
  });

  late FakeAuth auth;
  late FakeStore store;
  late FakeSavedWeeks weeks;
  late _Planner planner;

  Future<void> pump(WidgetTester tester, {bool signedIn = false}) async {
    await phone(tester);
    auth = FakeAuth();
    store = FakeStore(signedIn ? session(1) : null);
    weeks = FakeSavedWeeks();
    planner = _Planner();
    await tester.pumpWidget(
      MealPalApp(
        planner: planner,
        accounts: Accounts(auth: auth, weeks: weeks, store: store),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> signIn(
    WidgetTester tester, {
    int n = 1,
    String user = 'ana',
  }) async {
    await tester.enterText(find.byType(TextField), '$user@example.com');
    await tester.pump();
    await tap(tester, 'Send code');
    auth.verifies.add(session(n, user: user));
    await tester.enterText(find.byType(TextField), '12345678');
    await tester.pump();
    await tap(tester, 'Sign in');
  }

  Future<void> toWeek(WidgetTester tester) async {
    await tap(tester, 'Find my calorie target');
    await tap(tester, 'Compute my target');
    await tap(tester, 'Next: where you shop');
    await tap(tester, 'Build my plan (2)');
  }

  SavedWeekSummary summary(String id) => SavedWeekSummary(
    planId: id,
    savedAt: DateTime.now().toUtc(),
    brief: savedBrief,
  );

  Future<void> openSaved(WidgetTester tester, String id) async {
    weeks.lists.add([summary(id)]);
    await tap(tester, 'Your weeks');
    await tap(tester, 'Open week');
  }

  testWidgets('signing in on Welcome goes to the weeks, and the phone keeps '
      'the session', (tester) async {
    await pump(tester);
    await tap(tester, 'Continue with email');
    await signIn(tester);
    expect(find.text('Your weeks'), findsOneWidget);
    expect(find.text('No saved weeks yet'), findsOneWidget);
    expect(store.kept!.accessToken, 'access-1');
    await tap(tester, 'WELCOME');
    expect(find.text('Signed in as ana@example.com'), findsOneWidget);
  });

  testWidgets('Save week signs in first when it has to, then saves', (
    tester,
  ) async {
    await pump(tester);
    await toWeek(tester);
    await tap(tester, 'Save week');
    // Closing the sheet saves nothing.
    await tester.tapAt(const Offset(195, 20));
    await tester.pumpAndSettle();
    expect(weeks.calls, isEmpty);
    expect(find.text('Save week'), findsOneWidget);

    await tap(tester, 'Save week');
    await signIn(tester);
    expect(weeks.calls, ['save ${planner.ids.single} access-1']);
    expect(find.text('Saved'), findsOneWidget);
    expect(find.text('This week'), findsOneWidget);
  });

  testWidgets('an opened week has its own numbers and its own list, and '
      'leaves the plan being made alone', (tester) async {
    await pump(tester, signedIn: true);
    await toWeek(tester);
    for (final back in [
      'STORES',
      'STEP 3 OF 4',
      'STEP 2 OF 4',
      'STEP 1 OF 4',
    ]) {
      await tap(tester, back);
    }
    planner.known['old'] = savedWeek('old').week;
    await openSaved(tester, 'old');
    expect(find.text('Saved week'), findsOneWidget);
    expect(find.text('1,800 kcal/day'), findsOneWidget);
    await tap(tester, 'See grocery list');
    expect(find.text(' / ₱3,000'), findsOneWidget);
    expect(find.text('Wet market'), findsOneWidget);
    await tap(tester, 'SAVED WEEK');
    expect(find.text('Saved week'), findsOneWidget);
    await tap(tester, 'YOUR WEEKS');
    await tap(tester, 'WELCOME');

    await toWeek(tester);
    expect(find.text('This week'), findsOneWidget);
    expect(planner.ids, hasLength(1), reason: 'the same choices keep the plan');
  });

  testWidgets('the plan being made and the same week opened from Your weeks '
      'are one: a swap in one shows in the other', (tester) async {
    await pump(tester, signedIn: true);
    await toWeek(tester);
    await tap(tester, 'Save week');
    for (final back in [
      'STORES',
      'STEP 3 OF 4',
      'STEP 2 OF 4',
      'STEP 1 OF 4',
    ]) {
      await tap(tester, back);
    }
    final id = planner.ids.single;
    weeks.reads.add(
      SavedWeek(
        planId: id,
        savedAt: DateTime.now().toUtc(),
        brief: planner.briefs.single,
        week: planner.known[id]!,
      ),
    );
    await openSaved(tester, id);
    final before = tester.widget<MpMealCard>(find.byType(MpMealCard).first);
    await tester.tap(find.bySemanticsLabel('Swap breakfast'));
    await tester.pumpAndSettle();
    final after = tester.widget<MpMealCard>(find.byType(MpMealCard).first);
    expect(after.meal.name, isNot(before.meal.name));
    expect(
      weeks.calls.where((c) => c.startsWith('save')),
      hasLength(2),
      reason: 'a kept week is saved again after a swap',
    );
    await tap(tester, 'YOUR WEEKS');
    await tap(tester, 'WELCOME');
    await toWeek(tester);
    expect(
      tester.widget<MpMealCard>(find.byType(MpMealCard).first).meal.name,
      after.meal.name,
    );
    expect(planner.ids, hasLength(1));
  });

  testWidgets('a swap still running when the week is left is saved too', (
    tester,
  ) async {
    await pump(tester, signedIn: true);
    planner.known['old'] = savedWeek('old').week;
    await openSaved(tester, 'old');
    final gate = planner.gate = Completer<void>();
    await tester.tap(find.bySemanticsLabel('Swap breakfast'));
    await tester.pump();
    await tester.tap(find.text('YOUR WEEKS'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    gate.complete();
    await tester.pumpAndSettle();
    expect(weeks.calls.last, 'save old access-1');
  });

  testWidgets('signing out leaves nothing of the person behind', (
    tester,
  ) async {
    await pump(tester, signedIn: true);
    weeks.lists.add([summary('old')]);
    await tap(tester, 'Your weeks');
    await tap(tester, 'Sign out');
    expect(find.text('Find my calorie target'), findsOneWidget);
    expect(find.text('Continue with email'), findsOneWidget);
    expect(store.kept, isNull);

    await tap(tester, 'Continue with email');
    await signIn(tester, n: 9, user: 'ben');
    expect(find.text('Signed in as ben@example.com'), findsOneWidget);
    expect(find.text('No saved weeks yet'), findsOneWidget);
  });

  testWidgets('deleting the account ends at Welcome', (tester) async {
    await pump(tester, signedIn: true);
    await tap(tester, 'Your weeks');
    await tap(tester, 'Delete account');
    await tester.tap(find.widgetWithText(MpCta, 'Delete account'));
    await tester.pumpAndSettle();
    expect(weeks.calls.last, 'delete access-1');
    expect(find.text('Continue with email'), findsOneWidget);
    expect(find.text('Delete your account?'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a session the service ended closes an opened week, but not a '
      'plan being made', (tester) async {
    await pump(tester, signedIn: true);
    planner.known['old'] = savedWeek('old').week;
    await openSaved(tester, 'old');
    weeks.saves.add(refusal(PlannerErrorKind.signedOut));
    auth.refreshes.add(const AuthException(AuthErrorKind.refused));
    await tester.tap(find.bySemanticsLabel('Swap breakfast'));
    await tester.pumpAndSettle();
    expect(
      find.text('You were signed out. Sign in again to see your weeks.'),
      findsOneWidget,
    );
    expect(find.text('Saved week'), findsNothing);

    await tap(tester, 'Continue with email');
    await signIn(tester, n: 2);
    await tap(tester, 'WELCOME');
    await toWeek(tester);
    weeks.saves.add(refusal(PlannerErrorKind.signedOut));
    auth.refreshes.add(const AuthException(AuthErrorKind.refused));
    await tap(tester, 'Save week');
    expect(find.text('This week'), findsOneWidget);
    expect(
      find.text('You were signed out. Sign in again to save this week.'),
      findsOneWidget,
    );
  });

  testWidgets('a plan started from Your weeks stays too when the service ends '
      'the session', (tester) async {
    await pump(tester, signedIn: true);
    await tap(tester, 'Your weeks');
    await toWeek(tester);
    weeks.saves.add(refusal(PlannerErrorKind.signedOut));
    auth.refreshes.add(const AuthException(AuthErrorKind.refused));
    await tap(tester, 'Save week');
    expect(find.text('This week'), findsOneWidget);
    expect(
      find.text('You were signed out. Sign in again to save this week.'),
      findsOneWidget,
    );
    for (final back in [
      'STORES',
      'STEP 3 OF 4',
      'STEP 2 OF 4',
      'STEP 1 OF 4',
    ]) {
      await tap(tester, back);
    }
    expect(find.text('Your weeks'), findsNothing);
    expect(find.text('Continue with email'), findsOneWidget);
  });

  testWidgets('a week opened again while its swap runs gets the swap', (
    tester,
  ) async {
    await pump(tester, signedIn: true);
    planner.known['old'] = savedWeek('old').week;
    await openSaved(tester, 'old');
    final before = savedWeek('old').week.first.meals.first;
    planner.gate = Completer<void>();
    await tester.tap(find.bySemanticsLabel('Swap breakfast'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('YOUR WEEKS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open week'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Swapping this meal'), findsOneWidget);
    planner.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text(nextAlternative(before).name), findsOneWidget);
    expect(weeks.calls.last, 'save old access-1');
  });

  testWidgets('a plan the planner lost says what to do, and doing it helps', (
    tester,
  ) async {
    await pump(tester, signedIn: true);
    await toWeek(tester);
    weeks.saves.add(refusal(PlannerErrorKind.notFound));
    await tap(tester, 'Save week');
    expect(
      find.textContaining('To save it, go back and build it again.'),
      findsOneWidget,
    );
    await tap(tester, 'Save week');
    expect(weeks.calls, ['save plan-1 access-1']);
    await tap(tester, 'STORES');
    await tap(tester, 'Build my plan (2)');
    expect(planner.ids, ['plan-1', 'plan-2']);
    await tap(tester, 'Save week');
    expect(find.text('Saved'), findsOneWidget);
    expect(weeks.calls.last, 'save plan-2 access-1');
  });

  testWidgets('an opened week whose plan is gone stops offering what cannot '
      'be done', (tester) async {
    await pump(tester, signedIn: true);
    planner.known['old'] = savedWeek('old').week;
    await openSaved(tester, 'old');
    weeks.saves
      ..add(refusal(PlannerErrorKind.network))
      ..add(refusal(PlannerErrorKind.notFound));
    await tester.tap(find.bySemanticsLabel('Swap breakfast'));
    await tester.pumpAndSettle();
    await tap(tester, 'Save week');
    expect(
      find.text('The planner no longer has this week, so it cannot be saved.'),
      findsOneWidget,
    );
    expect(
      find.text(
        'This week can no longer be changed. Its meals and grocery list are '
        'still here.',
      ),
      findsOneWidget,
    );
    final calls = weeks.calls.length;
    await tap(tester, 'Save week');
    expect(weeks.calls, hasLength(calls));
  });

  testWidgets('someone with nothing saved starts a plan from Your weeks, and '
      'finds it there on the way back', (tester) async {
    await pump(tester, signedIn: true);
    await tap(tester, 'Your weeks');
    expect(find.text('No saved weeks yet'), findsOneWidget);
    await toWeek(tester);
    await tap(tester, 'Save week');
    for (final back in [
      'STORES',
      'STEP 3 OF 4',
      'STEP 2 OF 4',
      'STEP 1 OF 4',
    ]) {
      await tap(tester, back);
    }
    expect(find.text('Your weeks'), findsOneWidget);
    expect(find.text('No saved weeks yet'), findsNothing);
    expect(find.text('Open week'), findsOneWidget);
  });
}

/// The sample planner, knowing every plan it made and those a test adds, and
/// holding a swap until [gate].
class _Planner implements Planner {
  final _inner = SamplePlanner();
  final ids = <String>[];
  final briefs = <PlanBrief>[];
  final known = <String, List<DayPlan>>{};
  Completer<void>? gate;

  PlanSnapshot _snap(String id) {
    final week = known[id];
    if (week == null) {
      throw const PlannerException(PlannerErrorKind.notFound);
    }
    return PlanSnapshot(id: id, status: PlanStatus.ready, week: week);
  }

  @override
  Future<PlanSnapshot> start(PlanBrief brief) async {
    final snap = await _inner.start(brief);
    final id = 'plan-${ids.length + 1}';
    ids.add(id);
    briefs.add(brief);
    known[id] = snap.week!;
    return _snap(id);
  }

  @override
  Future<PlanSnapshot> fetch(String id) async => _snap(id);

  @override
  Future<PlanSnapshot> swap(
    String id,
    Weekday day,
    MealSlot slot, {
    String? note,
  }) async {
    await gate?.future;
    final week = [
      for (final d in _snap(id).week!)
        d.weekday != day
            ? d
            : DayPlan(
                weekday: d.weekday,
                meals: [
                  for (final m in d.meals)
                    m.slot == slot ? nextAlternative(m) : m,
                ],
              ),
    ];
    known[id] = week;
    return _snap(id);
  }
}
