import 'package:http/http.dart' as http;

import 'plan_json.dart';
import 'saved_weeks.dart';
import 'server_api.dart';

/// [SavedWeeks] on the MealPal server.
class HttpSavedWeeks implements SavedWeeks {
  HttpSavedWeeks(Uri baseUrl, {String? appKey, http.Client? client})
    : _api = ServerApi(baseUrl, appKey: appKey, client: client);

  final ServerApi _api;

  @override
  Future<List<SavedWeekSummary>> list(String accessToken) async =>
      savedWeeksFromJson(
        await _api.send('GET', ['saved-weeks'], signIn: accessToken),
      );

  @override
  Future<SavedWeek> read(String accessToken, String planId) async =>
      savedWeekFromJson(
        await _api.send('GET', ['saved-weeks', planId], signIn: accessToken),
      );

  @override
  Future<SavedWeek> save(String accessToken, String planId) async =>
      savedWeekFromJson(
        await _api.send('PUT', ['saved-weeks', planId], signIn: accessToken),
      );

  @override
  Future<void> remove(String accessToken, String planId) =>
      _api.send('DELETE', ['saved-weeks', planId], signIn: accessToken);

  @override
  Future<void> deleteAccount(String accessToken) =>
      _api.send('DELETE', ['account'], signIn: accessToken);

  void close() => _api.close();
}
