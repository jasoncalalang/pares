import 'package:flutter/material.dart';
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
