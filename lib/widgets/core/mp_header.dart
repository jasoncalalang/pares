import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../design_system/design_system.dart';
import 'mp_press.dart';

/// Thin 4-segment onboarding progress bar. Steps already done are drawn
/// full; only the segment for the step just reached fills from the left,
/// so the motion says "you moved one step on" and nothing replays.
class MpProgressSegments extends StatelessWidget {
  const MpProgressSegments({super.key, required this.step, this.of = 4});

  final int step;
  final int of;

  @override
  Widget build(BuildContext context) {
    final c = context.mp;
    return Semantics(
      label: 'Step $step of $of',
      child: Row(
        children: [
          for (var i = 0; i < of; i++) ...[
            if (i > 0) const SizedBox(width: 5),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(MpRadius.pill),
                child: Container(
                  height: MpSize.segment,
                  color: c.track,
                  child: i < step - 1
                      ? SizedBox.expand(child: ColoredBox(color: c.annatto))
                      : i == step - 1
                      ? const _SegmentFill()
                      : null,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SegmentFill extends StatelessWidget {
  const _SegmentFill();

  @override
  Widget build(BuildContext context) {
    final fill = MpMotion.of(context, MpMotion.segment);
    final delay = MpMotion.of(context, const Duration(milliseconds: 150));
    final total = fill + delay;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      curve: total == Duration.zero
          ? Curves.linear
          : Interval(
              delay.inMicroseconds / total.inMicroseconds,
              1,
              curve: MpMotion.ease,
            ),
      builder: (context, t, _) => Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: t,
          child: Container(color: context.mp.annatto),
        ),
      ),
    );
  }
}

/// "MealPal PH" in Fraunces, PH in annatto.
class MpWordmark extends StatelessWidget {
  const MpWordmark({super.key});

  static TextSpan _span(MpColors c) {
    final style = MpTypography.wordmark().copyWith(color: c.ink);
    return TextSpan(
      style: style,
      children: [
        const TextSpan(text: 'MealPal '),
        TextSpan(
          text: 'PH',
          style: style.copyWith(color: c.annatto),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Text.rich(_span(context.mp));
}

/// Eyebrow "STEP n OF m" on the left, wordmark on the right. The eyebrow
/// doubles as a back affordance when [onBack] is given.
class MpStepHeader extends StatelessWidget {
  const MpStepHeader({super.key, required this.step, this.of = 4, this.onBack});

  final int step;
  final int of;
  final VoidCallback? onBack;

  // The progress segments above say "Step n of m" to a screen reader, so the
  // eyebrow is not read a second time.
  @override
  Widget build(BuildContext context) =>
      _HeaderBand(label: 'STEP $step OF $of', spoken: 'Back', onBack: onBack);
}

/// Holds [child] in a band at least [MpSize.tap] tall, centred on its left,
/// so a one-line back link is a full tap target. Screens trim the spacing
/// round a header by the band's extra height, so the text stays put.
class _TapBand extends StatelessWidget {
  const _TapBand({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: MpSize.tap),
      child: Align(
        alignment: Alignment.centerLeft,
        widthFactor: 1,
        heightFactor: 1,
        child: child,
      ),
    );
  }
}

/// "← THIS WEEK" style back link on the left, wordmark on the right.
class MpBackHeader extends StatelessWidget {
  const MpBackHeader({super.key, required this.label, required this.onBack});

  final String label;
  final VoidCallback onBack;

  // "Back to this week": the visible label alone names no action.
  @override
  Widget build(BuildContext context) => _HeaderBand(
    label: label,
    spoken: 'Back to ${label.toLowerCase()}',
    letterSpacing: 12 * 0.10,
    onBack: onBack,
  );
}

/// The way back on the left and the wordmark on the right, on one line. When
/// large text leaves no room for both, the wordmark steps aside and the label
/// shrinks to fit, so that no word breaks.
class _HeaderBand extends StatelessWidget {
  const _HeaderBand({
    required this.label,
    required this.spoken,
    required this.onBack,
    this.letterSpacing,
  });

  final String label;

  /// What the way back is called; the visible label is never read.
  final String spoken;
  final VoidCallback? onBack;
  final double? letterSpacing;

  static const double _arrow = 16;
  static const double _arrowGap = 6;

  @override
  Widget build(BuildContext context) {
    final c = context.mp;
    final style = MpTypography.eyebrow().copyWith(
      color: c.annatto,
      letterSpacing: letterSpacing,
    );
    final eyebrow = ExcludeSemantics(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(label, style: style),
      ),
    );
    final way = onBack == null
        ? eyebrow
        : MpPress(
            onTap: onBack,
            semanticLabel: spoken,
            child: _TapBand(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(LucideIcons.arrowLeft, size: _arrow, color: c.annatto),
                  const SizedBox(width: _arrowGap),
                  Flexible(child: eyebrow),
                ],
              ),
            ),
          );
    return LayoutBuilder(
      builder: (context, box) {
        final needs =
            (onBack == null ? 0 : _arrow + _arrowGap) +
            _widthOf(context, TextSpan(text: label, style: style)) +
            MpSpacing.md +
            _widthOf(context, MpWordmark._span(c));
        return _TapBand(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(child: way),
              if (needs <= box.maxWidth) const MpWordmark(),
            ],
          ),
        );
      },
    );
  }

  static double _widthOf(BuildContext context, TextSpan span) {
    final painter = TextPainter(
      text: TextSpan(
        style: DefaultTextStyle.of(context).style,
        children: [span],
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }
}

/// Fraunces H1 with the muted one-line subtitle beneath it.
class MpTitle extends StatelessWidget {
  const MpTitle({super.key, required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final c = context.mp;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: MpTypography.h1().copyWith(color: c.ink)),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 8),
          Text(subtitle!, style: MpTypography.body().copyWith(color: c.muted)),
        ],
      ],
    );
  }
}
