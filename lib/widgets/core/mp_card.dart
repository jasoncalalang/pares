import 'package:flutter/material.dart';

import '../../design_system/design_system.dart';
import 'mp_press.dart';

/// White card with the 1px hairline border. Flat; no shadow stacks.
class MpCard extends StatelessWidget {
  const MpCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(MpSpacing.lg),
    this.radius = MpRadius.card,
    this.color,
    this.borderColor,
    this.borderWidth = MpStroke.hairline,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final Color? borderColor;
  final double borderWidth;

  @override
  Widget build(BuildContext context) {
    final c = context.mp;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? c.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? c.hairline, width: borderWidth),
      ),
      child: child,
    );
  }
}

/// The pill-shaped tinted chip ("2,087 kcal/day", "≤ ₱2,500").
class MpPill extends StatelessWidget {
  const MpPill({super.key, required this.label, required this.accent});

  final String label;
  final MpAccent accent;

  @override
  Widget build(BuildContext context) {
    final c = context.mp;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: accent.tint(c),
        borderRadius: BorderRadius.circular(MpRadius.pill),
        border: Border.all(color: accent.tintBorder(c)),
      ),
      child: Text(
        label,
        style: MpTypography.smallBold().copyWith(color: accent.deep(c)),
      ),
    );
  }
}

/// Small outlined pill button with a leading icon ("Save week"), as wide as
/// its label. The visual pill is ~30px tall; the widget reserves the 44px tap
/// height. A null [onTap] renders it disabled.
class MpPillButton extends StatelessWidget {
  const MpPillButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.accent,
    this.semanticLabel,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  /// Colour the label and icon with this accent; muted when null.
  final MpAccent? accent;

  /// What a screen reader says in place of the visible [label], for a button
  /// whose label alone does not say what it acts on.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.mp;
    final enabled = onTap != null;
    final fg = enabled ? accent?.main(c) ?? c.muted : c.muted;
    return MpPress(
      onTap: onTap,
      semanticLabel: semanticLabel,
      focusRadius: MpRadius.pill,
      child: ExcludeSemantics(
        excluding: semanticLabel != null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: MpSize.tap),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                color: enabled ? c.surface : c.hairline,
                borderRadius: BorderRadius.circular(MpRadius.pill),
                border: Border.all(color: enabled ? c.outline : c.hairline),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 14, color: fg),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      style: MpTypography.smallBold().copyWith(color: fg),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Rounded-square Fraunces monogram chip used for stores.
class MpMonogram extends StatelessWidget {
  const MpMonogram({
    super.key,
    required this.text,
    required this.accent,
    this.filled = false,
    this.size = MpSize.monogram,
  });

  final String text;
  final MpAccent accent;

  /// Solid accent background (selected tile) instead of the tint.
  final bool filled;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.mp;
    return AnimatedContainer(
      duration: MpMotion.of(context, MpMotion.select),
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: filled ? accent.main(c) : accent.tint(c),
        borderRadius: BorderRadius.circular(MpRadius.chip),
      ),
      padding: const EdgeInsets.all(MpSpacing.xs),
      // Decoration: the store name beside it is what gets read out. The
      // letters shrink at large text sizes rather than clip in the chip.
      child: ExcludeSemantics(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            text,
            maxLines: 1,
            softWrap: false,
            style: MpTypography.monogram().copyWith(
              color: filled ? c.surface : accent.deep(c),
              fontSize: text.length > 2 ? 12 : null,
            ),
          ),
        ),
      ),
    );
  }
}
