import 'dart:async';

import 'package:flutter/foundation.dart';

import '../mealpal_ph.dart';
import 'account_controller.dart';

enum SaveState { unsaved, saving, saved }

/// The weeks the signed-in person keeps: the list on Your weeks, and which
/// plans are saved. Only [save] keeps a week; a week that is already kept is
/// saved again when it changes ([weekChanged]).
///
/// Its calls run one after another, so that an earlier answer never undoes a
/// later one: a save cannot bring back a week that was just removed. When the
/// person changes, everything here goes and late answers are dropped.
class SavedWeeksController extends ChangeNotifier {
  SavedWeeksController(this._account, this._server)
    : _userId = _account.userId {
    _account.addListener(_onAccount);
  }

  final AccountController _account;
  final SavedWeeks _server;

  /// Told a plan's id when a save finds that the planner no longer has it.
  void Function(String planId)? onPlanGone;

  String? _userId;

  /// Bumped when the person changes.
  int _person = 0;
  Future<void> _queue = Future.value();
  bool _disposed = false;

  List<SavedWeekSummary>? _weeks;
  bool _loading = false;
  String? _failure;
  final Set<String> _saved = {};
  final Map<String, int> _saving = {};
  final Map<String, String> _saveFailures = {};
  final Set<String> _removing = {};

  /// The last saved first; null until they have loaded once.
  List<SavedWeekSummary>? get weeks => _weeks;

  bool get loading => _loading;

  /// Why the last [load] failed, in words fit to show.
  String? get failure => _failure;

  SaveState stateOf(String? planId) {
    if (_saving.containsKey(planId)) return SaveState.saving;
    return _saved.contains(planId) ? SaveState.saved : SaveState.unsaved;
  }

  /// Why [planId]'s last save failed, in words fit to show.
  String? saveFailureOf(String? planId) => _saveFailures[planId];

  Future<void> load() async {
    if (_loading) return;
    final person = _person;
    _loading = true;
    _failure = null;
    notifyListeners();
    try {
      final weeks = await _inTurn(_server.list);
      if (person != _person) return;
      _weeks = weeks;
      // A week whose last save failed is there as it was before that.
      _saved
        ..clear()
        ..addAll([
          for (final w in weeks)
            if (!_saveFailures.containsKey(w.planId)) w.planId,
        ]);
    } on PlannerException catch (e) {
      if (person != _person) return;
      _failure = _copy(e, 'load your weeks');
    }
    _loading = false;
    notifyListeners();
  }

  /// Keeps the plan's week as the planner has it when the call gets there.
  Future<void> save(String planId) async {
    final person = _person;
    _saveFailures.remove(planId);
    _saving.update(planId, (n) => n + 1, ifAbsent: () => 1);
    notifyListeners();
    String? failure;
    var gone = false;
    try {
      final week = await _inTurn((token) => _server.save(token, planId));
      if (person == _person) _list(week);
    } on PlannerException catch (e) {
      failure = _saveCopy(e);
      gone = e.kind == PlannerErrorKind.notFound;
    }
    if (person != _person) {
      if (failure == null || !_account.wasSignedOut) return;
      _saveFailures[planId] =
          'You were signed out. Sign in again to save this week.';
      notifyListeners();
      return;
    }
    // With another save of this week waiting, that one decides.
    if (_saving.update(planId, (n) => n - 1) > 0) return;
    _saving.remove(planId);
    if (failure == null) {
      _saved.add(planId);
    } else {
      _saved.remove(planId);
      _saveFailures[planId] = failure;
    }
    notifyListeners();
    if (gone) onPlanGone?.call(planId);
  }

  /// Puts [week] in the list, when there is one, where its day belongs.
  void _list(SavedWeek week) {
    final weeks = _weeks;
    if (weeks == null) return;
    final others = [
      for (final w in weeks)
        if (w.planId != week.planId) w,
    ];
    final older = others.indexWhere((w) => w.savedAt.isBefore(week.savedAt));
    _weeks = others..insert(older < 0 ? others.length : older, week);
  }

  /// Saves a kept week again after a swap; does nothing for any other.
  void weekChanged(String planId) {
    if (_removing.contains(planId)) return;
    if (stateOf(planId) != SaveState.unsaved) unawaited(save(planId));
  }

  /// Reads a saved week, or says why it could not. Both are null when the
  /// person changed meanwhile.
  Future<(SavedWeek?, String?)> open(String planId) async {
    final person = _person;
    try {
      final week = await _inTurn((token) => _server.read(token, planId));
      if (person != _person) return (null, null);
      _saved.add(planId);
      _saveFailures.remove(planId);
      notifyListeners();
      return (week, null);
    } on PlannerException catch (e) {
      if (person != _person) return (null, null);
      if (e.kind != PlannerErrorKind.notFound) {
        return (null, _copy(e, 'open that week'));
      }
      _drop(planId);
      return (null, 'That week is no longer saved.');
    }
  }

  /// Returns why it failed, or null when the week is gone.
  Future<String?> remove(String planId) async {
    final person = _person;
    _removing.add(planId);
    try {
      await _inTurn((token) => _server.remove(token, planId));
      if (person == _person) _drop(planId);
      return null;
    } on PlannerException catch (e) {
      return person == _person ? _copy(e, 'remove that week') : null;
    } finally {
      if (person == _person) _removing.remove(planId);
    }
  }

  /// Deletes the sign-in and every saved week, then signs out here. Returns
  /// why it failed, or null when it is done.
  Future<String?> deleteAccount() async {
    final person = _person;
    try {
      await _inTurn(_server.deleteAccount);
    } on PlannerException catch (e) {
      return person == _person ? _copy(e, 'delete your account') : null;
    }
    if (person == _person) await _account.forget();
    return null;
  }

  Future<T> _inTurn<T>(Future<T> Function(String accessToken) run) {
    final person = _person;
    final result = _queue.then((_) {
      // Someone else's by now: their token must not carry this call.
      if (person != _person) {
        throw const PlannerException(PlannerErrorKind.signedOut);
      }
      return _account.call(run);
    });
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  void _drop(String planId) {
    _saved.remove(planId);
    _saveFailures.remove(planId);
    _weeks = _weeks?.where((w) => w.planId != planId).toList();
    notifyListeners();
  }

  void _onAccount() {
    if (_account.userId == _userId) return;
    _userId = _account.userId;
    _person++;
    _queue = Future.value();
    _weeks = null;
    _loading = false;
    _failure = null;
    _saved.clear();
    _saving.clear();
    _saveFailures.clear();
    _removing.clear();
    notifyListeners();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _account.removeListener(_onAccount);
    super.dispose();
  }

  String _saveCopy(PlannerException e) => switch (e.kind) {
    PlannerErrorKind.busy =>
      'This week is still being changed. Save it again in a moment.',
    PlannerErrorKind.notFound =>
      'The planner no longer has this week, so it cannot be saved. Go back '
          'and build it again to save it.',
    _ => _copy(e, 'save this week'),
  };

  String _copy(PlannerException e, String what) => switch (e.kind) {
    PlannerErrorKind.network =>
      'Could not $what. Check your connection and try again.',
    PlannerErrorKind.unavailable =>
      'Could not $what right now. Try again in a minute.',
    PlannerErrorKind.signedOut =>
      'Could not $what, because your sign-in was not accepted. Sign out, '
          'then sign in again.',
    _ =>
      'Could not $what. The app may be out of date. Update it and try '
          'again.',
  };
}
