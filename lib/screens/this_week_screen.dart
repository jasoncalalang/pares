import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../design_system/design_system.dart';
import '../mealpal_ph.dart';
import '../state/plan_draft.dart';
import '../state/saved_weeks_controller.dart';
import '../state/week_plan_controller.dart';
import '../widgets/widgets.dart';

/// The weekly plan: target + budget pills, day strip, the selected day's
/// four meal cards (each swappable through the planner), and the way into
/// the grocery list. It draws whatever [controller] holds: the building
/// card while the plan builds, the failed card with Try again when it
/// fails, and the week when it is ready. A swap keeps the week on screen.
///
/// With [saved] it can keep the week, and with [savedAt] it shows one that
/// was kept: by its day, without dates, and with the numbers it was planned
/// for in place of the draft's.
class ThisWeekScreen extends StatefulWidget {
  const ThisWeekScreen({
    super.key,
    required this.draft,
    required this.controller,
    required this.onGrocery,
    this.onBack,
    this.weekStart,
    this.saved,
    this.onSave,
    this.savedAt,
  });

  final PlanDraft draft;
  final WeekPlanController controller;
  final VoidCallback onGrocery;

  /// Back to the stores and budget.
  final VoidCallback? onBack;

  /// The Monday the strip's dates count from; defaults to this week.
  final DateTime? weekStart;

  /// Which weeks are kept; null in a build without accounts, which offers no
  /// save.
  final SavedWeeksController? saved;

  /// Keeps the plan with this id, after signing in where that is needed.
  final ValueChanged<String>? onSave;

  /// When this week was saved, for one opened from Your weeks.
  final DateTime? savedAt;

  @override
  State<ThisWeekScreen> createState() => _ThisWeekScreenState();
}

class _ThisWeekScreenState extends State<ThisWeekScreen> {
  int _day = 0;

  DateTime get _monday {
    if (widget.weekStart != null) return widget.weekStart!;
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day - (now.weekday - 1));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.mp;
    final monday = _monday;
    final savedAt = widget.savedAt;
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.draft,
        widget.controller,
        widget.saved,
      ]),
      builder: (context, _) {
        final plan = widget.controller;
        final week = plan.week;
        final ready = plan.status == PlanStatus.ready && week != null;
        final swapping = plan.swapping;
        final brief = savedAt == null
            ? widget.draft.brief
            : plan.brief ?? widget.draft.brief;
        final capped = savedAt == null
            ? widget.draft.targetCappedForPlanner
            : brief.targetKcal >= PlanDraft.plannerMaxKcal;
        final target = formatThousands(brief.targetKcal);
        final budget = formatPeso(brief.budgetPhp, decimals: 0);
        final day = ready ? week[_day.clamp(0, week.length - 1)] : null;
        return MpPage(
          content: [
            if (widget.onBack != null) ...[
              MpBackHeader(
                label: savedAt == null ? 'STORES' : 'YOUR WEEKS',
                onBack: widget.onBack!,
              ),
              const SizedBox(height: 9),
            ],
            Semantics(
              header: true,
              child: Text(
                savedAt == null ? 'This week' : 'Saved week',
                style: MpTypography.h1().copyWith(color: c.ink, height: 1.05),
              ),
            ),
            const SizedBox(height: 11),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                MpPill(
                  label: capped
                      ? '$target kcal/day (planner max)'
                      : '$target kcal/day',
                  accent: MpAccent.annatto,
                ),
                MpPill(label: '≤ $budget', accent: MpAccent.green),
              ],
            ),
            if (ready) ..._saving(plan),
            const SizedBox(height: 20),
            if (day == null)
              _PlanStateCard(
                status: plan.status,
                target: target,
                budget: budget,
                failure: plan.failure,
                onRetry: plan.canRetry ? plan.retry : null,
                onBack: widget.onBack,
              )
            else ...[
              MpDayStrip(
                days: [for (final d in week!) d.weekday],
                dayNumbers: savedAt == null
                    ? [
                        for (var i = 0; i < week.length; i++)
                          monday.add(Duration(days: i)).day,
                      ]
                    : null,
                selected: _day,
                onSelect: (i) => setState(() => _day = i),
              ),
              const SizedBox(height: 13),
              Text(
                '${day.weekday.label} · ${formatThousands(day.kcal)} kcal · '
                '${formatPeso(day.pricePhp, decimals: 0)}',
                style: MpTypography.label().copyWith(
                  color: c.faint,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 3),
              // TODO(meal-bank): calories are computed from USDA FoodData
              // Central energy per ingredient times the recipe amounts, but
              // the amounts are estimates and the prices are placeholders.
              // Drop this line when both are checked.
              Text(
                'Calories and prices are rough estimates for now.',
                style: MpTypography.label().copyWith(
                  color: c.faint,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 14),
              if (plan.notice != null) ...[
                MpNotice(plan.notice!),
                const SizedBox(height: MpSpacing.cardGap),
              ],
              if (swapping != null && swapping.$1 != day.weekday) ...[
                MpNotice(
                  "Swapping ${swapping.$1.label}'s "
                  '${swapping.$2.label.toLowerCase()}. Swaps on other meals '
                  'wait until it is done.',
                ),
                const SizedBox(height: MpSpacing.cardGap),
              ],
              for (final (i, meal) in day.meals.indexed) ...[
                if (i > 0) const SizedBox(height: MpSpacing.cardGap),
                MpMealCard(
                  key: ValueKey('${day.weekday.name}-${meal.slot.name}'),
                  meal: meal,
                  swapping: swapping == (day.weekday, meal.slot),
                  // The card in flight keeps a live button so keyboard focus
                  // stays on it; the controller ignores a second swap.
                  onSwap: plan.canSwap || swapping == (day.weekday, meal.slot)
                      ? () => plan.swap(day.weekday, meal.slot)
                      : null,
                ),
              ],
            ],
          ],
          footer: ready
              ? MpCta(label: 'See grocery list', onPressed: widget.onGrocery)
              : null,
        );
      },
    );
  }

  /// The control that keeps this week, and under it why it could not be.
  List<Widget> _saving(WeekPlanController plan) {
    final saved = widget.saved;
    final id = plan.planId;
    if (saved == null || id == null) return const [];
    final savedAt = widget.savedAt;
    final state = saved.stateOf(id);
    final failure = saved.saveFailureOf(id);
    // A kept week is saved again after a swap by itself, so it stays Saved.
    // The server saves a week from its plan, so without one it cannot.
    final canSave =
        state == SaveState.unsaved && plan.swapping == null && !plan.isGone;
    final day = savedAt == null
        ? null
        : formatDay(savedAt.toLocal(), now: clock.now());
    return [
      const SizedBox(height: MpSpacing.xs),
      Align(
        alignment: Alignment.centerLeft,
        child: Semantics(
          liveRegion: true,
          child: MpPillButton(
            label: switch (state) {
              SaveState.unsaved => 'Save week',
              SaveState.saving => 'Saving',
              SaveState.saved => day == null ? 'Saved' : 'Saved $day',
            },
            icon: state == SaveState.saved
                ? LucideIcons.bookmarkCheck
                : LucideIcons.bookmark,
            accent: MpAccent.annatto,
            onTap: canSave ? () => widget.onSave?.call(id) : null,
          ),
        ),
      ),
      if (failure != null) ...[
        const SizedBox(height: MpSpacing.xs),
        MpNotice(failure, icon: LucideIcons.triangleAlert),
      ],
    ];
  }
}

