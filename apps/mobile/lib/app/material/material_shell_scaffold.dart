import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
                      label: const Text('首页'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(AppIcons.memory(ui)),
                      label: const Text('记忆库'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(AppIcons.audit(ui)),
                      label: const Text('审计'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(AppIcons.profile(ui)),
                      label: const Text('我的'),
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
                label: '首页',
              ),
              NavigationDestination(
                icon: Icon(AppIcons.memory(ui)),
                label: '记忆库',
              ),
              NavigationDestination(
                icon: Icon(AppIcons.audit(ui)),
                label: '审计',
              ),
              NavigationDestination(
                icon: Icon(AppIcons.profile(ui)),
                label: '我的',
              ),
            ],
          ),
        );
      },
    );
  }
}
