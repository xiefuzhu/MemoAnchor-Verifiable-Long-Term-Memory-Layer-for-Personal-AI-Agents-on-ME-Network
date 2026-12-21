import 'package:fluent_ui/fluent_ui.dart' as fluent;
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/i18n/app_locale.dart';
import '../ui_family.dart';

/// Windows x86_64 与 macOS arm64 专用 Fluent UI 根应用。
class FluentAppRoot extends ConsumerWidget {
  const FluentAppRoot({
    super.key,
    required this.router,
  });

  final GoRouter router;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appTheme = ref.watch(themeModeProvider);
    final appLocale = ref.watch(appLocaleProvider);
    final fluentThemeMode = switch (appTheme) {
      AppThemeMode.system => fluent.ThemeMode.system,
      AppThemeMode.light => fluent.ThemeMode.light,
      AppThemeMode.dark => fluent.ThemeMode.dark,
    };

    final accent = fluent.AccentColor.swatch(const <String, Color>{
      'darkest': Color(0xFF0B3B8C),
      'darker': Color(0xFF124EB2),
      'dark': Color(0xFF1A61D6),
      'normal': Color(0xFF1F6FEB),
      'light': Color(0xFF478BF5),
      'lighter': Color(0xFF70A7FA),
      'lightest': Color(0xFFA3C8FD),
    });

    return fluent.FluentApp.router(
      title: 'MemoAnchor',
      debugShowCheckedModeBanner: false,
      themeMode: fluentThemeMode,
      theme: fluent.FluentThemeData(
        brightness: Brightness.light,
        accentColor: accent,
        visualDensity: fluent.VisualDensity.standard,
      ),
      darkTheme: fluent.FluentThemeData(
        brightness: Brightness.dark,
        accentColor: accent,
        visualDensity: fluent.VisualDensity.standard,
      ),
      locale: appLocale.flutterLocale,
      supportedLocales: const <Locale>[
        Locale('en', 'US'),
        Locale('zh', 'CN'),
      ],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        fluent.FluentLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      routerConfig: router,
    );
  }
}
