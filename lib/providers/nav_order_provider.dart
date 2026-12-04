import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';

/// 侧栏/底栏功能顺序。
///
/// 顺序存在本地，默认值由 [AppConstants.defaultNavOrder] 决定；
/// 用户长按 5 秒进入排序模式后拖动，保存时写回这里。
class NavOrderNotifier extends StateNotifier<List<String>> {
  NavOrderNotifier() : super(AppConstants.defaultNavOrder) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(AppConstants.prefNavOrder);
    if (saved == null || saved.isEmpty) return;
    state = sanitize(saved);
  }

  /// 过滤掉已经不存在的入口，并补齐新版本新增的入口。
  static List<String> sanitize(List<String> saved) {
    final known = AppConstants.defaultNavOrder;
    final result = <String>[];
    for (final id in saved) {
      if (known.contains(id) && !result.contains(id)) result.add(id);
    }
    for (final id in known) {
      if (!result.contains(id)) result.add(id);
    }
    return result;
  }

  Future<void> move(int oldIndex, int newIndex) async {
    final list = [...state];
    if (oldIndex < 0 || oldIndex >= list.length) return;
    var target = newIndex;
    if (target > oldIndex) target -= 1;
    target = target.clamp(0, list.length - 1);
    if (target == oldIndex) return;
    final item = list.removeAt(oldIndex);
    list.insert(target, item);
    state = list;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(AppConstants.prefNavOrder, list);
  }

  Future<void> reset() async {
    state = AppConstants.defaultNavOrder;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.prefNavOrder);
  }
}

final navOrderProvider = StateNotifierProvider<NavOrderNotifier, List<String>>(
    (ref) => NavOrderNotifier());
