import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';

/// 应用显示语言：默认英文（面向全球评委与开发者），可在设置页或连接页切换简体中文。
enum AppLocale {
  en,
  zh,
}

const String _kPrefAppLocale = 'memoanchor.app_locale';

/// 全局同步语言镜像，供非 Widget 层（错误映射、校验器、控制器、钱包适配器）读取。
class AppLocaleState {
  AppLocaleState._();

  static AppLocale current = AppLocale.en;
}

/// 顶层轻量双语函数（用于无 BuildContext / WidgetRef 的非 UI 层）。
String tr(String en, String zh) => AppLocaleState.current == AppLocale.en ? en : zh;

/// 从 BuildContext 读取当前语言（依赖顶层 FluentApp / MaterialApp 的 locale 订阅）。
AppLocale localeOf(BuildContext context) {
  final code = Localizations.maybeLocaleOf(context)?.languageCode;
  if (code == null) return AppLocaleState.current;
  return code == 'zh' ? AppLocale.zh : AppLocale.en;
}

/// 依托 BuildContext 的双语辅助函数（切换语言时自动重建）。
String trCtx(BuildContext context, String en, String zh) =>
    localeOf(context) == AppLocale.en ? en : zh;

extension AppLocaleX on AppLocale {
  Locale get flutterLocale => switch (this) {
        AppLocale.en => const Locale('en', 'US'),
        AppLocale.zh => const Locale('zh', 'CN'),
      };

  bool get isEnglish => this == AppLocale.en;

  String tr(String en, String zh) => isEnglish ? en : zh;

  String get nativeLabel => switch (this) {
        AppLocale.en => 'English',
        AppLocale.zh => '简体中文',
      };
}

/// 语言控制器（通过 PrefsStore 持久化，默认 AppLocale.en）。
class AppLocaleController extends Notifier<AppLocale> {
  @override
  AppLocale build() {
    final prefs = ref.watch(prefsStoreProvider);
    final saved = prefs.getString(_kPrefAppLocale);
    final resolved = saved == 'zh' ? AppLocale.zh : AppLocale.en;
    AppLocaleState.current = resolved;
    return resolved;
  }

  Future<void> setLocale(AppLocale locale) async {
    AppLocaleState.current = locale;
    state = locale;
    final prefs = ref.read(prefsStoreProvider);
    await prefs.setString(_kPrefAppLocale, locale.name);
  }
}

final appLocaleProvider =
    NotifierProvider<AppLocaleController, AppLocale>(AppLocaleController.new);
