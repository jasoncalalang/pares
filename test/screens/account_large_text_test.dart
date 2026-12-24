import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mealpal_ph/data/sample_planner.dart';
import 'package:mealpal_ph/data/sample_week.dart';
import 'package:mealpal_ph/design_system/design_system.dart';
import 'package:mealpal_ph/mealpal_ph.dart';
import 'package:mealpal_ph/screens/sign_in_sheet.dart';
import 'package:mealpal_ph/screens/this_week_screen.dart';
import 'package:mealpal_ph/screens/welcome_screen.dart';
import 'package:mealpal_ph/screens/your_weeks_screen.dart';
import 'package:mealpal_ph/state/account_controller.dart';
import 'package:mealpal_ph/state/plan_draft.dart';
import 'package:mealpal_ph/state/saved_weeks_controller.dart';
import 'package:mealpal_ph/state/week_plan_controller.dart';

import '../helpers.dart';
import '../state/fakes.dart';

/// The account screens at the text sizes people set on their phones, on the
/// narrowest ones: nothing overflows and no word is broken in two.
void main() {
  /// An address is one long word and may break. A line may also end after a
  /// slash ("kcal/day"). Nothing else breaks.
  void expectWholeWords(WidgetTester tester) {
    for (final e in find.byType(RichText).evaluate()) {
      final p = e.renderObject! as RenderParagraph;
      final text = p.text.toPlainText();
      for (final m in RegExp(r'[^\s/]+/?').allMatches(text)) {
        final word = m.group(0)!;
        if (word.contains('@')) continue;
        final boxes = p.getBoxesForSelection(
          TextSelection(baseOffset: m.start, extentOffset: m.end),
        );
        expect(
          boxes.map((b) => b.top.round()).toSet(),
          hasLength(1),
          reason: '"$word" breaks in "$text"',
        );
      }
      expect(p.didExceedMaxLines, isFalse, reason: '"$text" is cut off');
    }
  }

  late SignedIn fakes;
  late AccountController account;
  late SavedWeeksController weeks;

  Future<void> prepare(
    WidgetTester tester, {
    required double scale,
    required Size size,
    bool signedIn = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    fakes = signedInFakes();
    if (!signedIn) fakes.store.kept = null;
    account = AccountController(fakes.auth, fakes.store);
    weeks = SavedWeeksController(account, fakes.weeks);
    addTearDown(() {
      weeks.dispose();
      account.dispose();
    });
    await account.restore();
  }

  void ok(WidgetTester tester) {
    expect(tester.takeException(), isNull);
    expectWholeWords(tester);
  }

  for (final width in [320.0, 360.0]) {
    for (final scale in [1.0, 1.5, 2.0, 3.1]) {
      final size = Size(width, 640);
      final at = '${width.toInt()}dp, ${scale}x';

      for (final signedIn in [true, false]) {
        testWidgets('Welcome, signed ${signedIn ? 'in' : 'out'}, at $at', (
          tester,
        ) async {
          await prepare(tester, scale: scale, size: size, signedIn: signedIn);
          await tester.pumpWidget(
            host(
              WelcomeScreen(
                exampleDay: sampleWeek().first,
                onStart: () {},
                account: account,
                onSignIn: () {},
                onYourWeeks: () {},
              ),
            ),
          );
          await tester.pumpAndSettle();
          ok(tester);
        });
      }

      testWidgets('Your weeks and its questions at $at', (tester) async {
        await prepare(tester, scale: scale, size: size);
        fakes.weeks.lists.add([
          for (final hour in [9, 21])
            SavedWeekSummary(
              planId: 'p$hour',
              savedAt: DateTime(2025, 12, 27, hour, 45).toUtc(),
              brief: PlanBrief(
                targetKcal: 2087,
                budgetPhp: 12500,
                goal: Goal.maintain,
                storeIds: ['palengke', 'puregold', 'sm'],
              ),
            ),
        ]);
        await tester.pumpWidget(
          host(
            YourWeeksScreen(
              account: account,
              weeks: weeks,
              onBack: () {},
              onOpen: (_) {},
              onStart: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        ok(tester);
        fakes.weeks.reads.add(refusal(PlannerErrorKind.network));
        await tester.ensureVisible(find.text('Open week').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open week').first);
        await tester.pumpAndSettle();
        expect(find.textContaining('Could not open'), findsOneWidget);
        ok(tester);
        await tester.scrollUntilVisible(
          find.text('Delete account'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        ok(tester);
        await tester.ensureVisible(find.text('Delete account'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete account'));
        await tester.pumpAndSettle();
        expect(find.text('Delete your account?'), findsOneWidget);
        ok(tester);
      });

      testWidgets('Your weeks that did not load, at $at', (tester) async {
        await prepare(tester, scale: scale, size: size);
        fakes.weeks.lists.add(refusal(PlannerErrorKind.network));
        await tester.pumpWidget(
          host(
            YourWeeksScreen(
              account: account,
              weeks: weeks,
              onBack: () {},
              onOpen: (_) {},
              onStart: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Could not'), findsOneWidget);
        ok(tester);
      });

      testWidgets('the sign-in sheet at $at', (tester) async {
        await prepare(tester, scale: scale, size: size, signedIn: false);
        await tester.pumpWidget(
          host(
            Builder(
              builder: (context) => TextButton(
                onPressed: () => unawaited(showSignIn(context, account)),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        // With the keyboard up, as it is on a phone.
        tester.view.viewInsets = const FakeViewPadding(bottom: 260);
        await tester.pumpAndSettle();
        ok(tester);
        fakes.auth.sends.add(const AuthException(AuthErrorKind.network));
        for (var i = 0; i < 2; i++) {
          await tester.enterText(find.byType(TextField), 'ana@example.com');
          await tester.pump();
          await tester.ensureVisible(find.text('Send code'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Send code'));
          await tester.pumpAndSettle();
          ok(tester);
        }
        expect(find.text('Check your email'), findsOneWidget);
      });

      testWidgets('saving a week, and a saved week, at $at', (tester) async {
        await prepare(tester, scale: scale, size: size);
        for (final opened in [false, true]) {
          final plan = WeekPlanController(SamplePlanner());
          addTearDown(plan.dispose);
          final draft = PlanDraft();
          if (opened) {
            await weeks.open('p1');
            plan.open(savedWeek('p1'));
          } else {
            plan.build(draft.brief);
            fakes.weeks.saves.add(refusal(PlannerErrorKind.network));
          }
          await tester.pumpWidget(
            host(
              ThisWeekScreen(
                key: ValueKey(opened),
                draft: draft,
                controller: plan,
                onGrocery: () {},
                onBack: () {},
                saved: weeks,
                onSave: weeks.save,
                savedAt: opened ? DateTime.utc(2025, 12, 27) : null,
              ),
            ),
          );
          await tester.pumpAndSettle();
          ok(tester);
          if (!opened) {
            await tester.ensureVisible(find.text('Save week'));
            await tester.pumpAndSettle();
            await tester.tap(find.text('Save week'));
            await tester.pumpAndSettle();
            expect(find.textContaining('Could not save'), findsOneWidget);
            ok(tester);
          }
          expect(
            tester.getSize(find.byType(ThisWeekScreen)).width,
            lessThanOrEqualTo(MpSize.pageMax),
          );
        }
      });
    }
  }
}
