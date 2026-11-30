import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';
import '../data/app_repository.dart';
import '../data/models/app_user.dart';

/// 本地登录与会话保持。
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
}
