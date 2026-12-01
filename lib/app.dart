import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme.dart';
import 'features/auth/auth_gate.dart';
import 'features/update/update_prompt_gate.dart';

class MoxiapApp extends ConsumerWidget {
  const MoxiapApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: '墨匣',
      debugShowCheckedModeBanner: false,
      theme: MoxiapTheme.light,
      darkTheme: MoxiapTheme.dark,
      themeMode: ThemeMode.system,
      home: const UpdatePromptGate(child: AuthGate()),
    );
  }
}
