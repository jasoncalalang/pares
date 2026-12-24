import 'package:http/http.dart' as http;

import 'plan_json.dart';
import 'plan_models.dart';
import 'planner.dart';
import 'server_api.dart';

/// A [Planner] that talks to the MealPal server (see server/README.md).
///
/// Every call is one request. The server keeps no state between them, so
/// callers poll [fetch] to move a plan along. The calls follow the API
/// contract in server/openapi.json (`api_contract_test.dart` holds them to it).
class HttpPlanner implements Planner {
  HttpPlanner(
    Uri baseUrl, {
    String? appKey,
    http.Client? client,
    Duration requestTimeout = const Duration(seconds: 20),
  }) : _api = ServerApi(
         baseUrl,
         appKey: appKey,
         client: client,
         requestTimeout: requestTimeout,
       );

  final ServerApi _api;

  @override
  Future<PlanSnapshot> start(PlanBrief brief) async => planSnapshotFromJson(
    await _api.send('POST', ['plans'], body: brief.toJson()),
  );

  @override
  Future<PlanSnapshot> fetch(String id) async =>
      planSnapshotFromJson(await _api.send('GET', ['plans', id]));

  @override
  Future<PlanSnapshot> swap(
    String id,
    Weekday day,
    MealSlot slot, {
    String? note,
  }) async => planSnapshotFromJson(
    await _api.send(
      'POST',
      ['plans', id, 'swaps'],
      body: {'weekday': day.name, 'slot': slot.name, 'note': ?note},
    ),
  );

  void close() => _api.close();
}
