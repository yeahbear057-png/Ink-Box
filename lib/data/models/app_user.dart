import '../../core/constants.dart';

class AppUser {
  final String id;
  final String username;
  final String displayName;
  final String passwordHash;
  final UserRole role;
  final DateTime createdAt;

  /// 云端统一身份 id：同一用户名密码在手机与 PC 上登录会拿到同一个值。
  /// 为空表示尚未绑定云端（离线可用，但不同步）。
  final String cloudUid;

  /// 云端同步凭据，随 cloudUid 一起下发。
  final String cloudToken;

  AppUser({
    required this.id,
    required this.username,
    required this.displayName,
    required this.passwordHash,
    required this.role,
    required this.createdAt,
    this.cloudUid = '',
    this.cloudToken = '',
  });

  bool get cloudBound => cloudUid.isNotEmpty;

  Map<String, dynamic> toMap() => {
        'id': id,
        'username': username,
        'displayName': displayName,
        'passwordHash': passwordHash,
        'role': role.index,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'cloudUid': cloudUid,
        'cloudToken': cloudToken,
      };

  factory AppUser.fromMap(Map<String, dynamic> m) => AppUser(
        id: m['id'] as String,
        username: m['username'] as String,
        displayName: m['displayName'] as String? ?? '',
        passwordHash: m['passwordHash'] as String,
        role: UserRole.values[(m['role'] as int?) ?? 2],
        createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
        cloudUid: (m['cloudUid'] as String?) ?? '',
        cloudToken: (m['cloudToken'] as String?) ?? '',
      );

  AppUser copyWith({
    String? username,
    String? displayName,
    String? passwordHash,
    UserRole? role,
    String? cloudUid,
    String? cloudToken,
  }) =>
      AppUser(
        id: id,
        username: username ?? this.username,
        displayName: displayName ?? this.displayName,
        passwordHash: passwordHash ?? this.passwordHash,
        role: role ?? this.role,
        createdAt: createdAt,
        cloudUid: cloudUid ?? this.cloudUid,
        cloudToken: cloudToken ?? this.cloudToken,
      );
}
