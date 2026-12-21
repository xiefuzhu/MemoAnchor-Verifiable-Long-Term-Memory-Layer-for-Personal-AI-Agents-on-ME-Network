import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/ui_family.dart';
import '../../core/i18n/app_locale.dart';
import '../../core/providers.dart';
import '../ui/adaptive_icons.dart';
import '../ui/adaptive_widgets.dart';

/// 顶部常驻环境条：持续展示当前运行模式、链 ID 与只读/示例标记。
class EnvironmentBanner extends ConsumerWidget {
  const EnvironmentBanner({super.key, this.onTapSwitch});

  final VoidCallback? onTapSwitch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    final l = ref.watch(appLocaleProvider);
    final session = ref.watch(sessionControllerProvider);
    final policy = session.policy;
    final health = session.health;
    if (policy == null || health == null) {
      return const SizedBox.shrink();
    }

    final (Color badgeColor, IconData icon) = policy.isConfigInvalid
        ? (AppColors.danger(context, ui), AppIcons.error(ui))
        : policy.isMock
            ? (AppColors.warning(context, ui), AppIcons.warning(ui))
            : policy.isReadOnly
                ? (AppColors.accent(context, ui), AppIcons.verify(ui))
                : (AppColors.success(context, ui), AppIcons.connect(ui));

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: 0.12),
        border: Border(
          bottom: BorderSide(color: badgeColor.withValues(alpha: 0.35)),
        ),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 16, color: badgeColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l.tr(
                '${policy.environmentLabel} · Chain #${health.chainId} · Recall: ${health.recall == 'model' ? 'Model' : 'Text'}',
                '${policy.environmentLabel} · 链 #${health.chainId} · 检索:${health.recall == 'model' ? '模型' : '文本'}',
              ),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: badgeColor,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (onTapSwitch != null) ...<Widget>[
            const SizedBox(width: 8),
            GestureDetector(
              onTap: onTapSwitch,
              child: Text(
                l.tr('Switch Server', '切换服务'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.accent(context, ui),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
