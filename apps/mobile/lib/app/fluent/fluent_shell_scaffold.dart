import 'package:fluent_ui/fluent_ui.dart' as fluent;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/i18n/app_locale.dart';
import '../../shared/ui/adaptive_icons.dart';
import '../../shared/widgets/environment_banner.dart';
import '../ui_family.dart';

/// Fluent UI 桌面主导航壳（NavigationView + 侧边栏 4 常驻入口 + 顶部环境条）。
class FluentShellScaffold extends ConsumerWidget {
  const FluentShellScaffold({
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
    const ui = AppUiFamily.fluent;
    final l = ref.watch(appLocaleProvider);

    return fluent.NavigationView(
      pane: fluent.NavigationPane(
        selected: navigationShell.currentIndex,
        onChanged: _goBranch,
        displayMode: fluent.PaneDisplayMode.auto,
        header: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            'MemoAnchor',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ),
        items: <fluent.NavigationPaneItem>[
          fluent.PaneItem(
            icon: Icon(AppIcons.home(ui)),
            title: Text(l.tr('Home', '首页')),
            body: const SizedBox.shrink(),
          ),
          fluent.PaneItem(
            icon: Icon(AppIcons.memory(ui)),
            title: Text(l.tr('Memory', '记忆库')),
            body: const SizedBox.shrink(),
          ),
          fluent.PaneItem(
            icon: Icon(AppIcons.audit(ui)),
            title: Text(l.tr('Audit', '审计')),
            body: const SizedBox.shrink(),
          ),
          fluent.PaneItem(
            icon: Icon(AppIcons.profile(ui)),
            title: Text(l.tr('Settings', '我的')),
            body: const SizedBox.shrink(),
          ),
        ],
        footerItems: <fluent.NavigationPaneItem>[
          fluent.PaneItemAction(
            icon: Icon(AppIcons.connect(ui)),
            title: Text(l.tr('Connection', '服务连接')),
            onTap: () => context.push('/connect'),
          ),
        ],
      ),
      paneBodyBuilder: (item, body) {
        return Column(
          children: <Widget>[
            EnvironmentBanner(onTapSwitch: () => context.push('/connect')),
            Expanded(child: navigationShell),
          ],
        );
      },
    );
  }
}
