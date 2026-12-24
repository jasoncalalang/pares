import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mealpal_ph/data/sample_week.dart';
import 'package:mealpal_ph/mealpal_ph.dart';
import 'package:mealpal_ph/state/week_plan_controller.dart';

import 'fakes.dart';

PlanBrief brief({int budget = 2500}) => PlanBrief(
  targetKcal: 2000,
  budgetPhp: budget,
  goal: Goal.maintain,
  storeIds: ['puregold'],
);

PlanSnapshot building({String id = 'p1', List<DayPlan>? week}) =>
    PlanSnapshot(id: id, status: PlanStatus.building, week: week);

PlanSnapshot ready({String id = 'p1', List<DayPlan>? week, String? message}) =>
    PlanSnapshot(
      id: id,
      status: PlanStatus.ready,
      week: week ?? sampleWeek(),
      message: message,
    );

PlannerException err(
  PlannerErrorKind k, {
  String? message,
  List<String> problems = const [],
}) => PlannerException(k, message: message, problems: problems);

/// Scripted planner: each call pops the next reply (a snapshot, an exception,
/// or a Future of either) from its queue.
class FakePlanner implements Planner {
  final starts = <PlanBrief>[];
  final fetches = <String>[];
  final swaps = <(String, Weekday, MealSlot)>[];
  final startReplies = <Object>[];
  final fetchReplies = <Object>[];
  final swapReplies = <Object>[];

  Future<PlanSnapshot> _next(List<Object> q) async {
    final r = q.removeAt(0);
    final v = r is Future ? await r : r;
    if (v is PlannerException) throw v;
    return v as PlanSnapshot;
  }

  @override
  Future<PlanSnapshot> start(PlanBrief b) {
    starts.add(b);
    return _next(startReplies);
  }

  @override
  Future<PlanSnapshot> fetch(String id) {
    fetches.add(id);
    return _next(fetchReplies);
  }

  @override
  Future<PlanSnapshot> swap(
    String id,
    Weekday day,
    MealSlot slot, {
    String? note,
  }) {
    swaps.add((id, day, slot));
    return _next(swapReplies);
  }
}

PlannerException network() => err(PlannerErrorKind.network);

/// Answers building after [latency] each time.
class _SlowPlanner implements Planner {
  _SlowPlanner(this.async, this.latency);
  final FakeAsync async;
  final Duration latency;
  int fetches = 0;

  @override
  Future<PlanSnapshot> start(PlanBrief b) async => building();

  @override
  Future<PlanSnapshot> fetch(String id) async {
    fetches++;
    await Future<void>.delayed(latency);
    return building();
  }

  @override
  Future<PlanSnapshot> swap(String id, Weekday d, MealSlot s, {String? note}) =>
      throw UnimplementedError();
}

const two = Duration(seconds: 2);

