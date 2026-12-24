import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mealpal_ph/mealpal_ph.dart';
import 'package:mealpal_ph/screens/your_weeks_screen.dart';
import 'package:mealpal_ph/state/account_controller.dart';
import 'package:mealpal_ph/state/saved_weeks_controller.dart';
import 'package:mealpal_ph/widgets/widgets.dart';

import '../helpers.dart';
import '../state/fakes.dart';

SavedWeekSummary _summary(String id, DateTime at, {int kcal = 1800}) =>
    SavedWeekSummary(
      planId: id,
      savedAt: at.toUtc(),
      brief: PlanBrief(
        targetKcal: kcal,
        budgetPhp: 3000,
        goal: Goal.lose,
        storeIds: ['palengke', 'puregold'],
      ),
    );

void main() {
  late SignedIn fakes;
  late AccountController account;
  late SavedWeeksController weeks;
  final opened = <String>[];
  var starts = 0;
  final now = DateTime.now();
  final day = DateTime(now.year, 3, 27, 16, 5);

  Future<void> pump(WidgetTester tester) async {
    await phone(tester);
    fakes = signedInFakes();
    account = AccountController(fakes.auth, fakes.store);
    weeks = SavedWeeksController(account, fakes.weeks);
    addTearDown(() {
      weeks.dispose();
      account.dispose();
    });
    opened.clear();
    starts = 0;
    await account.restore();
  }

  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      host(
        YourWeeksScreen(
          account: account,
          weeks: weeks,
          onBack: () {},
          onOpen: (w) => opened.add(w.planId),
          onStart: () => starts++,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('lists each week with its day, target, budget and stores', (
    tester,
  ) async {
    await pump(tester);
    fakes.weeks.lists.add([_summary('p1', day)]);
    await show(tester);
    expect(find.text('Your weeks'), findsOneWidget);
    expect(find.text('Signed in as ana@example.com'), findsOneWidget);
    expect(find.text('Saved 27 Mar'), findsOneWidget);
    expect(find.text('1,800 kcal/day'), findsOneWidget);
    expect(find.text('≤ ₱3,000'), findsOneWidget);
    expect(find.text('Puregold, Wet market'), findsOneWidget);
    // The server sends no price, so none is shown.
    expect(find.textContaining('total'), findsNothing);
  });

  testWidgets('weeks saved on one day are told apart by the time', (
    tester,
  ) async {
    await pump(tester);
    fakes.weeks.lists.add([
      _summary('p2', day.add(const Duration(hours: 2))),
      _summary('p1', day),
      _summary('p0', day.subtract(const Duration(days: 1))),
    ]);
    await show(tester);
    expect(find.text('Saved 27 Mar, 6:05 PM'), findsOneWidget);
    expect(find.text('Saved 27 Mar, 4:05 PM'), findsOneWidget);
    expect(find.text('Saved 26 Mar'), findsOneWidget);
  });

  testWidgets('says it is loading, then why it failed, and tries again', (
    tester,
  ) async {
    await pump(tester);
    final answer = Completer<List<SavedWeekSummary>>();
    fakes.weeks.lists.add(answer.future);
    await show(tester);
    expect(find.text('Loading your weeks'), findsOneWidget);
    answer.completeError(refusal(PlannerErrorKind.network));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Could not load your weeks. Check your connection and try '
        'again.',
      ),
      findsOneWidget,
    );
    // Said once: the card has no other heading for it.
    expect(find.textContaining('load your weeks'), findsOneWidget);
    fakes.weeks.lists.add([_summary('p1', day)]);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Saved 27 Mar'), findsOneWidget);
  });

  testWidgets('with nothing saved it says how to save one', (tester) async {
    await pump(tester);
    await show(tester);
    expect(find.text('No saved weeks yet'), findsOneWidget);
    await tester.tap(find.text('Find my calorie target'));
    expect(starts, 1);
  });

  testWidgets('opens a week, and says when it could not', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    fakes.weeks.lists.add([_summary('p1', day)]);
    await show(tester);
    final open = find.bySemanticsLabel('Open the week saved 27 Mar');
    expect(tester.getSize(open).height, greaterThanOrEqualTo(44));
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(opened, ['p1']);

    fakes.weeks.reads.add(refusal(PlannerErrorKind.network));
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(opened, hasLength(1));
    expect(
      find.text(
        'Could not open that week. Check your connection and try '
        'again.',
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('why a week did not open stands where it was tapped', (
    tester,
  ) async {
    await pump(tester);
    fakes.weeks.lists.add([
      for (var i = 0; i < 8; i++)
        _summary('p$i', DateTime(now.year, 3, 27 - i, 9)),
    ]);
    await show(tester);
    final seventh = find.text('Saved 21 Mar');
    final open = find.descendant(
      of: find.ancestor(of: seventh, matching: find.byType(MpCard)),
      matching: find.text('Open week'),
    );
    await tester.scrollUntilVisible(open, 200);
    await tester.ensureVisible(open);
    await tester.pumpAndSettle();
    fakes.weeks.reads.add(refusal(PlannerErrorKind.network));
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.ancestor(of: seventh, matching: find.byType(MpCard)),
        matching: find.textContaining('Could not open that week.'),
      ),
      findsOneWidget,
    );

    fakes.weeks.reads.add(refusal(PlannerErrorKind.notFound));
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(seventh, findsNothing);
    final gone = tester.getRect(find.text('That week is no longer saved.'));
    expect(
      gone.top,
      greaterThan(tester.getRect(find.text('Saved 22 Mar')).top),
    );
    expect(
      gone.bottom,
      lessThan(tester.getRect(find.text('Saved 20 Mar')).top),
    );
    expect(gone.top, greaterThan(0));
    expect(gone.bottom, lessThan(844));
  });

  testWidgets('why a week did not open goes when that week is removed', (
    tester,
  ) async {
    await pump(tester);
    fakes.weeks.lists.add([_summary('p1', day)]);
    await show(tester);
    fakes.weeks.reads.add(refusal(PlannerErrorKind.network));
    await tester.tap(find.text('Open week'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not open that week.'), findsOneWidget);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove week'));
    await tester.pumpAndSettle();
    expect(find.text('No saved weeks yet'), findsOneWidget);
    expect(find.textContaining('Could not open that week.'), findsNothing);
  });

  testWidgets('removes a week only after a yes', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    fakes.weeks.lists.add([_summary('p1', day)]);
    await show(tester);
    final remove = find.bySemanticsLabel('Remove the week saved 27 Mar');
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(find.text('Remove this week?'), findsOneWidget);
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    expect(fakes.weeks.calls, ['list access-1']);

    await tester.tap(remove);
    await tester.pumpAndSettle();
    fakes.weeks.removes.add(refusal(PlannerErrorKind.network));
    await tester.tap(find.text('Remove week'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Could not remove that week. Check your connection and try '
        'again.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Remove week'));
    await tester.pumpAndSettle();
    expect(find.text('Remove this week?'), findsNothing);
    expect(find.text('No saved weeks yet'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('signs out at once', (tester) async {
    await pump(tester);
    await show(tester);
    await tester.tap(find.text('Sign out'));
    await tester.pump();
    expect(account.status, AccountStatus.signedOut);
    await tester.pumpAndSettle();
  });

  testWidgets('deletes the account only after a yes', (tester) async {
    await pump(tester);
    await show(tester);
    await tester.ensureVisible(find.text('Delete account'));
    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    expect(find.text('Delete your account?'), findsOneWidget);
    expect(
      find.text(
        'This deletes your account and every week you saved. It cannot be '
        'undone.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Keep my account'));
    await tester.pumpAndSettle();
    expect(fakes.weeks.calls, ['list access-1']);

    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MpCta, 'Delete account'));
    await tester.pumpAndSettle();
    expect(fakes.weeks.calls.last, 'delete access-1');
    expect(account.status, AccountStatus.signedOut);
  });
}
