import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/i18n/app_locale.dart';
import '../core/providers.dart';

/// 应用双 UI 家族：
/// - fluent：用于 Windows x86_64 与 macOS arm64 桌面端；
/// - materialYou：用于 Android 移动端（Material 3 + Dynamic Color）。
enum AppUiFamily {
  fluent,
  materialYou,
}

/// 跨 UI 家族的深浅主题模式（避免 fluent_ui 与 material_ui 的 ThemeMode 耦合）
enum AppThemeMode {
  system,
  light,
  dark,
}

AppUiFamily detectPlatformUiFamily() {
  if (!kIsWeb && (Platform.isWindows || Platform.isMacOS)) {
    return AppUiFamily.fluent;
  }
  return AppUiFamily.materialYou;
}

/// 可在测试中覆写的 UI 家族 Provider，默认严格按运行平台自动切换。
final uiFamilyProvider = Provider<AppUiFamily>((ref) {
  return detectPlatformUiFamily();
});

const String _kPrefThemeMode = 'memoanchor.theme_mode';

/// 深浅主题模式控制器（Fluent UI 与 Material You 共用）。
class ThemeModeController extends Notifier<AppThemeMode> {
  @override
  AppThemeMode build() {
    final prefs = ref.watch(prefsStoreProvider);
    final saved = prefs.getString(_kPrefThemeMode);
    switch (saved) {
      case 'light':
        return AppThemeMode.light;
      case 'dark':
        return AppThemeMode.dark;
      default:
        return AppThemeMode.system;
    }
  }

  Future<void> setThemeMode(AppThemeMode mode) async {
    state = mode;
    final prefs = ref.read(prefsStoreProvider);
    await prefs.setString(_kPrefThemeMode, mode.name);
  }
}

final themeModeProvider =
    NotifierProvider<ThemeModeController, AppThemeMode>(ThemeModeController.new);

extension AppUiFamilyLabel on AppUiFamily {
  String get displayName => switch (this) {
        AppUiFamily.fluent =>
          tr('Fluent UI (Windows / macOS Desktop)', 'Fluent UI（Windows / macOS 桌面端）'),
        AppUiFamily.materialYou =>
          tr('Material You (Android Mobile)', 'Material You（Android 移动端）'),
      };
}
