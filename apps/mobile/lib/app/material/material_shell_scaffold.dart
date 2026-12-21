import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/i18n/app_locale.dart';
import '../../shared/ui/adaptive_icons.dart';
import '../../shared/widgets/environment_banner.dart';
import '../ui_family.dart';

/// Android Material You 主导航壳：小屏底部 NavigationBar，大屏左侧 NavigationRail。
class MaterialShellScaffold extends ConsumerWidget {
  const MaterialShellScaffold({
    super.key,
    required this.navigationShell,
  });

  final StatefulNavigationShell navigationShell;

  void _goBranch(int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const ui = AppUiFamily.materialYou;
    final l = ref.watch(appLocaleProvider);

    return LayoutBuilder(
      builder: (context, constraints) {
        final useRail = constraints.maxWidth >= 720;
        final content = Column(
          children: <Widget>[
            SafeArea(
              bottom: false,
              child: EnvironmentBanner(
                onTapSwitch: () => context.push('/connect'),
              ),
            ),
            Expanded(child: navigationShell),
          ],
        );

        if (useRail) {
          return Scaffold(
            body: Row(
              children: <Widget>[
                NavigationRail(
                  selectedIndex: navigationShell.currentIndex,
                  onDestinationSelected: _goBranch,
                  labelType: NavigationRailLabelType.all,
                  destinations: <NavigationRailDestination>[
                    NavigationRailDestination(
                      icon: Icon(AppIcons.home(ui)),
                      label: Text(l.tr('Home', '首页')),
                    ),
                    NavigationRailDestination(
                      icon: Icon(AppIcons.memory(ui)),
                      label: Text(l.tr('Memory', '记忆库')),
                    ),
                    NavigationRailDestination(
                      icon: Icon(AppIcons.audit(ui)),
                      label: Text(l.tr('Audit', '审计')),
                    ),
                    NavigationRailDestination(
                      icon: Icon(AppIcons.profile(ui)),
                      label: Text(l.tr('Settings', '我的')),
                    ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: content),
              ],
            ),
          );
        }

        return Scaffold(
          body: content,
          bottomNavigationBar: NavigationBar(
            selectedIndex: navigationShell.currentIndex,
            onDestinationSelected: _goBranch,
            destinations: <NavigationDestination>[
              NavigationDestination(
                icon: Icon(AppIcons.home(ui)),
                label: l.tr('Home', '首页'),
              ),
              NavigationDestination(
                icon: Icon(AppIcons.memory(ui)),
                label: l.tr('Memory', '记忆库'),
              ),
              NavigationDestination(
                icon: Icon(AppIcons.audit(ui)),
                label: l.tr('Audit', '审计'),
              ),
              NavigationDestination(
                icon: Icon(AppIcons.profile(ui)),
                label: l.tr('Settings', '我的'),
              ),
            ],
          ),
        );
      },
    );
  }
}
