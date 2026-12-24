import 'dart:async';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../data/shopping_stops.dart';
import '../design_system/design_system.dart';
import '../mealpal_ph.dart';
import '../state/account_controller.dart';
import '../state/saved_weeks_controller.dart';
import '../widgets/widgets.dart';

/// The weeks a signed-in person saved, the last saved first, and under them
/// the way out of the account.
class YourWeeksScreen extends StatefulWidget {
  const YourWeeksScreen({
    super.key,
    required this.account,
    required this.weeks,
    required this.onBack,
    required this.onOpen,
    required this.onStart,
  });

  final AccountController account;
  final SavedWeeksController weeks;
  final VoidCallback onBack;
  final ValueChanged<SavedWeek> onOpen;

  /// Starts a plan, for someone who has saved none yet.
  final VoidCallback onStart;

  @override
  State<YourWeeksScreen> createState() => _YourWeeksScreenState();
}

class _YourWeeksScreenState extends State<YourWeeksScreen> {
  /// The week being read.
  String? _opening;

  /// The last week that did not open and why, with the place it had in the
  /// list when it turned out to be gone from there.
  (String planId, int? gonePlace, String why)? _notOpened;

  @override
  void initState() {
    super.initState();
    // After this frame: loading tells its listeners, and this is one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.weeks.load());
    });
  }

  Future<void> _open(String planId) async {
    if (_opening != null) return;
    setState(() {
      _opening = planId;
      _notOpened = null;
    });
    // Before the read: a week that is gone leaves the list.
    final place = widget.weeks.weeks!.indexWhere((w) => w.planId == planId);
    final (week, failure) = await widget.weeks.open(planId);
    if (!mounted) return;
    setState(() {
      _opening = null;
      if (failure == null) return;
      final gone = !(widget.weeks.weeks ?? const []).any(
        (w) => w.planId == planId,
      );
      _notOpened = (planId, gone ? place : null, failure);
    });
    // Gone back, or asked about something else, while it was read.
    if (week != null && (ModalRoute.of(context)?.isCurrent ?? true)) {
      widget.onOpen(week);
    }
  }

  void _remove(SavedWeekSummary week, String day) => showMpConfirm(
    context,
    title: 'Remove this week?',
    body:
        'The week saved $day leaves your account. It cannot be brought '
        'back.',
    confirm: 'Remove week',
    confirming: 'Removing the week',
    keep: 'Keep it',
    icon: LucideIcons.trash2,
    run: () => widget.weeks.remove(week.planId),
  );

  void _deleteAccount() => showMpConfirm(
    context,
    title: 'Delete your account?',
    body:
        'This deletes your account and every week you saved. It cannot be '
        'undone.',
    confirm: 'Delete account',
    confirming: 'Deleting your account',
    keep: 'Keep my account',
    icon: LucideIcons.trash2,
    run: widget.weeks.deleteAccount,
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.account, widget.weeks]),
    builder: (context, _) {
      final email = widget.account.email;
      final weeks = widget.weeks.weeks;
      final failure = widget.weeks.failure;
      return MpPage(
        content: [
          MpBackHeader(label: 'WELCOME', onBack: widget.onBack),
          const SizedBox(height: 9),
          MpTitle(
            title: 'Your weeks',
            subtitle: email == null ? null : 'Signed in as $email',
          ),
          const SizedBox(height: MpSpacing.xl),
          if (failure != null) ...[
            _StateCard(
              icon: LucideIcons.triangleAlert,
              title: failure,
              action: MpSecondaryButton(
                label: 'Try again',
                onPressed: widget.weeks.load,
              ),
            ),
            const SizedBox(height: MpSpacing.cardGap),
          ] else if (weeks == null && widget.account.isSignedIn)
            const _StateCard(
              title: 'Loading your weeks',
              body: 'Fetching what you saved.',
            )
          else if (weeks != null && weeks.isEmpty)
            _StateCard(
              icon: LucideIcons.bookmark,
              title: 'No saved weeks yet',
              body:
                  'Plan a week, then tap Save week on it. It will be here on '
                  'any phone you sign in on.',
              action: MpCta(
                label: 'Find my calorie target',
                onPressed: widget.onStart,
              ),
            ),
          if (weeks != null) ..._cards(weeks),
          const SizedBox(height: MpSpacing.xxl),
          MpSecondaryButton(
            label: 'Sign out',
            onPressed: widget.account.signOut,
          ),
          const SizedBox(height: MpSpacing.tileGap),
          MpSecondaryButton(label: 'Delete account', onPressed: _deleteAccount),
        ],
      );
    },
  );

  List<Widget> _cards(List<SavedWeekSummary> weeks) {
    final (missed, place, why) = _notOpened ?? (null, null, '');
    final cards = <Widget>[
      for (final week in weeks)
        _WeekCard(
          key: ValueKey(week.planId),
          week: week,
          day: _savedOn(week, weeks),
          opening: _opening == week.planId,
          failure: missed == week.planId ? why : null,
          onOpen: _opening == null || _opening == week.planId
              ? () => _open(week.planId)
              : null,
          onRemove: (day) => _remove(week, day),
        ),
    ];
    // Gone from the list: say so in its place, where the person is looking.
    if (place != null) {
      cards.insert(math.min(place, cards.length), MpNotice(why));
    }
    return [
      for (final (i, card) in cards.indexed) ...[
        if (i > 0 || weeks.isEmpty) const SizedBox(height: MpSpacing.cardGap),
        card,
      ],
    ];
  }

  /// `27 Dec`, with the time when another week was saved that day.
  static String _savedOn(SavedWeekSummary week, List<SavedWeekSummary> all) {
    final now = clock.now();
    String day(SavedWeekSummary w) => formatDay(w.savedAt.toLocal(), now: now);
    final own = day(week);
    final shared = all.where((w) => day(w) == own).length > 1;
    return shared ? '$own, ${formatTime(week.savedAt.toLocal())}' : own;
  }
}

