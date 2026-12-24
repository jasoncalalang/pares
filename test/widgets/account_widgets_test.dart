import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mealpal_ph/design_system/design_system.dart';
import 'package:mealpal_ph/mealpal_ph.dart';
import 'package:mealpal_ph/widgets/widgets.dart';

import '../helpers.dart';

void main() {
  group('MpSecondaryButton', () {
    testWidgets('a long label at large text wraps and the button grows', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 3.1;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        host(
          Center(
            child: MpSecondaryButton(
              label: 'Use a different email',
              onPressed: () {},
            ),
          ),
        ),
      );
      final text = tester.getRect(find.text('Use a different email'));
      final box = tester.getRect(find.byType(MpSecondaryButton));
      expect(box.height, greaterThan(MpSize.sheetButton));
      expect(box.top, lessThan(text.top));
      expect(box.bottom, greaterThan(text.bottom));
    });

    testWidgets('disabled, it is announced so and its label stays readable', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(const MpSecondaryButton(label: 'Your weeks', onPressed: null)),
      );
      expect(
        tester.getSemantics(find.text('Your weeks')),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );
      expect(
        contrast(
          paintedColor(tester, find.text('Your weeks')),
          MpColors.light.hairline,
        ),
        greaterThanOrEqualTo(4.5),
      );
      handle.dispose();
    });
  });

  group('MpPillButton', () {
    testWidgets('is as wide as its label and can be disabled', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(
          Align(
            alignment: Alignment.topLeft,
            child: MpPillButton(
              label: 'Remove',
              semanticLabel: 'Remove the week saved 27 Dec',
              icon: LucideIcons.trash2,
              onTap: null,
            ),
          ),
        ),
      );
      expect(tester.getSize(find.byType(MpPillButton)).width, lessThan(200));
      expect(
        tester.getSemantics(
          find.bySemanticsLabel('Remove the week saved 27 Dec'),
        ),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );
      expect(find.bySemanticsLabel('Remove'), findsNothing);
      handle.dispose();
    });
  });

  group('MpTextField', () {
    late TextEditingController controller;
    late FocusNode focus;
    setUp(() {
      controller = TextEditingController();
      focus = FocusNode();
    });
    tearDown(() {
      controller.dispose();
      focus.dispose();
    });

    Widget field({String? error}) => host(
      Padding(
        padding: const EdgeInsets.all(MpSpacing.gutter),
        child: MpTextField(
          label: 'Email',
          controller: controller,
          focusNode: focus,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          error: error,
        ),
      ),
    );

    testWidgets('its visible label names it, once', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(field());
      expect(find.text('Email'), findsOneWidget);
      expect(find.bySemanticsLabel('Email'), findsOneWidget);
      expect(
        tester.getSemantics(find.byType(TextField)),
        isSemantics(label: 'Email', isTextField: true),
      );
      handle.dispose();
    });

    testWidgets('takes a tap anywhere in its box and shows the focus ring', (
      tester,
    ) async {
      await tester.pumpWidget(field());
      bool ring() => find
          .byWidgetPredicate(
            (w) =>
                w is Container &&
                w.foregroundDecoration is BoxDecoration &&
                ((w.foregroundDecoration! as BoxDecoration).border! as Border)
                        .top
                        .color ==
                    MpColors.light.annatto,
          )
          .evaluate()
          .isNotEmpty;
      expect(ring(), isFalse);
      final box = tester.getRect(find.byType(MpFieldBox));
      expect(box.height, greaterThanOrEqualTo(MpSize.tap));
      await tester.tapAt(box.bottomRight - const Offset(6, 6));
      await tester.pump();
      expect(focus.hasFocus, isTrue);
      expect(ring(), isTrue);
    });

    testWidgets('an error is a live region under the box, with a mark that '
        'is not only a colour', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(field(error: 'That did not work.'));
      expect(
        tester.getSemantics(find.text('That did not work.')),
        isSemantics(isLiveRegion: true),
      );
      expect(find.byIcon(LucideIcons.triangleAlert), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('That did not work.')).dy,
        greaterThan(tester.getBottomLeft(find.byType(MpFieldBox)).dy),
      );
      handle.dispose();
    });
  });

  testWidgets('a control disabled by its own action keeps the focus until the '
      'person moves on', (tester) async {
    var saving = false;
    var backs = 0;
    var saves = 0;
    late StateSetter set;
    await tester.pumpWidget(
      host(
        StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            return Column(
              children: [
                MpSecondaryButton(label: 'Back', onPressed: () => backs++),
                MpSecondaryButton(
                  label: 'Save',
                  onPressed: saving
                      ? null
                      : () => setState(() {
                          saves++;
                          saving = true;
                        }),
                ),
                MpSecondaryButton(label: 'Next', onPressed: () {}),
              ],
            );
          },
        ),
      ),
    );
    bool focused(String label) =>
        Focus.of(tester.element(find.text(label))).hasPrimaryFocus;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(saves, 1);
    expect(focused('Save'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect((saves, backs), (1, 0));

    set(() => saving = false);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(saves, 2);

    // Once left, a disabled control is passed over as before.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(focused('Next'), isTrue);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(focused('Back'), isTrue);
  });

  testWidgets('once it runs, a confirmed choice cannot be taken back or closed '
      'until it has answered', (tester) async {
    await phone(tester);
    var answer = Completer<String?>();
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showMpConfirm(
              context,
              title: 'Remove this week?',
              body: 'It cannot be brought back.',
              confirm: 'Remove week',
              confirming: 'Removing the week',
              keep: 'Keep it',
              icon: LucideIcons.trash2,
              run: () => answer.future,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove week'));
    await tester.pumpAndSettle();

    Future<void> tryToLeave() async {
      await tester.tap(find.text('Keep it'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(195, 20));
      await tester.pumpAndSettle();
      await tester.fling(
        find.text('Remove this week?'),
        const Offset(0, 500),
        2000,
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    // Tappable for a screen reader: the button, or the scrim of the same name.
    SemanticsFinder offers() => find.semantics.byPredicate(
      (node) =>
          node.label == 'Keep it' &&
          node.getSemanticsData().hasAction(SemanticsAction.tap),
    );

    await tryToLeave();
    expect(find.text('Removing the week'), findsOneWidget);
    expect(offers(), findsNothing);
    answer.complete('It did not work.');
    await tester.pumpAndSettle();
    expect(find.text('It did not work.'), findsOneWidget);
    expect(offers(), findsWidgets);
    answer = Completer<String?>();
    await tester.tap(find.text('Remove week'));
    await tester.pumpAndSettle();
    answer.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('Remove this week?'), findsNothing);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    expect(find.text('Remove this week?'), findsNothing);
  }, variant: TargetPlatformVariant.mobile());

  testWidgets('a day strip without dates reads and shows only the days', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await phone(tester);
    await tester.pumpWidget(
      host(MpDayStrip(days: Weekday.values, selected: 0, onSelect: (_) {})),
    );
    expect(find.bySemanticsLabel('Monday'), findsOneWidget);
    expect(find.text('MON'), findsOneWidget);
    expect(find.byType(Text), findsNWidgets(7));
    expect(
      tester.getSize(find.byType(MpPress).first).height,
      greaterThanOrEqualTo(MpSize.tap),
    );
    handle.dispose();
  });
}
