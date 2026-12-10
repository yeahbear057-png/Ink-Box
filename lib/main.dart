import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/database_bootstrap.dart';
import 'services/account_scope_migration.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DatabaseBootstrap.init();
  // 旧版本的全局数据交给最早创建的账号，再进入界面。
  await AccountScopeMigration().run();
  runApp(const ProviderScope(child: MoxiapApp()));
}
