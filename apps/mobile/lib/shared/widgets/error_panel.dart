import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/ui_family.dart';
import '../../core/i18n/app_locale.dart';
import '../../core/network/api_failure.dart';
import '../ui/adaptive_icons.dart';
import '../ui/adaptive_widgets.dart';

/// 统一错误呈现面板：优先展示具体原因、可复制的非敏感错误码与下一步操作。
class ErrorPanel extends ConsumerWidget {
  const ErrorPanel({
    super.key,
    required this.failure,
    this.onRetry,
    this.extraAction,
  });

  final ApiFailure failure;
  final VoidCallback? onRetry;
  final Widget? extraAction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    final l = ref.watch(appLocaleProvider);
    final detail = <String>[
      failure.userMessage,
      if (failure.nextStep != null && failure.nextStep!.isNotEmpty)
        failure.nextStep!,
      l.tr('Error Code: ${failure.code}', '错误码：${failure.code}'),
    ].join('\n');

    return AppBanner(
      title: l.tr('Action Not Completed', '操作未完成'),
      content: detail,
      severity: AppBannerSeverity.error,
      action: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          AppSecondaryButton(
            label: l.tr('Copy Error Code', '复制错误码'),
            icon: AppIcons.copy(ui),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: failure.code));
              if (context.mounted) {
                showAppToast(
                  context,
                  ui,
                  l.tr('Copied error code: ${failure.code}', '已复制错误码：${failure.code}'),
                );
              }
            },
          ),
          if (onRetry != null)
            AppPrimaryButton(
              label: l.tr('Retry', '重试'),
              icon: AppIcons.refresh(ui),
              onPressed: onRetry,
            ),
          ?extraAction,
        ],
      ),
    );
  }
}
