import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n/app_locale.dart';
import '../ui_family.dart';

const Color _kBrandSeed = Color(0xFF1F6FEB);

/// Android 专用 Material You (Material 3 + Dynamic Color) 根应用。
class MaterialAppRoot extends ConsumerWidget {
  const MaterialAppRoot({
    super.key,
    required this.router,
  });

  final GoRouter router;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appTheme = ref.watch(themeModeProvider);
    final appLocale = ref.watch(appLocaleProvider);
    final materialThemeMode = switch (appTheme) {
      AppThemeMode.system => ThemeMode.system,
      AppThemeMode.light => ThemeMode.light,
      AppThemeMode.dark => ThemeMode.dark,
    };

    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        final lightScheme = lightDynamic?.harmonized() ??
            ColorScheme.fromSeed(
              seedColor: _kBrandSeed,
              brightness: Brightness.light,
            );
        final darkScheme = darkDynamic?.harmonized() ??
            ColorScheme.fromSeed(
              seedColor: _kBrandSeed,
              brightness: Brightness.dark,
            );

        return MaterialApp.router(
          title: 'MemoAnchor',
          debugShowCheckedModeBanner: false,
          themeMode: materialThemeMode,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: lightScheme,
            cardTheme: CardThemeData(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorScheme: darkScheme,
            cardTheme: CardThemeData(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          locale: appLocale.flutterLocale,
          supportedLocales: const <Locale>[
            Locale('en', 'US'),
            Locale('zh', 'CN'),
          ],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          routerConfig: router,
        );
      },
    );
  }
}
