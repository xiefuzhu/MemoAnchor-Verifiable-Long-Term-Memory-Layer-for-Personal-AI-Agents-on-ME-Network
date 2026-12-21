import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/ui_family.dart';
import '../../core/i18n/app_locale.dart';
import '../../core/providers.dart';
import '../../shared/ui/adaptive_icons.dart';
import '../../shared/ui/adaptive_widgets.dart';
import '../../shared/widgets/hash_view.dart';
import '../../shared/widgets/status_badge.dart';
import '../memory/memory_controller.dart';

/// `/audit` 操作审计列表页
class AuditListPage extends ConsumerWidget {
  const AuditListPage({super.key});

  String _sourceLabel(AppLocale l, String? source) {
    return switch (source) {
      'agent' => l.tr('Backend Agent Executed', '后端 Agent 实际执行'),
      'reported' => l.tr('External Report (Digest Signed)', '外部上报（仅证明摘要签名）'),
      _ => l.tr('Unknown Source', '来源未知'),
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    final l = ref.watch(appLocaleProvider);
    final policy = ref.watch(sessionControllerProvider).policy;
    final memState = ref.watch(memoryControllerProvider);
    final memory = memState.memory;

    return AppPageScaffold(
      title: l.tr('Action Audit & Receipts', '操作审计与回执'),
      subtitle: l.tr(
        'Execution origin and verification status are displayed separately',
        '执行来源与核验状态严格分开展示',
      ),
      actions: <Widget>[
        AppIconButton(
          icon: AppIcons.refresh(ui),
          tooltip: l.tr('Refresh audit list', '刷新审计列表'),
          onPressed: () =>
              ref.read(memoryControllerProvider.notifier).loadWorkspace(),
        ),
      ],
      body: memState.isLoading && memory == null
          ? AppProgress(label: l.tr('Loading action receipts…', '正在读取操作回执…'))
          : memory == null || memory.actions.isEmpty
              ? AppBanner(
                  title: l.tr('No action records yet', '暂无操作记录'),
                  content: l.tr(
                    'Enable action recording in Recall or capture preferences via LLM to view auditable receipts here.',
                    '在“语义回忆”开启记录操作或通过模型写入记忆后，会在此展示可审计的操作回执。',
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: memory.actions
                      .map(
                        (action) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: AppCard(
                            onTap: () => context.push('/audit/${action.id}'),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: <Widget>[
                                          Text(
                                            action.tool,
                                            style: const TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          StatusBadge(
                                            status: action.status,
                                            isMock: policy?.isMock == true,
                                          ),
                                          AppChip(
                                            label: _sourceLabel(l, action.source),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(AppIcons.chevronRight(ui), size: 16),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(action.summary),
                                const SizedBox(height: 4),
                                Text(
                                  l.tr(
                                    'Bound Version: v${action.version} · ${formatLocalTime(action.at)}',
                                    '绑定版本：v${action.version} · ${formatLocalTime(action.at)}',
                                  ),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary(context, ui),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                HashView(label: l.tr('Digest', '摘要'), value: action.digest),
                              ],
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
    );
  }
}
