import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// A failed request: either the server refused it ([status] set) or the server
/// could not be reached ([status] is null). [message] is safe to show.
class ApiException implements Exception {
  final int? status;
  final String code;
  final String message;

  const ApiException(this.code, this.message, {this.status});

  bool get isNetworkError => status == null;

  @override
  String toString() => message;
}

/// The text to show for [error]: the server's own explanation when there is
/// one, otherwise [fallback].
String apiErrorMessage(Object error, String fallback) =>
    error is ApiException ? error.message : fallback;

class ApiClient {
  static const int port = int.fromEnvironment('GCPOS_PORT', defaultValue: 4310);

  /// Loopback only: the API has no TLS, so it is never used over a network.
  static const String baseUrl = 'http://127.0.0.1:$port';

  static const Duration _timeout = Duration(seconds: 8);

  /// Replaced in tests.
  static http.Client httpClient = http.Client();

  /// Called once when the server no longer accepts the current session.
  static void Function()? onSessionEnded;

  static String? _token;
  static int? _currentUserId;

  static bool get isSignedIn => _token != null;
  static int? get currentUserId => _currentUserId;

  /// The token is kept in memory only, so closing the app signs out.
  static void startSession({required String token, required int userId}) {
    _token = token;
    _currentUserId = userId;
  }

  static void clearSession() {
    _token = null;
    _currentUserId = null;
  }

  static Future<dynamic> getJson(String path) => _send('GET', path);

  static Future<Map<String, dynamic>> postJson(
    String path,
    Map<String, dynamic> body,
  ) async => _asMap(await _send('POST', path, body));

  static Future<Map<String, dynamic>> putJson(
    String path,
    Map<String, dynamic> body,
  ) async => _asMap(await _send('PUT', path, body));

  static Future<void> delete(String path) => _send('DELETE', path);

  static Map<String, dynamic> _asMap(dynamic decoded) =>
      decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};

  static Future<dynamic> _send(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    final sentToken = _token;
    final request = http.Request(method, Uri.parse('$baseUrl$path'));
    if (sentToken != null) {
      request.headers['Authorization'] = 'Bearer $sentToken';
    }
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }

    final http.Response response;
    try {
      response = await httpClient
          .send(request)
          .then(http.Response.fromStream)
          .timeout(_timeout);
    } on TimeoutException {
      throw const ApiException(
        'TIMEOUT',
        'The server did not answer in time. Try again.',
      );
    } catch (_) {
      throw const ApiException(
        'UNREACHABLE',
        'The local server is not reachable.',
      );
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.isEmpty) return null;
      try {
        return jsonDecode(response.body);
      } on FormatException {
        throw const ApiException(
          'INVALID_RESPONSE',
          'The server sent an unexpected answer.',
        );
      }
    }

    // Only the session that sent the request may be ended by its answer: a late
    // 401 must not sign out somebody who signed in meanwhile.
    if (response.statusCode == 401 &&
        sentToken != null &&
        sentToken == _token) {
      clearSession();
      onSessionEnded?.call();
    }
    throw _errorFrom(response);
  }

  static ApiException _errorFrom(http.Response response) {
    var code = 'HTTP_${response.statusCode}';
    var message = 'The request failed (${response.statusCode}).';
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        code = decoded['error']?.toString() ?? code;
        message = decoded['message']?.toString() ?? message;
      }
    } on FormatException {
      // Not one of our error bodies; the defaults above stand.
    }
    return ApiException(code, message, status: response.statusCode);
  }
}
