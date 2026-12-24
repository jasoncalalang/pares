import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../mealpal_ph.dart';

/// Holds the week's plan for the This week screen and drives a [Planner]:
/// starts a plan, polls it until it is ready, and runs meal swaps. It also
/// holds a week opened from the saved ones ([open]), which it never loses:
/// when the planner no longer has the plan, the week stays and swaps end.
///
/// One instance lives next to the PlanDraft for the whole flow. The screen
/// only reads its state and calls [build], [retry] and [swap].
class WeekPlanController extends ChangeNotifier {
  WeekPlanController(
    this._planner, {
    this.pollEvery = const Duration(seconds: 2),
    this.giveUpAfter = const Duration(minutes: 3),
    this.onWeekChanged,
    Future<void> Function(Duration)? wait,
  }) : _wait = wait ?? ((d) => Future<void>.delayed(d));

  /// Dropped or 5xx polls in a row that a plan survives.
  static const int tolerableNetworkErrors = 3;

  final Planner _planner;
  final Duration pollEvery;
  final Duration giveUpAfter;

  /// Told the plan's id when its week changes after it was first shown.
  final void Function(String planId)? onWeekChanged;
  final Future<void> Function(Duration) _wait;

  PlanBrief? _brief;
  PlanStatus _status = PlanStatus.building;
  List<DayPlan>? _week;
  String? _planId;
  String? _notice;
  String? _failure;
  bool _rejected = false;
  (Weekday, MealSlot)? _swapping;

  /// The week came from [open], so it outlives its plan.
  bool _opened = false;

  /// The saved copy of a week that was opened again while a swap ran here. An
  /// earlier swap may be missing from it, so it is what the week is held
  /// against when the swap ends.
  List<DayPlan>? _kept;

  /// Whether the planner still has an opened week's plan is not known yet.
  bool _checking = false;

  /// The planner no longer has this week's plan.
  bool _closed = false;

  /// Bumped by every new plan and by dispose. A loop that finds its number
  /// stale stops without touching state.
  int _generation = 0;
  bool _disposed = false;

  /// The brief the current plan was asked for, or null before the first
  /// [build].
  PlanBrief? get brief => _brief;

  /// The current plan's id, once the planner has given it one.
  String? get planId => _planId;

  PlanStatus get status => _status;

  /// Null while a first plan builds or after it failed.
  List<DayPlan>? get week => _week;

  /// A line to show above the meals: why a swap changed nothing or did not
  /// go through. Cleared by the next action.
  String? get notice => _notice;

  /// Copy for the failed card; set only while [status] is failed.
  String? get failure => _failure;

  /// Whether Try again can help. False when the server refused the brief
  /// itself: the same brief would be refused again.
  bool get canRetry => !_rejected;

  /// The day and slot of the swap in flight, or null.
  (Weekday, MealSlot)? get swapping => _swapping;

  /// Whether [swap] would do anything now.
  bool get canSwap =>
      _status == PlanStatus.ready &&
      _planId != null &&
      _swapping == null &&
      !_checking &&
      !_closed;

  /// Plans [brief]. Does nothing when this brief is already building or
  /// ready; otherwise drops the old plan and starts a new one.
  void build(PlanBrief brief) {
    if (_disposed) return;
    if (_brief == brief &&
        !_closed &&
        (_status == PlanStatus.building || _status == PlanStatus.ready)) {
      return;
    }
    _begin(brief);
  }

  /// Starts the last brief again from scratch.
  void retry() {
    final brief = _brief;
    if (_disposed || brief == null || _rejected) return;
    _begin(brief);
  }

  /// Whether the planner no longer has this week's plan.
  bool get isGone => _closed;

  /// Shows [saved] at once, then asks the planner whether its plan can still
  /// be changed and whether a swap finished after it was saved. A swap that
  /// already runs here on the same plan goes on instead.
  void open(SavedWeek saved) {
    if (_disposed) return;
    if (_planId == saved.planId && _swapping != null) {
      _opened = true;
      _kept = saved.week;
      return;
    }
    _reset(saved.brief);
    _status = PlanStatus.ready;
    _week = saved.week;
    _planId = saved.planId;
    _opened = true;
    _checking = true;
    notifyListeners();
    unawaited(_runCheck(++_generation, saved.planId));
  }

