import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mealpal_ph/mealpal_ph.dart';
import 'package:test/test.dart';

const _request = {
  'targetKcal': 2087,
  'budgetPhp': 2500,
  'goal': 'lose',
  'storeIds': ['puregold', 'palengke'],
};

const _summary = {
  'planId': 'p1',
  'savedAt': '2026-12-24T08:00:00.123456Z',
  'request': _request,
};

const _saved = {
  ..._summary,
  'week': {
    'days': [
      {
        'weekday': 'mon',
        'meals': [
          {
            'slot': 'lunch',
            'id': 'tinola',
            'name': 'Tinola',
            'kcal': 640,
            'pricePhp': 95,
            'image': 'tinola',
            'servings': 1.25,
            'ingredients': <Object>[],
          },
        ],
        'kcal': 640,
        'pricePhp': 95,
      },
    ],
    'pricePhp': 95,
  },
};

final _brief = PlanBrief(
  targetKcal: 2087,
  budgetPhp: 2500,
  goal: Goal.lose,
  storeIds: ['palengke', 'puregold'],
);

(HttpSavedWeeks, List<http.Request>) _answering(
  int status,
  Object? body, {
  Map<String, String> headers = const {},
}) {
  final seen = <http.Request>[];
  final weeks = HttpSavedWeeks(
    Uri.parse('http://host:8090'),
    appKey: 'key',
    client: MockClient((r) async {
      seen.add(r);
      return http.Response(
        body == null ? '' : jsonEncode(body),
        status,
        headers: headers,
      );
    }),
  );
  return (weeks, seen);
}

Matcher _error(PlannerErrorKind kind) =>
    throwsA(isA<PlannerException>().having((e) => e.kind, 'kind', kind));

void main() {
  test('lists the weeks with what each was planned from', () async {
    final (weeks, seen) = _answering(200, {
      'weeks': [_summary],
    });
    final list = await weeks.list('token');
    expect(list.single.planId, 'p1');
    expect(list.single.savedAt, DateTime.utc(2026, 12, 24, 8, 0, 0, 123, 456));
    expect(list.single.brief, _brief);
    expect(seen.single.method, 'GET');
    expect(seen.single.url.toString(), 'http://host:8090/v1/saved-weeks');
  });

  test('every call carries the app key and the sign-in', () async {
    final (weeks, seen) = _answering(200, _saved);
    await weeks.read('token', 'p1');
    await weeks.save('token', 'p1');
    await weeks.remove('token', 'p1');
    await weeks.deleteAccount('token');
    expect(
      [for (final r in seen) '${r.method} ${r.url.path}'],
      [
        'GET /v1/saved-weeks/p1',
        'PUT /v1/saved-weeks/p1',
        'DELETE /v1/saved-weeks/p1',
        'DELETE /v1/account',
      ],
    );
    for (final r in seen) {
      expect(r.headers['X-MealPal-Key'], 'key');
      expect(r.headers['Authorization'], 'Bearer token');
      expect(r.body, isEmpty);
    }
  });

  test('reads a saved week with its meals', () async {
    final (weeks, _) = _answering(200, _saved);
    for (final week in [
      await weeks.read('token', 'p1'),
      await weeks.save('token', 'p1'),
    ]) {
      expect(week.planId, 'p1');
      expect(week.brief, _brief);
      expect(week.savedAt, DateTime.utc(2026, 12, 24, 8, 0, 0, 123, 456));
      expect(week.week.single.meals.single.name, 'Tinola');
      expect(week.week.single.meals.single.servings, 1.25);
    }
  });

  test('a removal and a deletion need no body in the answer', () async {
    final (weeks, _) = _answering(204, null);
    await weeks.remove('token', 'p1');
    await weeks.deleteAccount('token');
  });

  test('a stale sign-in is told from a wrong app key', () async {
    final (stale, _) = _answering(
      401,
      {'message': 'The sign-in has expired.'},
      headers: {'www-authenticate': 'Bearer'},
    );
    await expectLater(stale.list('t'), _error(PlannerErrorKind.signedOut));
    final (wrongKey, _) = _answering(401, {'message': 'Wrong key.'});
    await expectLater(
      wrongKey.list('t'),
      _error(PlannerErrorKind.unauthorized),
    );
  });

  test('an answer that is not a saved week is a bad response', () async {
    for (final body in <Object?>[
      null,
      <Object>[],
      {..._saved, 'savedAt': 'yesterday'},
      {..._saved, 'savedAt': null},
      {..._saved, 'request': null},
      {
        ..._saved,
        'request': {..._request, 'goal': 'bulk'},
      },
      {
        ..._saved,
        'request': {
          ..._request,
          'storeIds': [1],
        },
      },
      {..._saved, 'week': null},
    ]) {
      final (weeks, _) = _answering(200, body);
      await expectLater(
        weeks.read('t', 'p1'),
        _error(PlannerErrorKind.badResponse),
        reason: '$body',
      );
    }
    final (weeks, _) = _answering(200, {'weeks': null});
    await expectLater(weeks.list('t'), _error(PlannerErrorKind.badResponse));
  });
}
