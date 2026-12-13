import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/providers.dart';
import '../core/session/kv_store.dart';
import 'app_root.dart';

/// 应用统一启动装配
Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: <dynamic>[
        prefsStoreProvider.overrideWithValue(SharedPrefsStore(prefs)),
      ].cast(),
      child: const MemoAnchorApp(),
    ),
  );
}
