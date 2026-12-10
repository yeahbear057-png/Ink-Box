import '../../core/constants.dart';

class AppUser {
  final String id;
  final String username;
  final String displayName;
  final String passwordHash;
  final UserRole role;
  final DateTime createdAt;

  AppUser({
    required this.id,
    required this.username,
    required this.displayName,
    required this.passwordHash,
    required this.role,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'username': username,
        'displayName': displayName,
        'passwordHash': passwordHash,
        'role': role.index,
        'createdAt': createdAt.millisecondsSinceEpoch,
      };

  factory AppUser.fromMap(Map<String, dynamic> m) => AppUser(
        id: m['id'] as String,
        username: m['username'] as String,
        displayName: m['displayName'] as String? ?? '',
        passwordHash: m['passwordHash'] as String,
        role: UserRole.values[(m['role'] as int?) ?? 2],
        createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
      );

  AppUser copyWith(
          {String? username,
          String? displayName,
          String? passwordHash,
          UserRole? role}) =>
      AppUser(
        id: id,
        username: username ?? this.username,
        displayName: displayName ?? this.displayName,
        passwordHash: passwordHash ?? this.passwordHash,
        role: role ?? this.role,
        createdAt: createdAt,
      );
}
