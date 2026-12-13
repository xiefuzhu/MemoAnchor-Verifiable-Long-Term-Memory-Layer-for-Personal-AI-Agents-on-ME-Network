import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'fluent/fluent_app_root.dart';
import 'material/material_app_root.dart';
import 'router.dart';
import 'ui_family.dart';

/// 按平台 UI 家族分发根应用：
/// - Windows x86_64 / macOS arm64 -> FluentAppRoot (Fluent UI)
/// - Android -> MaterialAppRoot (Material You)
class MemoAnchorApp extends ConsumerWidget {
  const MemoAnchorApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    final router = ref.watch(routerProvider);
    return switch (ui) {
      AppUiFamily.fluent => FluentAppRoot(router: router),
      AppUiFamily.materialYou => MaterialAppRoot(router: router),
    };
  }
}
