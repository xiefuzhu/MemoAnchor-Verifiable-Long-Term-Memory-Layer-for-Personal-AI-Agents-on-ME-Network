import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/ui_family.dart';
import '../../core/i18n/app_locale.dart';
import '../ui/adaptive_icons.dart';
import '../ui/adaptive_widgets.dart';

/// 缩写长地址或长哈希（保持前后辨识位）
String abbreviateHash(String value, {int head = 10, int tail = 8}) {
  if (value.length <= head + tail + 3) return value;
  return '${value.substring(0, head)}…${value.substring(value.length - tail)}';
}

/// 格式化 ISO UTC 时间到本地时区展示（绝不修改模型内原始字符串）
String formatLocalTime(String isoUtc) {
  final parsed = DateTime.tryParse(isoUtc);
  if (parsed == null) return isoUtc;
  final local = parsed.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
}

/// 长哈希与地址展示组件：列表默认缩写，详情可展开完整值并一键复制。
class HashView extends ConsumerWidget {
  const HashView({
    super.key,
    required this.value,
    this.label,
    this.expandFull = false,
  });

  final String value;
  final String? label;
  final bool expandFull;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    final l = ref.watch(appLocaleProvider);
    final display = expandFull ? value : abbreviateHash(value);

    final valueRow = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: AppSelectableText(
            display,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
            ),
            maxLines: expandFull ? null : 1,
          ),
        ),
        AppIconButton(
          icon: AppIcons.copy(ui),
          tooltip: l.tr('Copy full value', '复制完整内容'),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: value));
            if (context.mounted) {
              showAppToast(
                context,
                ui,
                l.tr('Copied to clipboard', '已复制到剪贴板'),
                severity: AppBannerSeverity.success,
              );
            }
          },
        ),
      ],
    );

    if (label == null || label!.isEmpty) {
      return valueRow;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (expandFull || constraints.maxWidth < 420) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                label!,
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary(context, ui),
                ),
              ),
              valueRow,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Text(
              l.tr('$label: ', '$label：'),
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary(context, ui),
              ),
            ),
            Expanded(child: valueRow),
          ],
        );
      },
    );
  }
}
