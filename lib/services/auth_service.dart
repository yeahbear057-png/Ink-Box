import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';
import '../data/app_repository.dart';
import '../data/models/app_user.dart';

/// 云端绑定结果。
class CloudBindResult {
  final String? cloudUid;
  final String? token;
  final String? error;

  const CloudBindResult({this.cloudUid, this.token, this.error});

  bool get ok => cloudUid != null && cloudUid!.isNotEmpty;
}

/// 本地登录与会话保持，并负责把本地账号绑定到云端统一身份。
///
/// 设计要点（本地优先）：
/// - 登录始终先在本机校验，断网也能进入应用；
/// - 若配置了同步地址，则顺带向云端换取 cloudUid，手机与 PC 用同一组
///   用户名密码会得到同一个 cloudUid，从而实现内容互通；
/// - 云端连不上不会阻断登录，只是暂不同步。
class AuthService {
  final AppRepository _repo;

  AuthService(this._repo);

  Future<AppUser?> login(String username, String password) async {
    final user = await _repo.getUserByUsername(username.trim());
    if (user == null) return null;
    if (user.passwordHash != AppRepository.hashPassword(password)) return null;
    await setCurrentUser(user.id);
    return user;
  }

  Future<AppUser?> currentUser() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(AppConstants.prefCurrentUserId);
    if (id == null) return null;
    return _repo.getUserById(id);
  }

  Future<void> setCurrentUser(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.prefCurrentUserId, id);
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.prefCurrentUserId);
  }

  /// 用当前本地账号换云端统一身份，并写回本机。
  ///
  /// 云端按 username 唯一：第一次调用即为注册，之后同一用户名密码
  /// 无论在哪台设备都会返回同一个 cloudUid。
  Future<CloudBindResult> bindCloud({
    required AppUser user,
    required String endpoint,
  }) async {
    final base = endpoint.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) return const CloudBindResult(error: '未配置同步服务地址');
    try {
      final resp = await http
          .post(
            Uri.parse('$base/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'username': user.username,
              'passwordHash': user.passwordHash,
            }),
          )
          .timeout(const Duration(seconds: 20));
      if (resp.statusCode != 200) {
        return CloudBindResult(error: '绑定失败：HTTP ${resp.statusCode}');
      }
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      if (data['ok'] != true) {
        return CloudBindResult(error: '绑定失败：${data['error'] ?? '未知错误'}');
      }
      final cloudUid = (data['cloudUid'] ?? '').toString();
      final token = (data['token'] ?? '').toString();
      if (cloudUid.isEmpty) return const CloudBindResult(error: '云端未返回身份');
      final updated = user.copyWith(cloudUid: cloudUid, cloudToken: token);
      await _repo.saveUser(updated);
      return CloudBindResult(cloudUid: cloudUid, token: token);
    } catch (e) {
      return CloudBindResult(error: '绑定失败：$e');
    }
  }

  /// 清理云端绑定（解绑后本机内容保留，但不再参与同步）。
  Future<AppUser> unbindCloud(AppUser user) async {
    final updated = user.copyWith(cloudUid: '', cloudToken: '');
    await _repo.saveUser(updated);
    return updated;
  }
}
