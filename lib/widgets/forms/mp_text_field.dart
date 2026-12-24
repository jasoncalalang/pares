import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../design_system/design_system.dart';
import '../core/mp_notice.dart';

/// The white outlined box a text field sits in. The whole box takes the tap,
/// not only the line of text, and while [focusNode] has focus it wears the
/// 2px annatto ring, 2px outside, that [MpPress] draws.
///
/// Not an MpPress: the text field inside is the control and names itself.
class MpFieldBox extends StatefulWidget {
  const MpFieldBox({
    super.key,
    required this.focusNode,
    required this.minHeight,
    required this.child,
  });

  final FocusNode focusNode;
  final double minHeight;
  final Widget child;

  @override
  State<MpFieldBox> createState() => _MpFieldBoxState();
}

class _MpFieldBoxState extends State<MpFieldBox> {
  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_focusChanged);
  }

  @override
  void didUpdateWidget(MpFieldBox old) {
    super.didUpdateWidget(old);
    if (old.focusNode == widget.focusNode) return;
    old.focusNode.removeListener(_focusChanged);
    widget.focusNode.addListener(_focusChanged);
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_focusChanged);
    super.dispose();
  }

  void _focusChanged() {
    setState(() {});
    if (widget.focusNode.hasFocus) _revealRing();
  }

  /// Scrolls the box and its ring into view, not just the line of text.
  void _revealRing() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      box.showOnScreen(
        rect: (Offset.zero & box.size).inflate(
          MpStroke.focus + MpStroke.focusGap,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mp;
    // The tap region makes the padding count as inside the field, so a mouse
    // click there on a field that already has focus does not drop and
    // retake it.
    return TextFieldTapRegion(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: widget.focusNode.requestFocus,
        child: Container(
          constraints: BoxConstraints(minHeight: widget.minHeight),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(MpRadius.input),
            border: Border.all(color: c.outline),
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(MpRadius.input),
            border: Border.all(
              color: widget.focusNode.hasFocus ? c.annatto : Colors.transparent,
              width: MpStroke.focus,
              strokeAlign:
                  BorderSide.strokeAlignOutside +
                  2 * MpStroke.focusGap / MpStroke.focus,
            ),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

/// One line of text (an email address, an emailed code): its label above the
/// box, and under it [error], spoken when it appears.
class MpTextField extends StatelessWidget {
  const MpTextField({
    super.key,
    required this.label,
    required this.controller,
    required this.focusNode,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.inputFormatters,
    this.onSubmitted,
    this.style,
    this.error,
  });

  final String label;
  final TextEditingController controller;
  final FocusNode focusNode;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onSubmitted;

  /// Defaults to body text.
  final TextStyle? style;

  /// What is wrong and what to do about it, or null.
  final String? error;

  @override
  Widget build(BuildContext context) {
    final c = context.mp;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The field itself carries the label for screen readers.
        ExcludeSemantics(
          child: Text(
            label,
            style: MpTypography.label().copyWith(color: c.ink),
          ),
        ),
        const SizedBox(height: 7),
        MpFieldBox(
          focusNode: focusNode,
          minHeight: MpSize.control,
          child: Align(
            alignment: Alignment.centerLeft,
            heightFactor: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: MpSpacing.md),
              child: Semantics(
                label: label,
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  keyboardType: keyboardType,
                  textInputAction: textInputAction,
                  autofillHints: autofillHints,
                  inputFormatters: inputFormatters,
                  onSubmitted: onSubmitted,
                  autocorrect: false,
                  enableSuggestions: false,
                  style: (style ?? MpTypography.body()).copyWith(color: c.ink),
                  cursorColor: c.annatto,
                  decoration: const InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                  ),
                ),
              ),
            ),
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: MpSpacing.sm),
          MpNotice(error!, icon: LucideIcons.triangleAlert),
        ],
      ],
    );
  }
}
