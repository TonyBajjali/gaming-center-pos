import '../models/user.dart';
import 'api_client.dart';

class AuthService {
  static Future<bool> needsSetup() async {
    final json = await ApiClient.getJson('/auth/setup-status');
    return json is Map && json['needs_setup'] == true;
  }

  static Future<User> login(String username, String password) =>
      _start('/auth/login', {'username': username, 'password': password});

  /// Creates the first administrator and signs in as that user.
  static Future<User> setup({
    required String setupCode,
    required String name,
    required String username,
    required String password,
  }) => _start('/auth/setup', {
    'setup_code': setupCode,
    'name': name,
    'username': username,
    'password': password,
  });

  static Future<User> _start(String path, Map<String, dynamic> body) async {
    final json = await ApiClient.postJson(path, body);
    final user = User.fromJson(json['user'] as Map<String, dynamic>);
    ApiClient.startSession(token: json['token'] as String, userId: user.id);
    return user;
  }

  static Future<void> changePassword(String current, String next) async {
    await ApiClient.postJson('/auth/change-password', {
      'current_password': current,
      'new_password': next,
    });
  }

  /// Ends the session on the server too. The local session is dropped even if
  /// the server cannot be reached; it then expires there on its own.
  static Future<void> logout() async {
    if (!ApiClient.isSignedIn) return;
    final request = ApiClient.postJson('/auth/logout', const {});
    ApiClient.clearSession();
    try {
      await request;
    } on ApiException {
      // Nothing more to do: the token is already forgotten here.
    }
  }
}
