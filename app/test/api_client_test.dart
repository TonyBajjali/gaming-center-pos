import 'package:flutter_test/flutter_test.dart';
import 'package:gaming_center_pos/services/api_client.dart';
import 'package:gaming_center_pos/services/auth_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fake_api.dart';

void main() {
  tearDown(() {
    ApiClient.clearSession();
    ApiClient.onSessionEnded = null;
  });

  test('only the local isolated API is addressed', () {
    final uri = Uri.parse(ApiClient.baseUrl);
    expect(uri.host, '127.0.0.1');
    expect(uri.port, 4310);
  });

  test('login keeps the token and sends it, logout forgets it', () async {
    final api = FakeApi({
      'POST /auth/login': (_) => {
        'user': {'id': 3, 'name': 'Demo', 'username': 'demo', 'role': 'worker'},
        'token': 'token-1',
      },
      'GET /customers': (_) => [],
      'POST /auth/logout': (_) => null,
    });
    final user = await AuthService.login('demo', 'any password');
    expect(user.username, 'demo');
    await ApiClient.getJson('/customers');
    expect(
      api.last('GET /customers').headers['Authorization'],
      'Bearer token-1',
    );

    await AuthService.logout();
    expect(
      api.last('POST /auth/logout').headers['Authorization'],
      'Bearer token-1',
    );
    expect(ApiClient.isSignedIn, isFalse);
  });

  test('an expired session is reported once and forgotten', () async {
    FakeApi({
      'GET /customers': (_) =>
          const Refusal(401, 'SESSION_EXPIRED', 'Sign in again'),
    });
    ApiClient.startSession(token: 'old', userId: 1);
    var ended = 0;
    ApiClient.onSessionEnded = () => ended++;
    for (var i = 0; i < 2; i++) {
      await expectLater(
        ApiClient.getJson('/customers'),
        throwsA(isA<ApiException>()),
      );
    }
    expect(ended, 1);
    expect(ApiClient.isSignedIn, isFalse);
  });

  test("the server's explanation reaches the user", () async {
    FakeApi({'GET /x': (_) => const Refusal(409, 'NO', 'The drawer is empty')});
    try {
      await ApiClient.getJson('/x');
      fail('must throw');
    } catch (e) {
      expect(apiErrorMessage(e, 'fallback'), 'The drawer is empty');
    }
  });

  test('an unreachable server is a network error', () async {
    ApiClient.httpClient = MockClient(
      (_) async => throw http.ClientException('refused'),
    );
    await expectLater(
      ApiClient.getJson('/x'),
      throwsA(
        isA<ApiException>().having(
          (e) => e.isNetworkError,
          'isNetworkError',
          isTrue,
        ),
      ),
    );
  });
}