  /// Asks the planner for a different meal in [slot] on [day]. Only when
  /// [canSwap]. The week stays on screen.
  void swap(Weekday day, MealSlot slot) {
    final id = _planId;
    if (_disposed || !canSwap || id == null) return;
    _notice = null;
    _swapping = (day, slot);
    notifyListeners();
    unawaited(_runSwap(++_generation, id, day, slot));
  }

  /// Something else found that the planner no longer has the plan [planId].
  void planGone(String planId) {
    if (_disposed || _planId != planId || _status != PlanStatus.ready) return;
    _close();
    notifyListeners();
  }

  void _begin(PlanBrief brief) {
    _reset(brief);
    notifyListeners();
    unawaited(_runBuild(++_generation, brief));
  }

  void _reset(PlanBrief brief) {
    _brief = brief;
    _status = PlanStatus.building;
    _week = null;
    _planId = null;
    _notice = null;
    _failure = null;
    _rejected = false;
    _swapping = null;
    _opened = false;
    _kept = null;
    _checking = false;
    _closed = false;
  }

  Future<void> _runCheck(int gen, String id) async {
    try {
      var snap = await _planner.fetch(id);
      if (gen != _generation) return;
      if (snap.status == PlanStatus.building) {
        _notice = 'The planner is still finishing a swap in this week.';
        notifyListeners();
        snap = await _poll(gen, snap);
        if (gen != _generation) return;
        _notice = null;
      }
      final week = snap.week;
      if (snap.status != PlanStatus.ready || week == null) {
        _close();
      } else {
        // Its message is about a swap from before this week was opened.
        _take(id, week);
      }
    } on PlannerException catch (e) {
      if (gen != _generation) return;
      _notice = null;
      if (e.kind == PlannerErrorKind.notFound) _close();
    } on _GaveUp {
      if (gen != _generation) return;
      _notice = null;
    }
    _checking = false;
    notifyListeners();
  }

  /// Shows [week] and reports it when its meals are not the ones on screen,
  /// or not those of the saved copy.
  void _take(String id, List<DayPlan> week) {
    final before = _kept ?? _week;
    _kept = null;
    _week = week;
    if (before == null || !listEquals(_meals(before), _meals(week))) {
      onWeekChanged?.call(id);
    }
  }

  static List<Object> _meals(List<DayPlan> week) => [
    for (final d in week)
      for (final m in d.meals) (d.weekday, m.slot, m.id, m.name, m.servings),
  ];

  /// Keeps the week readable after its plan is gone.
  void _close() {
    const gone =
        'This week can no longer be changed. Its meals and grocery list are '
        'still here.';
    _closed = true;
    _notice = _opened ? gone : '$gone To save it, go back and build it again.';
  }

  Future<void> _runBuild(int gen, PlanBrief brief) async {
    try {
      var snap = await _planner.start(brief);
      if (gen != _generation) return;
      _planId = snap.id;
      snap = await _poll(gen, snap);
      if (gen != _generation) return;
      if (snap.status == PlanStatus.ready && snap.week != null) {
        _status = PlanStatus.ready;
        _week = snap.week;
        _notice = snap.message;
      } else {
        _fail(snap.message ?? _unfinishedCopy);
      }
    } on PlannerException catch (e) {
      if (gen != _generation) return;
      _fail(_kindCopy(e));
      _rejected = e.kind == PlannerErrorKind.rejected;
    } on _GaveUp {
      if (gen != _generation) return;
      _fail('Your week was not ready after $_giveUpFor. Try again.');
    }
    notifyListeners();
  }

