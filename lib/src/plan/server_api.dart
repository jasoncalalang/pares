import 'dart:convert';

import 'package:http/http.dart' as http;

import '../http_exchange.dart';
import 'plan_json.dart';
import 'planner.dart';

/// One request at a time to the MealPal server (see server/README.md), with
/// every refusal turned into a [PlannerException]. The API contract is
/// server/openapi.json.
class ServerApi {
  ServerApi(
    this.baseUrl, {
    this.appKey,
    http.Client? client,
    this.requestTimeout = const Duration(seconds: 20),
  }) : _client = client ?? http.Client();

  /// The server's root. May end in a slash or carry a path prefix.
  final Uri baseUrl;

  /// Sent as `X-MealPal-Key` when not empty.
  final String? appKey;

  final Duration requestTimeout;
  final http.Client _client;

  /// The API version this app speaks. An installed app keeps calling it
  /// after the server moves on, so the server must keep answering it.
  static const _version = 'v1';

  /// Sends the request and returns the answer's JSON, null when it has none.
  /// [signIn] is the access token of whoever is signed in.
  Future<Object?> send(
    String method,
    List<String> parts, {
    Map<String, Object?>? body,
    String? signIn,
  }) async {
    final request = http.Request(method, _url(parts));
    final key = appKey;
    if (key != null && key.isNotEmpty) request.headers['X-MealPal-Key'] = key;
    if (signIn != null) request.headers['Authorization'] = 'Bearer $signIn';
    request.headers['Accept'] = 'application/json';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.body = jsonEncode(body);
    }

    final response = await exchange(_client, request, requestTimeout);
    if (response == null) {
      throw const PlannerException(
        PlannerErrorKind.network,
        message: 'The server did not answer.',
      );
    }

    final decoded = jsonBody(response);
    final status = response.statusCode;
    if (status >= 200 && status < 300) return decoded;

    final kind = switch (status) {
      400 => PlannerErrorKind.rejected,
      401 when response.headers.containsKey('www-authenticate') =>
        PlannerErrorKind.signedOut,
      401 => PlannerErrorKind.unauthorized,
      404 => PlannerErrorKind.notFound,
      409 => PlannerErrorKind.busy,
      >= 500 => PlannerErrorKind.unavailable,
      _ => PlannerErrorKind.badResponse,
    };
    throw PlannerException(
      kind,
      message: errorMessageFromJson(decoded),
      problems: kind == PlannerErrorKind.rejected
          ? errorProblemsFromJson(decoded)
          : const [],
    );
  }

  void close() => _client.close();

  Uri _url(List<String> parts) => baseUrl.replace(
    pathSegments: [
      ...baseUrl.pathSegments.where((s) => s.isNotEmpty),
      _version,
      ...parts,
    ],
    query: null,
    fragment: null,
  );
}
