import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/ui_family.dart';
import '../../core/i18n/app_locale.dart';
import '../ui/adaptive_icons.dart';
import '../ui/adaptive_widgets.dart';

/// 通用状态徽章：严格同时提供文字与图标，不单靠颜色区分状态。
class StatusBadge extends ConsumerWidget {
  const StatusBadge({
    super.key,
    required this.status,
    this.customLabel,
    this.isMock = false,
  });

  final String status;
  final String? customLabel;
  final bool isMock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    final l = ref.watch(appLocaleProvider);
    final (String label, Color color, IconData icon) = switch (status) {
      'current' => (
          isMock
              ? l.tr('Sample · Current', '示例 · 当前版本')
              : l.tr('Verified Current', '当前已核验'),
          AppColors.success(context, ui),
          AppIcons.verify(ui),
        ),
      'historical' => (
          isMock
              ? l.tr('Sample · Historical', '示例 · 历史版本')
              : l.tr('Historical Intact (Newer Exists)', '历史完整（存在新版）'),
          AppColors.accent(context, ui),
          AppIcons.history(ui),
        ),
      'verified' => (
          isMock
              ? l.tr('Sample · Verified', '示例 · 已核验')
              : l.tr('Verified', '已核验'),
          AppColors.success(context, ui),
          AppIcons.verify(ui),
        ),
      'local' => (
          l.tr('Local Only', '仅本机记录'),
          AppColors.warning(context, ui),
          AppIcons.info(ui),
        ),
      'draft' => (
          l.tr('Unsigned Draft', '未存证草稿'),
          AppColors.warning(context, ui),
          AppIcons.edit(ui),
        ),
      'empty' => (
          l.tr('Empty (v0)', '空集（v0）'),
          AppColors.textSecondary(context, ui),
          AppIcons.info(ui),
        ),
      'mismatch' => (
          l.tr('Mismatch Alert', '内容不符告警'),
          AppColors.danger(context, ui),
          AppIcons.error(ui),
        ),
      'unavailable' => (
          l.tr('Unavailable', '暂无法核验'),
          AppColors.warning(context, ui),
          AppIcons.warning(ui),
        ),
      'prepared' => (
          l.tr('Batch Prepared', '已准备批次'),
          AppColors.accent(context, ui),
          AppIcons.info(ui),
        ),
      'not_found' => (
          l.tr('Not Found at Height', '该高度未找到'),
          AppColors.warning(context, ui),
          AppIcons.warning(ui),
        ),
      'linked' => (
          l.tr('ME ID Linked', '已关联 ME ID'),
          AppColors.success(context, ui),
          AppIcons.verify(ui),
        ),
      'unlinked' => (
          l.tr('ME ID Unlinked', '未关联 ME ID'),
          AppColors.textSecondary(context, ui),
          AppIcons.info(ui),
        ),
      _ => (
          status,
          AppColors.textSecondary(context, ui),
          AppIcons.info(ui),
        ),
    };

    final display = customLabel ?? label;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              display,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