void main() {
  late FakePlanner planner;
  setUp(() => planner = FakePlanner());

  test('build shows building, then the week once the planner is ready', () {
    fakeAsync((async) {
      planner.startReplies.add(building());
      planner.fetchReplies.addAll([building(), ready()]);
      final c = WeekPlanController(planner);
      c.build(brief());
      expect(c.status, PlanStatus.building);
      expect(c.week, isNull);
      expect(c.brief, brief());
      async.flushMicrotasks();
      expect(planner.fetches, isEmpty);
      async.elapse(two);
      expect(planner.fetches, ['p1']);
      expect(c.status, PlanStatus.building);
      async.elapse(two);
      expect(c.status, PlanStatus.ready);
      expect(c.week, hasLength(7));
      expect(c.notice, isNull);
      expect(c.failure, isNull);
      async.elapse(const Duration(minutes: 1));
      expect(planner.fetches, hasLength(2));
      c.dispose();
    });
  });

  test('a plan that is ready at once needs no polling', () {
    fakeAsync((async) {
      planner.startReplies.add(ready());
      final c = WeekPlanController(planner)..build(brief());
      async.flushMicrotasks();
      expect(c.status, PlanStatus.ready);
      expect(planner.fetches, isEmpty);
      c.dispose();
    });
  });

  test('build is a no-op for the same brief while building or ready', () {
    fakeAsync((async) {
      planner.startReplies.add(building());
      planner.fetchReplies.add(ready());
      final c = WeekPlanController(planner)..build(brief());
      async.flushMicrotasks();
      c.build(brief());
      expect(planner.starts, hasLength(1));
      async.elapse(two);
      expect(c.status, PlanStatus.ready);
      c.build(brief());
      async.flushMicrotasks();
      expect(planner.starts, hasLength(1));
      expect(c.status, PlanStatus.ready);
      c.dispose();
    });
  });

  test('a different brief drops the old plan and starts a new one', () {
    fakeAsync((async) {
      planner.startReplies.addAll([ready(), building(id: 'p2')]);
      final c = WeekPlanController(planner)..build(brief());
      async.flushMicrotasks();
      expect(c.status, PlanStatus.ready);
      c.build(brief(budget: 3000));
      expect(c.status, PlanStatus.building);
      expect(c.week, isNull);
      async.flushMicrotasks();
      expect(planner.starts.last.budgetPhp, 3000);
      c.dispose();
    });
  });

  test('a failed plan shows the server message', () {
    fakeAsync((async) {
      planner.startReplies.add(building());
      planner.fetchReplies.add(
        const PlanSnapshot(
          id: 'p1',
          status: PlanStatus.failed,
          message: 'The planner ran out of meals under that budget.',
        ),
      );
      final c = WeekPlanController(planner)..build(brief());
      async.elapse(two);
      expect(c.status, PlanStatus.failed);
      expect(c.failure, 'The planner ran out of meals under that budget.');
      expect(c.week, isNull);
      c.dispose();
    });
  });

  test('a failed plan with no message still says something honest', () {
    fakeAsync((async) {
      planner.startReplies.add(
        const PlanSnapshot(id: 'p1', status: PlanStatus.failed),
      );
      final c = WeekPlanController(planner)..build(brief());
      async.flushMicrotasks();
      expect(c.status, PlanStatus.failed);
      expect(c.failure, isNotEmpty);
      expect(c.failure, isNot(contains('\u2014')));
      c.dispose();
    });
  });

  test('each error kind gets plain copy on the failed card', () {
    final copies = <PlannerErrorKind, String>{};
    for (final kind in PlannerErrorKind.values) {
      fakeAsync((async) {
        final p = FakePlanner()
          ..startReplies.add(
            err(
              kind,
              message: 'raw server words',
              problems: ['budgetPhp too low'],
            ),
          );
        final c = WeekPlanController(p)..build(brief());
        async.flushMicrotasks();
        expect(c.status, PlanStatus.failed, reason: kind.name);
        copies[kind] = c.failure!;
        c.dispose();
      });
    }
    expect(copies[PlannerErrorKind.network], contains('connection'));
    expect(copies[PlannerErrorKind.rejected], isNot(contains('budgetPhp')));
    expect(copies[PlannerErrorKind.unauthorized], contains('app'));
    // Planning sends no sign-in, so a server that asks for one is one this
    // app cannot use: the same words as a refused app key.
    expect(
      copies.remove(PlannerErrorKind.signedOut),
      copies[PlannerErrorKind.unauthorized],
    );
    expect(copies.values.toSet(), hasLength(copies.length));
    for (final c in copies.values) {
      expect(c, isNot(contains('\u2014')));
      expect(c, isNot(contains('Exception')));
    }
  });

  test('gives up after three minutes with an honest failure', () {
    fakeAsync((async) {
      planner.startReplies.add(building());
      planner.fetchReplies.addAll(List.generate(200, (_) => building()));
      final c = WeekPlanController(planner)..build(brief());
      async.elapse(const Duration(minutes: 2, seconds: 58));
      expect(c.status, PlanStatus.building);
      async.elapse(const Duration(seconds: 4));
      expect(c.status, PlanStatus.failed);
      expect(c.failure, contains('3 minutes'));
      final polls = planner.fetches.length;
      async.elapse(const Duration(minutes: 5));
      expect(planner.fetches.length, polls);
      c.dispose();
    });
  });

  test('a rejected brief shows plain words, no field names, and no retry', () {
    fakeAsync((async) {
      planner.startReplies.add(
        err(
          PlannerErrorKind.rejected,
          problems: [
            'targetKcal must be between 1,200 and 4,500.',
            'budgetPhp must be at least \u20b1500.',
          ],
        ),
      );
      final c = WeekPlanController(planner)..build(brief());
      async.flushMicrotasks();
      expect(c.status, PlanStatus.failed);
      expect(c.failure, isNot(contains('targetKcal')));
      expect(c.failure, isNot(contains('budgetPhp')));
      expect(c.failure, isNot(contains('..')));
      expect(c.failure, isNot(contains('.;')));
      expect(c.canRetry, isFalse);
      c.retry();
      async.flushMicrotasks();
      expect(planner.starts, hasLength(1));
      c.dispose();
    });
  });

  test('other failures can be retried', () {
    fakeAsync((async) {
      planner.startReplies.add(err(PlannerErrorKind.unavailable));
      final c = WeekPlanController(planner)..build(brief());
      async.flushMicrotasks();
      expect(c.canRetry, isTrue);
      c.dispose();
    });
  });

  test('one 5xx between two polls does not kill the plan', () {
    fakeAsync((async) {
      planner.startReplies.add(building());
      planner.fetchReplies.addAll([
        err(PlannerErrorKind.unavailable),
        network(),
        ready(),
      ]);
      final c = WeekPlanController(planner)..build(brief());
      async.elapse(two * 3);
      expect(c.status, PlanStatus.ready);
      c.dispose();
    });
  });

  test('gives up by elapsed time even when each poll is slow', () {
    fakeAsync((async) {
      final slow = _SlowPlanner(async, const Duration(seconds: 3));
      final c = WeekPlanController(slow)..build(brief());
      async.elapse(const Duration(minutes: 3, seconds: 7));
      expect(c.status, PlanStatus.failed);
      expect(c.failure, contains('3 minutes'));
      expect(slow.fetches, lessThan(45));
      c.dispose();
    });
  });

  test('survives three dropped polls in a row, fails on the fourth', () {
    fakeAsync((async) {
      planner.startReplies.add(building());
      planner.fetchReplies.addAll([
        err(PlannerErrorKind.network),
        err(PlannerErrorKind.network),
        err(PlannerErrorKind.network),
        building(),
        err(PlannerErrorKind.network),
        err(PlannerErrorKind.network),
        err(PlannerErrorKind.network),
        ready(),
      ]);
      final c = WeekPlanController(planner)..build(brief());
      async.elapse(two * 8);
      // The success in the middle reset the count.
      expect(c.status, PlanStatus.ready);
      c.dispose();
    });
    fakeAsync((async) {
      final p = FakePlanner()
        ..startReplies.add(building())
        ..fetchReplies.addAll(
          List.generate(10, (_) => err(PlannerErrorKind.network)),
        );
      final c = WeekPlanController(p)..build(brief());
      async.elapse(two * 3);
      expect(c.status, PlanStatus.building);
      async.elapse(two);
      expect(c.status, PlanStatus.failed);
      expect(c.failure, contains('connection'));
      c.dispose();
    });
  });

  test('a poll error that is not the network fails the plan at once', () {
    fakeAsync((async) {
      planner.startReplies.add(building());
      planner.fetchReplies.add(err(PlannerErrorKind.notFound));
      final c = WeekPlanController(planner)..build(brief());
      async.elapse(two);
      expect(c.status, PlanStatus.failed);
      c.dispose();
    });
  });

  test('retry starts the last brief again from scratch', () {
    fakeAsync((async) {
      planner.startReplies.addAll([
        err(PlannerErrorKind.unavailable),
        ready(id: 'p2'),
      ]);
      final c = WeekPlanController(planner)..build(brief());
      async.flushMicrotasks();
      expect(c.status, PlanStatus.failed);
      c.retry();
      expect(c.status, PlanStatus.building);
      expect(c.failure, isNull);
      async.flushMicrotasks();
      expect(c.status, PlanStatus.ready);
      expect(planner.starts, [brief(), brief()]);
      c.dispose();
    });
  });

  test('build with the same brief after a failure starts again', () {
    fakeAsync((async) {
      planner.startReplies.addAll([err(PlannerErrorKind.network), ready()]);
      final c = WeekPlanController(planner)..build(brief());
      async.flushMicrotasks();
      c.build(brief());
      async.flushMicrotasks();
      expect(c.status, PlanStatus.ready);
      c.dispose();
    });
  });

  test('retry before any build does nothing', () {
    final c = WeekPlanController(planner)..retry();
    expect(planner.starts, isEmpty);
    c.dispose();
  });

  test('an older plan never overwrites a newer one', () {
    fakeAsync((async) {
      final slow = Completer<PlanSnapshot>();
      planner.startReplies.addAll([slow.future, ready(id: 'new')]);
      final c = WeekPlanController(planner)..build(brief());
      async.flushMicrotasks();
      c.build(brief(budget: 4000));
      async.flushMicrotasks();
      expect(c.status, PlanStatus.ready);
      final newWeek = c.week;
      slow.complete(ready(id: 'old', week: sampleWeek().take(2).toList()));
      async.flushMicrotasks();
      expect(c.week, same(newWeek));
      expect(c.brief!.budgetPhp, 4000);
      c.dispose();
    });
  });

  test('an older polling loop stops when a newer build starts', () {
    fakeAsync((async) {
      planner.startReplies.addAll([building(id: 'old'), ready(id: 'new')]);
      planner.fetchReplies.addAll(List.generate(5, (_) => building(id: 'old')));
      final c = WeekPlanController(planner)..build(brief());
      async.flushMicrotasks();
      c.build(brief(budget: 4000));
      async.elapse(const Duration(minutes: 1));
      expect(planner.fetches, isEmpty);
      expect(c.status, PlanStatus.ready);
      c.dispose();
    });
  });

  group('swap', () {
    test('keeps the week visible, marks the card, then shows the new meal', () {
      fakeAsync((async) {
        final swapped = sampleWeek();
        planner.startReplies.add(ready());
        planner.swapReplies.add(building(week: sampleWeek()));
        planner.fetchReplies.addAll([
          building(week: sampleWeek()),
          ready(week: swapped.reversed.toList()),
        ]);
        final c = WeekPlanController(planner)..build(brief());
        async.flushMicrotasks();
        final before = c.week;
        c.swap(Weekday.wed, MealSlot.lunch);
        expect(c.swapping, (Weekday.wed, MealSlot.lunch));
        expect(c.status, PlanStatus.ready);
        expect(c.week, same(before));
        async.flushMicrotasks();
        expect(planner.swaps.single, ('p1', Weekday.wed, MealSlot.lunch));
        // Second swap while one is in flight is ignored.
        c.swap(Weekday.thu, MealSlot.dinner);
        async.flushMicrotasks();
        expect(planner.swaps, hasLength(1));
        async.elapse(two);
        expect(c.swapping, isNotNull);
        expect(c.week, same(before));
        async.elapse(two);
        expect(c.swapping, isNull);
        expect(c.week, isNot(same(before)));
        expect(c.status, PlanStatus.ready);
        c.dispose();
      });
    });

    test('a swap that is ready at once needs no polling', () {
      fakeAsync((async) {
        planner.startReplies.add(ready());
        planner.swapReplies.add(ready(week: sampleWeek().reversed.toList()));
        final c = WeekPlanController(planner)..build(brief());
        async.flushMicrotasks();
        c.swap(Weekday.mon, MealSlot.snack);
        async.flushMicrotasks();
        expect(c.swapping, isNull);
        expect(c.week!.first.weekday, Weekday.sun);
        expect(planner.fetches, isEmpty);
        c.dispose();
      });
    });

    test('a message on the ready record becomes a notice, week unchanged', () {
      fakeAsync((async) {
        planner.startReplies.add(ready());
        planner.swapReplies.add(
          ready(
            message: 'No other dinner fits the budget, so Monday dinner stays.',
          ),
        );
        final c = WeekPlanController(planner)..build(brief());
        async.flushMicrotasks();
        c.swap(Weekday.mon, MealSlot.dinner);
        async.flushMicrotasks();
        expect(
          c.notice,
          'No other dinner fits the budget, so Monday dinner stays.',
        );
        expect(c.status, PlanStatus.ready);
        expect(c.swapping, isNull);
        c.dispose();
      });
    });

    test('the notice clears on the next swap', () {
      fakeAsync((async) {
        planner.startReplies.add(ready());
        planner.swapReplies.addAll([
          ready(message: 'Nothing changed.'),
          building(),
        ]);
        final c = WeekPlanController(planner)..build(brief());
        async.flushMicrotasks();
        c.swap(Weekday.mon, MealSlot.dinner);
        async.flushMicrotasks();
        expect(c.notice, isNotNull);
        c.swap(Weekday.mon, MealSlot.dinner);
        expect(c.notice, isNull);
        c.dispose();
      });
    });

    test('409 becomes a notice and the plan stays ready', () {
      fakeAsync((async) {
        planner.startReplies.add(ready());
        planner.swapReplies.add(err(PlannerErrorKind.busy, message: 'busy'));
        final c = WeekPlanController(planner)..build(brief());
        async.flushMicrotasks();
        final week = c.week;
        c.swap(Weekday.mon, MealSlot.lunch);
        async.flushMicrotasks();
        expect(c.status, PlanStatus.ready);
        expect(c.week, same(week));
        expect(c.notice, contains('Try the swap again'));
        expect(c.swapping, isNull);
        c.dispose();
      });
    });

    test('other errors become a notice and the old week stays', () {
      for (final kind in PlannerErrorKind.values) {
        fakeAsync((async) {
          final p = FakePlanner()
            ..startReplies.add(ready())
            ..swapReplies.add(err(kind, problems: ['bad slot']));
          final c = WeekPlanController(p)..build(brief());
          async.flushMicrotasks();
          final week = c.week;
          c.swap(Weekday.mon, MealSlot.lunch);
          async.flushMicrotasks();
          if (kind == PlannerErrorKind.notFound) return;
          expect(c.status, PlanStatus.ready, reason: kind.name);
          expect(c.week, same(week), reason: kind.name);
          expect(c.notice, isNotEmpty, reason: kind.name);
          expect(c.notice, isNot(contains('\u2014')));
          expect(c.swapping, isNull, reason: kind.name);
          c.dispose();
        });
      }
    });

    test('a swap that never finishes gives up with a notice, week kept', () {
      fakeAsync((async) {
        planner.startReplies.add(ready());
        planner.swapReplies.add(building());
        planner.fetchReplies.addAll(List.generate(200, (_) => building()));
        final c = WeekPlanController(planner)..build(brief());
        async.flushMicrotasks();
        final week = c.week;
        c.swap(Weekday.mon, MealSlot.lunch);
        async.elapse(const Duration(minutes: 4));
        expect(c.swapping, isNull);
        expect(c.notice, contains('3 minutes'));
        expect(c.week, same(week));
        expect(c.status, PlanStatus.ready);
        c.dispose();
      });
    });

    test('a 404 on a swap fails the plan so Try again appears', () {
      fakeAsync((async) {
        planner.startReplies.add(ready());
        planner.swapReplies.add(err(PlannerErrorKind.notFound));
        final c = WeekPlanController(planner)..build(brief());
        async.flushMicrotasks();
        c.swap(Weekday.mon, MealSlot.lunch);
        async.flushMicrotasks();
        expect(c.status, PlanStatus.failed);
        expect(c.canRetry, isTrue);
        expect(c.swapping, isNull);
        planner.startReplies.add(ready(id: 'p2'));
        c.retry();
        async.flushMicrotasks();
        expect(c.status, PlanStatus.ready);
        c.dispose();
      });
    });

    test('an unclear swap failure does not claim the week is unchanged', () {
      fakeAsync((async) {
        planner.startReplies.add(ready());
        planner.swapReplies.add(err(PlannerErrorKind.network));
        final c = WeekPlanController(planner)..build(brief());
        async.flushMicrotasks();
        c.swap(Weekday.mon, MealSlot.lunch);
        async.flushMicrotasks();
        expect(c.notice, isNot(contains('unchanged')));
        expect(c.notice, contains('may'));
        c.dispose();
      });
      fakeAsync((async) {
        final p = FakePlanner()
          ..startReplies.add(ready())
          ..swapReplies.add(building())
          ..fetchReplies.add(err(PlannerErrorKind.badResponse));
        final c = WeekPlanController(p)..build(brief());
        async.flushMicrotasks();
        c.swap(Weekday.mon, MealSlot.lunch);
        async.elapse(two);
        expect(c.notice, isNot(contains('unchanged')));
        c.dispose();
      });
    });

    test('a swap that never finishes does not claim the week is unchanged', () {
      fakeAsync((async) {
        planner.startReplies.add(ready());
        planner.swapReplies.add(building());
        planner.fetchReplies.addAll(List.generate(200, (_) => building()));
        final c = WeekPlanController(planner)..build(brief());
        async.flushMicrotasks();
        c.swap(Weekday.mon, MealSlot.lunch);
        async.elapse(const Duration(minutes: 4));
        expect(c.notice, isNot(contains('unchanged')));
        c.dispose();
      });
    });

    test('a 400 on a swap is proof the week is unchanged', () {
      fakeAsync((async) {
        planner.startReplies.add(ready());
        planner.swapReplies.add(err(PlannerErrorKind.rejected));
        final c = WeekPlanController(planner)..build(brief());
        async.flushMicrotasks();
        c.swap(Weekday.mon, MealSlot.lunch);
        async.flushMicrotasks();
        expect(c.notice, contains('unchanged'));
        c.dispose();
      });
    });

    test('is ignored unless the plan is ready', () {
      fakeAsync((async) {
        planner.startReplies.add(building());
        final c = WeekPlanController(planner);
        c.swap(Weekday.mon, MealSlot.lunch);
        c.build(brief());
        async.flushMicrotasks();
        c.swap(Weekday.mon, MealSlot.lunch);
        async.flushMicrotasks();
        expect(planner.swaps, isEmpty);
        expect(c.swapping, isNull);
        c.dispose();
      });
    });

    test('a new build cancels a swap in flight', () {
      fakeAsync((async) {
        final slow = Completer<PlanSnapshot>();
        planner.startReplies.addAll([ready(), ready(id: 'p2')]);
        planner.swapReplies.add(slow.future);
        final c = WeekPlanController(planner)..build(brief());
        async.flushMicrotasks();
        c.swap(Weekday.mon, MealSlot.lunch);
        async.flushMicrotasks();
        c.build(brief(budget: 5000));
        expect(c.swapping, isNull);
        async.flushMicrotasks();
        final week = c.week;
        slow.complete(ready(week: sampleWeek().take(1).toList()));
        async.flushMicrotasks();
        expect(c.week, same(week));
        expect(c.notice, isNull);
        c.dispose();
      });
    });
  });

  group('dispose', () {
    test('stops polling and never notifies afterwards', () {
      fakeAsync((async) {
        planner.startReplies.add(building());
        planner.fetchReplies.addAll(List.generate(20, (_) => building()));
        final c = WeekPlanController(planner)..build(brief());
        async.elapse(two);
        final polls = planner.fetches.length;
        var pings = 0;
        c.addListener(() => pings++);
        c.dispose();
        async.elapse(const Duration(minutes: 1));
        expect(planner.fetches.length, polls);
        expect(pings, 0);
      });
    });

    test('an answer that lands after dispose is dropped quietly', () {
      fakeAsync((async) {
        final slow = Completer<PlanSnapshot>();
        planner.startReplies.add(slow.future);
        final c = WeekPlanController(planner)..build(brief());
        async.flushMicrotasks();
        c.dispose();
        slow.complete(ready());
        async.flushMicrotasks();
        expect(async.nonPeriodicTimerCount, 0);
      });
    });
  });

  test('notifies listeners as the plan moves', () {
    fakeAsync((async) {
      planner.startReplies.add(ready());
      final c = WeekPlanController(planner);
      var pings = 0;
      c.addListener(() => pings++);
      c.build(brief());
      expect(pings, 1);
      async.flushMicrotasks();
      expect(pings, 2);
      c.dispose();
    });
  });

  group('a week opened from the saved ones', () {
    List<DayPlan> other() {
      final week = sampleWeek();
      final day = week.first;
      final lunch = day.meals[1];
      return [
        DayPlan(
          weekday: day.weekday,
          meals: [
            day.meals.first,
            PlannedMeal(
              id: 'another-dish',
              slot: lunch.slot,
              name: 'Another dish',
              kcal: lunch.kcal,
              pricePhp: lunch.pricePhp,
            ),
            ...day.meals.skip(2),
          ],
        ),
        ...week.skip(1),
      ];
    }

    const closed =
        'This week can no longer be changed. Its meals and grocery list are '
        'still here.';

    test('shows at once, and can be swapped once the planner has it', () {
      fakeAsync((async) {
        final changed = <String>[];
        planner.fetchReplies.add(ready());
        final c = WeekPlanController(planner, onWeekChanged: changed.add)
          ..open(savedWeek('p1'));
        expect(c.status, PlanStatus.ready);
        expect(c.week, hasLength(7));
        expect(c.brief, savedBrief);
        expect(c.planId, 'p1');
        expect(c.canSwap, isFalse);
        c.swap(Weekday.mon, MealSlot.lunch);
        expect(planner.swaps, isEmpty);
        async.flushMicrotasks();
        expect(c.canSwap, isTrue);
        expect(c.notice, isNull);
        expect(changed, isEmpty);

        planner.swapReplies.add(ready(week: other()));
        c.swap(Weekday.mon, MealSlot.lunch);
        async.flushMicrotasks();
        expect(c.week!.first.meals[1].id, 'another-dish');
        expect(changed, ['p1']);
        c.dispose();
      });
    });

    test('takes a swap that finished after it was saved', () {
      fakeAsync((async) {
        final changed = <String>[];
        planner.fetchReplies.addAll([
          building(week: sampleWeek()),
          ready(week: other()),
        ]);
        final c = WeekPlanController(planner, onWeekChanged: changed.add)
          ..open(savedWeek('p1'));
        async.flushMicrotasks();
        expect(c.canSwap, isFalse);
        expect(c.notice, 'The planner is still finishing a swap in this week.');
        async.elapse(two);
        expect(c.week!.first.meals[1].id, 'another-dish');
        expect(c.notice, isNull);
        expect(c.canSwap, isTrue);
        expect(changed, ['p1']);
        c.dispose();
      });
    });

    test('takes an earlier swap that was not saved, also when the last one '
        'changed nothing', () {
      fakeAsync((async) {
        final changed = <String>[];
        planner.fetchReplies.add(
          ready(week: other(), message: 'No other lunch fits.'),
        );
        final c = WeekPlanController(planner, onWeekChanged: changed.add)
          ..open(savedWeek('p1'));
        async.flushMicrotasks();
        expect(c.week!.first.meals[1].id, 'another-dish');
        // About a swap from before the week was opened.
        expect(c.notice, isNull);
        expect(c.canSwap, isTrue);
        expect(changed, ['p1']);
        c.dispose();
      });
    });

    test('a plan the planner lost leaves the week readable', () {
      fakeAsync((async) {
        for (final reply in [
          err(PlannerErrorKind.notFound),
          const PlanSnapshot(id: 'p1', status: PlanStatus.failed),
        ]) {
          planner.fetchReplies.add(reply);
          final c = WeekPlanController(planner)..open(savedWeek('p1'));
          async.flushMicrotasks();
          expect(c.status, PlanStatus.ready);
          expect(c.week, hasLength(7));
          expect(c.canSwap, isFalse);
          expect(c.notice, closed);
          c.dispose();
        }
      });
    });

    test('no connection does not take swaps away', () {
      fakeAsync((async) {
        planner.fetchReplies.add(network());
        final c = WeekPlanController(planner)..open(savedWeek('p1'));
        async.flushMicrotasks();
        expect(c.canSwap, isTrue);
        expect(c.notice, isNull);
        c.dispose();
      });
    });

    test('a swap on a plan that is gone never loses the week', () {
      fakeAsync((async) {
        planner.fetchReplies.add(ready());
        final c = WeekPlanController(planner)..open(savedWeek('p1'));
        async.flushMicrotasks();
        planner.swapReplies.add(err(PlannerErrorKind.notFound));
        c.swap(Weekday.mon, MealSlot.lunch);
        async.flushMicrotasks();
        expect(c.status, PlanStatus.ready);
        expect(c.week, hasLength(7));
        expect(c.swapping, isNull);
        expect(c.canSwap, isFalse);
        expect(c.notice, closed);
        c.dispose();
      });
    });

    test('opened again while its swap runs, it keeps the swap, and the week '
        'whatever comes of it', () {
      fakeAsync((async) {
        for (final (reply, dish, notice) in [
          (ready(week: other()), 'another-dish', null),
          (err(PlannerErrorKind.notFound), 'tinola', closed),
        ]) {
          final changed = <String>[];
          final answer = Completer<Object>();
          planner.startReplies.add(ready());
          planner.swapReplies.add(answer.future);
          final c = WeekPlanController(planner, onWeekChanged: changed.add)
            ..build(brief());
          async.flushMicrotasks();
          c
            ..swap(Weekday.mon, MealSlot.lunch)
            ..open(savedWeek('p1'));
          expect(c.swapping, (Weekday.mon, MealSlot.lunch));
          expect(planner.fetches, isEmpty);
          answer.complete(reply);
          async.flushMicrotasks();
          expect(c.swapping, isNull);
          expect(c.status, PlanStatus.ready);
          expect(c.week!.first.meals[1].id, dish);
          expect(c.notice, notice);
          expect(changed, dish == 'another-dish' ? ['p1'] : isEmpty);
          c.dispose();
        }
      });
    });
  });

  test('opened again while a swap runs, an earlier swap that was not saved is '
      'announced once that swap ends, however it ends', () {
    fakeAsync((async) {
      final before = sampleWeek();
      final swapped = [
        DayPlan(
          weekday: before.first.weekday,
          meals: before.first.meals.reversed.toList(),
        ),
        ...before.skip(1),
      ];
      for (final reply in [
        ready(week: swapped, message: 'No other lunch fits.'),
        err(PlannerErrorKind.unavailable),
        err(PlannerErrorKind.busy),
        err(PlannerErrorKind.notFound),
      ]) {
        final changed = <String>[];
        final answer = Completer<Object>();
        planner.fetchReplies.add(ready());
        planner.swapReplies
          ..add(ready(week: swapped))
          ..add(answer.future);
        final c = WeekPlanController(planner, onWeekChanged: changed.add)
          ..open(savedWeek('p1'));
        async.flushMicrotasks();
        c.swap(Weekday.mon, MealSlot.breakfast);
        async.flushMicrotasks();
        expect(changed, ['p1']);
        // That save failed, so the saved copy is still the one from before.
        c
          ..swap(Weekday.mon, MealSlot.lunch)
          ..open(savedWeek('p1'));
        expect(changed, ['p1']);
        answer.complete(reply);
        async.flushMicrotasks();
        expect(changed, ['p1', 'p1'], reason: '$reply');
        expect(c.week!.first.meals.first.id, swapped.first.meals.first.id);
        c.dispose();
      }
    });
  });

  test('told that its plan is gone it keeps the week, and the same choices '
      'start a new plan', () {
    fakeAsync((async) {
      planner.startReplies
        ..add(ready())
        ..add(ready(id: 'p2'));
      final c = WeekPlanController(planner)..build(brief());
      async.flushMicrotasks();
      c.planGone('another');
      expect(c.canSwap, isTrue);
      c.planGone('p1');
      expect(c.canSwap, isFalse);
      expect(c.isGone, isTrue);
      expect(c.week, hasLength(7));
      expect(
        c.notice,
        'This week can no longer be changed. Its meals and grocery list are '
        'still here. To save it, go back and build it again.',
      );
      c.build(brief());
      async.flushMicrotasks();
      expect(c.planId, 'p2');
      expect(c.isGone, isFalse);
      expect(c.canSwap, isTrue);
      c.dispose();
    });
  });

  test('a swap in a new plan is announced, its first build is not', () {
    fakeAsync((async) {
      final changed = <String>[];
      planner.startReplies.add(ready());
      final c = WeekPlanController(planner, onWeekChanged: changed.add);
      expect(c.canSwap, isFalse);
      c.build(brief());
      async.flushMicrotasks();
      expect(c.planId, 'p1');
      expect(c.canSwap, isTrue);
      expect(changed, isEmpty);
      planner.swapReplies.add(ready());
      c.swap(Weekday.mon, MealSlot.lunch);
      expect(c.canSwap, isFalse);
      async.flushMicrotasks();
      // The same dishes came back: nothing to save again.
      expect(changed, isEmpty);
      c.dispose();
    });
  });
}