  Future<void> _runSwap(int gen, String id, Weekday day, MealSlot slot) async {
    // Once the server has accepted the swap its turn goes on whatever the
    // app sees, so later failures cannot prove the week is unchanged.
    var accepted = false;
    try {
      var snap = await _planner.swap(id, day, slot);
      accepted = true;
      if (gen != _generation) return;
      snap = await _poll(gen, snap);
      if (gen != _generation) return;
      final week = snap.week;
      if (snap.status == PlanStatus.ready && week != null) _take(id, week);
      _notice = snap.message;
    } on PlannerException catch (e) {
      if (gen != _generation) return;
      if (e.kind == PlannerErrorKind.notFound && _opened) {
        _close();
      } else if (e.kind == PlannerErrorKind.notFound) {
        // The server lost the plan: show the failed card and Try again.
        _fail(_kindCopy(e));
      } else {
        _notice = _swapCopy(e, certain: !accepted && _proves(e));
      }
    } on _GaveUp {
      if (gen != _generation) return;
      _notice =
          'The swap was not done after $_giveUpFor. It may still finish, so '
          'check this week again in a moment.';
    }
    _swapping = null;
    final week = _week;
    if (_kept != null && week != null) _take(id, week);
    notifyListeners();
  }

  /// Follows [first] until it is no longer building. Returns the last
  /// snapshot, or throws; returns early (stale) when a newer plan took over.
  Future<PlanSnapshot> _poll(int gen, PlanSnapshot first) async {
    var snap = first;
    final started = clock.now();
    var dropped = 0;
    while (snap.status == PlanStatus.building) {
      if (clock.now().difference(started) >= giveUpAfter) {
        throw const _GaveUp();
      }
      await _wait(pollEvery);
      if (gen != _generation) return snap;
      try {
        snap = await _planner.fetch(snap.id);
        dropped = 0;
      } on PlannerException catch (e) {
        if (gen != _generation) return snap;
        final transient =
            e.kind == PlannerErrorKind.network ||
            e.kind == PlannerErrorKind.unavailable;
        if (!transient || ++dropped > tolerableNetworkErrors) {
          rethrow;
        }
      }
      if (gen != _generation) return snap;
    }
    return snap;
  }

  void _fail(String copy) {
    _status = PlanStatus.failed;
    _failure = copy;
    _week = null;
  }

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }

  static const _unfinishedCopy =
      'The planner could not build your week. Try again.';

  String get _giveUpFor {
    final m = giveUpAfter.inMinutes;
    if (m < 1) return '${giveUpAfter.inSeconds} seconds';
    return '$m minute${m == 1 ? '' : 's'}';
  }

  /// Answers that prove the server did not start the swap.
  bool _proves(PlannerException e) =>
      e.kind == PlannerErrorKind.rejected ||
      e.kind == PlannerErrorKind.unauthorized ||
      e.kind == PlannerErrorKind.notFound ||
      e.kind == PlannerErrorKind.busy;

  String _swapCopy(PlannerException e, {required bool certain}) {
    if (e.kind == PlannerErrorKind.busy) {
      return 'The planner is still working on your week. Try the swap again '
          'in a moment.';
    }
    if (certain) {
      return 'Could not swap that meal, so your week is unchanged. '
          '${_kindCopy(e)}';
    }
    return 'We could not confirm the swap. It may still go through, so check '
        'this week again in a moment.';
  }

  String _kindCopy(PlannerException e) {
    switch (e.kind) {
      case PlannerErrorKind.network:
        return 'Could not reach the planner. Check your connection and try '
            'again.';
      case PlannerErrorKind.rejected:
        return 'The planner could not use these choices. Go back and check '
            'your budget and stores, then build the week again.';
      case PlannerErrorKind.unauthorized || PlannerErrorKind.signedOut:
        return 'The planner did not accept this app. It may be out of date or '
            'set up wrong. Update the app and try again.';
      case PlannerErrorKind.notFound:
        return 'The planner lost track of this plan. Try again to build a '
            'new one.';
      case PlannerErrorKind.busy:
        return 'The planner is busy with this plan. Try again in a moment.';
      case PlannerErrorKind.unavailable:
        return 'The planner is not available right now. Try again in a '
            'minute.';
      case PlannerErrorKind.badResponse:
        return 'The planner sent an answer the app could not read. Try '
            'again.';
    }
  }
}

/// Polling ran past [WeekPlanController.giveUpAfter].
class _GaveUp implements Exception {
  const _GaveUp();
}
