import '../nutrition/calorie_target.dart';
import 'plan_models.dart';
import 'planner.dart';
import 'saved_weeks.dart';

PlannerException _bad(String what) => PlannerException(
  PlannerErrorKind.badResponse,
  message: 'Unreadable plan: $what.',
);

/// Reads the server's PlanRecord. Anything unexpected is a
/// [PlannerErrorKind.badResponse], never a half-built plan.
PlanSnapshot planSnapshotFromJson(Object? json) {
  final record = _map(json, 'plan');
  final status = _byName(PlanStatus.values, record['status'], 'status');
  final weekJson = record['week'];
  return PlanSnapshot(
    id: _string(record['id'], 'id'),
    status: status,
    week: weekJson == null ? null : _week(weekJson),
    message: _optionalString(record['message'], 'message'),
  );
}

/// Reads the server's SavedWeeks.
List<SavedWeekSummary> savedWeeksFromJson(Object? json) {
  final weeks = _map(json, 'list')['weeks'];
  if (weeks is! List) throw _bad('the list has no weeks');
  return [
    for (final w in weeks.map((w) => _map(w, 'saved week')))
      SavedWeekSummary(
        planId: _string(w['planId'], 'planId'),
        savedAt: _instant(w['savedAt'], 'savedAt'),
        brief: _brief(w['request']),
      ),
  ];
}

/// Reads the server's SavedWeek.
SavedWeek savedWeekFromJson(Object? json) {
  final w = _map(json, 'saved week');
  return SavedWeek(
    planId: _string(w['planId'], 'planId'),
    savedAt: _instant(w['savedAt'], 'savedAt'),
    brief: _brief(w['request']),
    week: _week(w['week']),
  );
}

/// The `message` of an error body, or null when there is none.
String? errorMessageFromJson(Object? json) {
  if (json is Map && json['message'] is String) {
    return json['message'] as String;
  }
  return null;
}

/// The `problems` of a 400 body, or an empty list.
List<String> errorProblemsFromJson(Object? json) {
  if (json is Map && json['problems'] is List) {
    return [
      for (final p in json['problems'] as List)
        if (p is String) p,
    ];
  }
  return const [];
}

PlanBrief _brief(Object? json) {
  final r = _map(json, 'request');
  final stores = r['storeIds'];
  if (stores is! List) throw _bad('request has no stores');
  return PlanBrief(
    targetKcal: _int(r['targetKcal'], 'targetKcal'),
    budgetPhp: _int(r['budgetPhp'], 'budgetPhp'),
    goal: _byName(Goal.values, r['goal'], 'goal'),
    storeIds: [for (final s in stores) _string(s, 'store id')],
  );
}

DateTime _instant(Object? v, String what) {
  final at = v is String ? DateTime.tryParse(v) : null;
  if (at == null) throw _bad('$what is not a time');
  return at.toUtc();
}

List<DayPlan> _week(Object? json) {
  final days = _map(json, 'week')['days'];
  if (days is! List) throw _bad('week has no days');
  return [for (final d in days) _day(d)];
}

DayPlan _day(Object? json) {
  final day = _map(json, 'day');
  final meals = day['meals'];
  if (meals is! List) throw _bad('day has no meals');
  return DayPlan(
    weekday: _byName(Weekday.values, day['weekday'], 'weekday'),
    meals: [for (final m in meals) _meal(m)],
  );
}

PlannedMeal _meal(Object? json) {
  final meal = _map(json, 'meal');
  return PlannedMeal(
    slot: _byName(MealSlot.values, meal['slot'], 'slot'),
    id: _string(meal['id'], 'meal id'),
    name: _string(meal['name'], 'meal name'),
    kcal: _int(meal['kcal'], 'kcal'),
    pricePhp: _int(meal['pricePhp'], 'pricePhp'),
    image: _optionalString(meal['image'], 'image'),
    servings: _servings(meal['servings']),
    ingredients: _ingredients(meal['ingredients']),
  );
}

List<MealIngredient> _ingredients(Object? v) {
  if (v == null) return const [];
  if (v is! List) throw _bad('ingredients is not a list');
  return [for (final i in v) _ingredient(i)];
}

MealIngredient _ingredient(Object? json) {
  final i = _map(json, 'ingredient');
  return MealIngredient(
    id: _string(i['id'], 'ingredient id'),
    name: _string(i['name'], 'ingredient name'),
    kind: _byName(GroceryKind.values, i['kind'], 'ingredient kind'),
    unit: _byName(IngredientUnit.values, i['unit'], 'ingredient unit'),
    qty: _num(i['qty'], 'ingredient qty'),
    pricePhp: _num(i['pricePhp'], 'ingredient price'),
  );
}

double _num(Object? v, String what) {
  if (v is num) return v.toDouble();
  throw _bad('$what is not a number');
}

Map<String, Object?> _map(Object? json, String what) {
  if (json is Map<String, Object?>) return json;
  if (json is Map) return json.cast<String, Object?>();
  throw _bad('$what is not an object');
}

String _string(Object? v, String what) {
  if (v is String) return v;
  throw _bad('$what is missing');
}

String? _optionalString(Object? v, String what) {
  if (v == null) return null;
  if (v is String) return v;
  throw _bad('$what is not text');
}

double _servings(Object? v) {
  if (v == null) return 1;
  if (v is num && v > 0) return v.toDouble();
  throw _bad('servings is not a positive number');
}

int _int(Object? v, String what) {
  if (v is int) return v;
  throw _bad('$what is not a whole number');
}

T _byName<T extends Enum>(List<T> values, Object? v, String what) {
  for (final e in values) {
    if (e.name == v) return e;
  }
  throw _bad('unknown $what');
}
