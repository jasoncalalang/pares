import 'dart:convert';

import 'package:http/http.dart' as http;

/// Sends [request] and reads the whole answer, all within [limit]. Null when
/// no answer came.
///
/// Timeouts, socket and client failures are Exceptions. An Error is a bug in
/// this code, not a bad connection, so it propagates.
Future<http.Response?> exchange(
  http.Client client,
  http.Request request,
  Duration limit,
) async {
  try {
    return await (() async {
      return http.Response.fromStream(await client.send(request));
    })().timeout(limit);
  } on Exception {
    return null;
  }
}

/// The body as JSON, or null when it is not.
Object? jsonBody(http.Response response) {
  try {
    return jsonDecode(utf8.decode(response.bodyBytes));
  } on FormatException {
    return null;
  }
}
