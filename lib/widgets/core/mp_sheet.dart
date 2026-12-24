import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../design_system/design_system.dart';
import 'mp_cta.dart';
import 'mp_notice.dart';
import 'mp_press.dart';

/// Opens a bottom sheet in the brand's shape and motion, one phone wide like
/// the page behind it. It closes on the scrim, on Escape and on the system
/// back gesture, and by a drag down unless [draggable] is false. [tall] lets
/// it grow past half the screen: for a form, whose body is an [MpSheetBody].
Future<T?> showMpSheet<T>(
  BuildContext context, {
  required String barrierLabel,
  required WidgetBuilder builder,
  bool tall = false,
  bool draggable = true,
}) {
  final c = context.mp;
  final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: tall,
    enableDrag: draggable,
    useSafeArea: tall,
    backgroundColor: c.surface,
    barrierColor: c.ink.withValues(alpha: 0.34),
    barrierLabel: barrierLabel,
    constraints: const BoxConstraints(maxWidth: MpSize.pageMax),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(MpRadius.hero)),
    ),
    sheetAnimationStyle: still
        ? AnimationStyle.noAnimation
        : const AnimationStyle(
            duration: MpMotion.slide,
            reverseDuration: MpMotion.select,
          ),
    builder: builder,
  );
}

/// A tall sheet's content: a heading, then [children], above the keyboard and
/// scrolling when it does not fit. With [onClose] it carries a close button
/// that never scrolls away: with the keyboard up a form fills the screen, and
/// no scrim is left to tap.
class MpSheetBody extends StatelessWidget {
  const MpSheetBody({
    super.key,
    required this.title,
    required this.children,
    this.onClose,
  });

  final String title;
  final List<Widget> children;
  final VoidCallback? onClose;

  /// From this text size the heading scrolls with the rest: beside the close
  /// button it would take the room the form needs.
  static const double _largeText = 1.5;

  @override
  Widget build(BuildContext context) {
    final onClose = this.onClose;
    final heading = Semantics(
      header: true,
      child: Text(
        title,
        style: MpTypography.sheetTitle().copyWith(color: context.mp.ink),
      ),
    );
    final beside =
        onClose != null &&
        MediaQuery.textScalerOf(context).scale(1) < _largeText;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (onClose != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  MpSpacing.gutter,
                  MpSpacing.lg,
                  MpSpacing.gutter,
                  0,
                ),
                child: Row(
                  children: [
                    Expanded(child: beside ? heading : const SizedBox()),
                    const SizedBox(width: MpSpacing.md),
                    _Close(onClose),
                  ],
                ),
              ),
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  MpSpacing.gutter,
                  onClose == null ? MpSpacing.gutter : MpSpacing.xs,
                  MpSpacing.gutter,
                  MpSpacing.xxl + MpSpacing.xs,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!beside) ...[
                      heading,
                      const SizedBox(height: MpSpacing.sm),
                    ],
                    ...children,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Close extends StatelessWidget {
  const _Close(this.onTap);

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.mp;
    return MpPress(
      onTap: onTap,
      semanticLabel: 'Close',
      focusRadius: MpRadius.swap,
      child: Container(
        width: MpSize.tap,
        height: MpSize.tap,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: c.paper,
          borderRadius: BorderRadius.circular(MpRadius.swap),
          border: Border.all(color: c.outline),
        ),
        child: Icon(LucideIcons.x, size: 18, color: c.muted),
      ),
    );
  }
}

/// Asks before something that cannot be undone, then does it: [run] returns
/// why it failed, which the sheet shows with the choice still open, or null
/// when it is done, which closes the sheet. While it runs the sheet stays:
/// closing it would read as having called it off.
Future<void> showMpConfirm(
  BuildContext context, {
  required String title,
  required String body,
  required String confirm,
  required String confirming,
  required String keep,
  required IconData icon,
  required Future<String?> Function() run,
}) => showMpSheet<void>(
  context,
  barrierLabel: keep,
  tall: true,
  // A drag closes the sheet without asking [PopScope].
  draggable: false,
  builder: (_) => _Confirm(
    title: title,
    body: body,
    confirm: confirm,
    confirming: confirming,
    keep: keep,
    icon: icon,
    run: run,
  ),
);

class _Confirm extends StatefulWidget {
  const _Confirm({
    required this.title,
    required this.body,
    required this.confirm,
    required this.confirming,
    required this.keep,
    required this.icon,
    required this.run,
  });

  final String title;
  final String body;
  final String confirm;
  final String confirming;
  final String keep;
  final IconData icon;
  final Future<String?> Function() run;

  @override
  State<_Confirm> createState() => _ConfirmState();
}

class _ConfirmState extends State<_Confirm> {
  bool _running = false;
  String? _failure;

  Future<void> _run() async {
    setState(() {
      _running = true;
      _failure = null;
    });
    final failure = await widget.run();
    if (!mounted) return;
    if (failure == null) {
      // Only this sheet: whatever ran may have closed it already.
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.of(context).pop();
      }
      return;
    }
    setState(() {
      _running = false;
      _failure = failure;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_running,
      // The scrim is a second "keep" for a screen reader, and it goes with the
      // button while this runs.
      child: BlockSemantics(
        blocking: _running,
        child: MpSheetBody(
          title: widget.title,
          children: [
            Text(
              widget.body,
              style: MpTypography.body().copyWith(color: context.mp.muted),
            ),
            if (_failure != null) ...[
              const SizedBox(height: MpSpacing.md),
              MpNotice(_failure!),
            ],
            const SizedBox(height: MpSpacing.xl),
            MpCta(
              label: _running ? widget.confirming : widget.confirm,
              icon: widget.icon,
              iconLeading: true,
              onPressed: _running ? null : _run,
            ),
            const SizedBox(height: MpSpacing.tileGap),
            MpSecondaryButton(
              label: widget.keep,
              autofocus: true,
              onPressed: _running ? null : () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