class _WeekCard extends StatelessWidget {
  const _WeekCard({
    super.key,
    required this.week,
    required this.day,
    required this.opening,
    required this.failure,
    required this.onOpen,
    required this.onRemove,
  });

  final SavedWeekSummary week;
  final String day;
  final bool opening;

  /// Why it did not open.
  final String? failure;
  final VoidCallback? onOpen;
  final ValueChanged<String> onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.mp;
    final brief = week.brief;
    final stores = shoppingStopsFor(brief.storeIds.toSet());
    return MpCard(
      radius: MpRadius.cardLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Saved $day',
            style: MpTypography.rowTitle().copyWith(color: c.ink),
          ),
          const SizedBox(height: MpSpacing.sm),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              MpPill(
                label: '${formatThousands(brief.targetKcal)} kcal/day',
                accent: MpAccent.annatto,
              ),
              MpPill(
                label: '≤ ${formatPeso(brief.budgetPhp, decimals: 0)}',
                accent: MpAccent.green,
              ),
            ],
          ),
          const SizedBox(height: MpSpacing.sm),
          Text(
            [for (final s in stores) s.name].join(', '),
            style: MpTypography.body().copyWith(color: c.muted),
          ),
          const SizedBox(height: MpSpacing.xs),
          Wrap(
            spacing: MpSpacing.sm,
            children: [
              MpPillButton(
                label: opening ? 'Opening' : 'Open week',
                semanticLabel: opening
                    ? 'Opening the week saved $day'
                    : 'Open the week saved $day',
                icon: LucideIcons.bookOpen,
                accent: MpAccent.annatto,
                onTap: onOpen,
              ),
              MpPillButton(
                label: 'Remove',
                semanticLabel: 'Remove the week saved $day',
                icon: LucideIcons.trash2,
                onTap: () => onRemove(day),
              ),
            ],
          ),
          if (failure != null) ...[
            const SizedBox(height: MpSpacing.xs),
            MpNotice(failure!, icon: LucideIcons.triangleAlert),
          ],
        ],
      ),
    );
  }
}

/// What the screen shows in place of weeks: the cause, and the one thing to
/// do next. Without an [icon] it is still loading.
class _StateCard extends StatelessWidget {
  const _StateCard({required this.title, this.body, this.icon, this.action});

  final IconData? icon;
  final String title;
  final String? body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.mp;
    return MpCard(
      radius: MpRadius.cardLg,
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null)
            Icon(icon, size: 22, color: c.annattoDeep)
          else
            SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: c.annatto,
              ),
            ),
          const SizedBox(height: 14),
          Semantics(
            liveRegion: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MpWholeWords(
                  title,
                  style: MpTypography.rowTitle().copyWith(color: c.ink),
                ),
                if (body != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    body!,
                    style: MpTypography.body().copyWith(color: c.muted),
                  ),
                ],
              ],
            ),
          ),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}
