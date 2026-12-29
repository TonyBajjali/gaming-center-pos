import 'models.dart';

/// The signed-in user.
class User {
  final int id;
  final String name;
  final String username;
  final UserRole role;

  const User({
    required this.id,
    required this.name,
    required this.username,
    required this.role,
  });

  factory User.fromJson(Map<String, dynamic> json) => User(
    id: json['id'] as int,
    name: json['name'] as String,
    username: json['username'] as String,
    role: UserRole.parse(json['role']),
  );
}
