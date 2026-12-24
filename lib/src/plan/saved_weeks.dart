import 'plan_models.dart';
import 'planner.dart';

/// A saved week as the list shows it, without its meals.
class SavedWeekSummary {
  const SavedWeekSummary({
    required this.planId,
    required this.savedAt,
    required this.brief,
  });

  final String planId;

  /// When it was first saved, in UTC. Saving it again keeps this.
  final DateTime savedAt;

  /// What it was planned from.
  final PlanBrief brief;
}

/// A week someone kept, with its meals as they were saved.
class SavedWeek extends SavedWeekSummary {
  const SavedWeek({
    required super.planId,
    required super.savedAt,
    required super.brief,
    required this.week,
  });

  final List<DayPlan> week;
}

/// The weeks a signed-in person keeps on the server. Every call takes their
/// access token and is about them; a refusal is a [PlannerException], with
/// [PlannerErrorKind.signedOut] when the token does not hold.
abstract interface class SavedWeeks {
  /// The last saved first.
  Future<List<SavedWeekSummary>> list(String accessToken);

  Future<SavedWeek> read(String accessToken, String planId);

  /// Keeps the plan's week as the server has it now, in place of an earlier
  /// save of the same plan.
  Future<SavedWeek> save(String accessToken, String planId);

  Future<void> remove(String accessToken, String planId);

  /// Deletes the person's sign-in and every week they saved.
  Future<void> deleteAccount(String accessToken);
}
