import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../design_system/design_system.dart';
import 'mp_press.dart';

/// The full-width primary call to action: 54px, annatto, white bold label
/// that wraps (and the button grows) at large text sizes rather than cut
/// off the action's name.
/// The trailing arrow marks a step forward in the flow; pass a leading
/// [icon] with [iconLeading] for an action that stays on the screen. A null
/// [onPressed] renders it disabled (hairline fill, muted text) so the screen
/// can hold the user until its inputs are complete.
class MpCta extends StatelessWidget {
  const MpCta({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon = LucideIcons.arrowRight,
    this.iconLeading = false,
    this.semanticLabel,
  });

  final String label;

  /// What a screen reader says in place of the visible [label], which is
  /// then not read a second time.
  final String? semanticLabel;
  final VoidCallback? onPressed;
  final IconData icon;
  final bool iconLeading;

  @override
  Widget build(BuildContext context) {
    final c = context.mp;
    final enabled = onPressed != null;
    // muted, not faint: the disabled label is still read, and faint on the
    // hairline fill is 4.2:1.
    final fg = enabled ? c.surface : c.muted;
    final glyph = Icon(icon, size: 19, color: fg);
    return MpPress(
      onTap: onPressed,
      semanticLabel: semanticLabel,
      child: ExcludeSemantics(
        excluding: semanticLabel != null,
        child: Container(
          constraints: const BoxConstraints(minHeight: MpSize.cta),
          padding: const EdgeInsets.symmetric(
            horizontal: MpSpacing.lg,
            vertical: MpSpacing.md,
          ),
          decoration: BoxDecoration(
            color: enabled ? c.annatto : c.hairline,
            borderRadius: BorderRadius.circular(MpRadius.button),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (iconLeading) ...[glyph, const SizedBox(width: 9)],
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: MpTypography.button().copyWith(color: fg),
                ),
              ),
              if (!iconLeading) ...[const SizedBox(width: 8), glyph],
            ],
          ),
        ),
      ),
    );
  }
}

/// The quiet full-width button: white, 1px outline, ink label that wraps
/// (and the button grows) at large text sizes. Used where the primary annatto
/// CTA would shout (closing a sheet) or is taken. A null [onPressed] renders
/// it disabled.
class MpSecondaryButton extends StatelessWidget {
  const MpSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.autofocus = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final c = context.mp;
    final enabled = onPressed != null;
    return MpPress(
      onTap: onPressed,
      autofocus: autofocus,
      focusRadius: MpRadius.input,
      child: Container(
        constraints: const BoxConstraints(minHeight: MpSize.sheetButton),
        padding: const EdgeInsets.symmetric(
          horizontal: MpSpacing.lg,
          vertical: MpSpacing.md,
        ),
        decoration: BoxDecoration(
          color: enabled ? c.surface : c.hairline,
          borderRadius: BorderRadius.circular(MpRadius.input),
          border: Border.all(color: enabled ? c.outline : c.hairline),
        ),
        child: Center(
          heightFactor: 1,
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: MpTypography.bodyBold().copyWith(
              color: enabled ? c.ink : c.muted,
            ),
          ),
        ),
      ),
    );
  }
}

/// The small muted line under a CTA ("An estimate, not medical advice.").
class MpCtaNote extends StatelessWidget {
  const MpCtaNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 11),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: MpTypography.small().copyWith(color: context.mp.faint),
      ),
    );
  }
}
