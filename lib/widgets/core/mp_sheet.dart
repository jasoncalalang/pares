import 'package:flutter/material.dart';

import '../../design_system/design_system.dart';
import 'mp_cta.dart';
import 'mp_notice.dart';

/// Opens a bottom sheet in the brand's shape and motion, one phone wide like
/// the page behind it. It closes on the scrim, on Escape and on the system
/// back gesture. [tall] lets it grow past half the screen: for a form, whose
/// body is an [MpSheetBody].
Future<T?> showMpSheet<T>(
  BuildContext context, {
  required String barrierLabel,
  required WidgetBuilder builder,
  bool tall = false,
}) {
  final c = context.mp;
  final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: tall,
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
/// scrolling as a whole when it does not fit.
class MpSheetBody extends StatelessWidget {
  const MpSheetBody({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            MpSpacing.gutter,
            MpSpacing.gutter,
            MpSpacing.gutter,
            MpSpacing.xxl + MpSpacing.xs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: MpTypography.sheetTitle().copyWith(
                    color: context.mp.ink,
                  ),
                ),
              ),
              const SizedBox(height: MpSpacing.sm),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks before something that cannot be undone, then does it: [run] returns
/// why it failed, which the sheet shows with the choice still open, or null
/// when it is done, which closes the sheet.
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
    return MpSheetBody(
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
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