/// What the screen shows instead of meals while the recommender is working
/// or after it failed: the cause, and the one thing to do next.
class _PlanStateCard extends StatelessWidget {
  const _PlanStateCard({
    required this.status,
    required this.target,
    required this.budget,
    required this.failure,
    required this.onRetry,
    this.onBack,
  });

  final PlanStatus status;
  final String target;
  final String budget;

  /// What went wrong, in words fit to show; null falls back to a general line.
  final String? failure;
  final VoidCallback? onRetry;

  /// Offered instead of Try again when a retry cannot help.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final c = context.mp;
    final failed = status == PlanStatus.failed;
    return MpCard(
      radius: MpRadius.cardLg,
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (failed)
            Icon(LucideIcons.triangleAlert, size: 22, color: c.annattoDeep)
          else
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: c.annatto,
              ),
            ),
          const SizedBox(height: 14),
          // A live region, so the change from building to failed is spoken.
          Semantics(
            liveRegion: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  failed
                      ? "We couldn't build your week."
                      : 'Building your week',
                  style: MpTypography.rowTitle().copyWith(color: c.ink),
                ),
                const SizedBox(height: 6),
                Text(
                  failed
                      ? failure ??
                            'Your stats and stores are still here. Check your '
                                'connection and try again.'
                      : 'Matching meals to your $target kcal target and '
                            '$budget weekly budget from the stores you '
                            'picked.',
                  style: MpTypography.body().copyWith(color: c.muted),
                ),
              ],
            ),
          ),
          if (failed && onRetry != null) ...[
            const SizedBox(height: 16),
            MpCta(
              label: 'Try again',
              icon: LucideIcons.refreshCw,
              iconLeading: true,
              onPressed: onRetry,
            ),
          ] else if (failed && onBack != null) ...[
            const SizedBox(height: 16),
            MpCta(
              label: 'Go back',
              icon: LucideIcons.arrowLeft,
              iconLeading: true,
              onPressed: onBack,
            ),
          ],
        ],
      ),
    );
  }
}
