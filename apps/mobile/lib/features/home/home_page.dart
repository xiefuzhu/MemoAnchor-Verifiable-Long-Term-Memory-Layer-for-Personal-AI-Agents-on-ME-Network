import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/ui_family.dart';
import '../../core/i18n/app_locale.dart';
import '../../core/providers.dart';
import '../../shared/ui/adaptive_icons.dart';
import '../../shared/ui/adaptive_widgets.dart';
import '../../shared/widgets/error_panel.dart';
import '../../shared/widgets/hash_view.dart';
import '../../shared/widgets/status_badge.dart';
import '../memory/memory_controller.dart';
import '../transaction/transaction_controller.dart';

/// `/home` 首页：环境状态、记忆数、最近签名版本、草稿与候选快照、记住与回忆独立入口
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() {
      final state = ref.read(memoryControllerProvider);
      if (state.memory == null && !state.isLoading) {
        ref.read(memoryControllerProvider.notifier).loadWorkspace();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(uiFamilyProvider);
    final l = ref.watch(appLocaleProvider);
    final session = ref.watch(sessionControllerProvider);
    final memState = ref.watch(memoryControllerProvider);
    final policy = session.policy;
    final memory = memState.memory;

    if (policy == null) {
      return AppPageScaffold(
        title: l.tr('Home', '首页'),
        body: AppBanner(
          title: l.tr('Not connected to a server', '尚未连接到服务'),
          severity: AppBannerSeverity.warning,
          action: AppPrimaryButton(
            label: l.tr('Configure Connection', '配置连接'),
            onPressed: () => context.go('/connect'),
          ),
        ),
      );
    }

    return AppPageScaffold(
      title: l.tr('MemoAnchor Workspace', 'MemoAnchor 工作台'),
      subtitle: policy.environmentLabel,
      actions: <Widget>[
        AppIconButton(
          icon: AppIcons.refresh(ui),
          tooltip: l.tr('Refresh workspace', '刷新工作区'),
          onPressed: () =>
              ref.read(memoryControllerProvider.notifier).loadWorkspace(),
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (session.pendingOperation != null) ...<Widget>[
            AppBanner(
              title: l.tr('Pending Transaction Detected', '检测到未完成的交易记录'),
              content: l.tr(
                'Type: ${session.pendingOperation!.kind == 'snapshot' ? 'Memory Snapshot' : 'Action Receipt'} · '
                    'Version v${session.pendingOperation!.version} · Phase: ${session.pendingOperation!.phase.name}',
                '操作类型：${session.pendingOperation!.kind == 'snapshot' ? '记忆快照' : '操作回执'} · '
                    '目标版本 v${session.pendingOperation!.version} · 状态：${session.pendingOperation!.phase.name}',
              ),
              severity: AppBannerSeverity.warning,
              action: AppPrimaryButton(
                label: l.tr('Check & Recover', '前往查询并恢复'),
                icon: AppIcons.restore(ui),
                onPressed: () {
                  ref
                      .read(transactionControllerProvider.notifier)
                      .resumePendingOperation();
                  context.push('/transaction');
                },
              ),
            ),
            const SizedBox(height: 14),
          ],

          if (memState.error != null) ...<Widget>[
            ErrorPanel(
              failure: memState.error!,
              onRetry: () =>
                  ref.read(memoryControllerProvider.notifier).loadWorkspace(),
            ),
            const SizedBox(height: 14),
          ],

          if (memState.isLoading && memory == null)
            AppProgress(label: l.tr('Loading workspace memory…', '正在加载工作区记忆…'))
          else if (memory != null) ...<Widget>[
            if (memory.head == null) ...<Widget>[
              AppBanner(
                title: l.tr('Unable to Read On-Chain Version', '暂时无法读取链上版本'),
                content: l.tr(
                  'On-chain RPC is temporarily unreachable (head=null). Local editing remains available if authorized; chain-dependent actions are paused.',
                  '当前链上 RPC 暂不可达（head=null）。有权限时仍可进行本地编辑，依赖最新链状态的快照确认与回滚已暂停。',
                ),
                severity: AppBannerSeverity.warning,
              ),
              const SizedBox(height: 14),
            ],

            // 核心摘要指标区（首页条数严格依据 notes.length）
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 680 ? 3 : 1;
                final items = <Widget>[
                  _StatCard(
                    label: l.tr('Current Notes', '当前记忆数'),
                    value: l.tr('${memory.notes.length} notes', '${memory.notes.length} 条'),
                    hint: memory.dirty
                        ? l.tr('Includes local draft edits', '包含本地草稿状态')
                        : l.tr('Matches signed version', '与当前版本一致'),
                  ),
                  _StatCard(
                    label: l.tr('Latest Signed Version', '最近签名版本'),
                    value: memory.head != null
                        ? 'v${memory.head}'
                        : (memory.version > 0
                            ? l.tr('Local v${memory.version}', '本地 v${memory.version}')
                            : l.tr('None', '暂无快照')),
                    hint: memory.snapshots.isNotEmpty
                        ? l.tr('${memory.snapshots.length} historical snapshots', '共 ${memory.snapshots.length} 个历史快照')
                        : l.tr('No on-chain snapshots yet', '尚未生成链上快照'),
                  ),
                  _StatCard(
                    label: l.tr('Draft Status', '草稿状态'),
                    value: memory.dirty
                        ? (memState.draftDiff != null
                            ? l.tr('${memState.draftDiff!.changes.length} pending', '${memState.draftDiff!.changes.length} 项待存证')
                            : l.tr('Unanchored Edits', '有未存证修改'))
                        : l.tr('Synced', '已同步'),
                    hint: memory.restoredFrom != null
                        ? l.tr('Restored from v${memory.restoredFrom} (unanchored)', '恢复自 v${memory.restoredFrom}（尚未存证）')
                        : (memory.candidate != null
                            ? l.tr('Candidate root ready (not on-chain)', '候选根已整理（未上链）')
                            : l.tr('No draft awaiting signature', '无待签名草稿')),
                  ),
                ];

                if (columns == 1) {
                  return Column(
                    children: items
                        .map(
                          (w) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: w,
                          ),
                        )
                        .toList(),
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    for (var i = 0; i < items.length; i++) ...<Widget>[
                      Expanded(child: items[i]),
                      if (i != items.length - 1) const SizedBox(width: 12),
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: 14),

            // 未存证草稿与候选快照提醒卡片
            if (memory.dirty) ...<Widget>[
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            l.tr('Unanchored Changes in Working Copy', '工作副本有未存证修改'),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const StatusBadge(status: 'draft'),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (memory.restoredFrom != null)
                      Text(
                        l.tr(
                          'Draft restored from v${memory.restoredFrom}. Confirming a snapshot creates a new version while preserving prior on-chain history.',
                          '当前草稿恢复自历史版本 v${memory.restoredFrom}，确认快照后将生成新版本，原有链上历史完整保留。',
                        ),
                      ),
                    if (memory.candidate != null) ...<Widget>[
                      const SizedBox(height: 6),
                      HashView(
                        label: l.tr('Candidate Root (v${memory.candidate!.version})', '候选根（v${memory.candidate!.version}）'),
                        value: memory.candidate!.root,
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        if (policy.canDiff)
                          AppSecondaryButton(
                            label: l.tr('View Draft Diff', '查看草稿差异'),
                            icon: AppIcons.diff(ui),
                            onPressed: () => context.push('/diff'),
                          ),
                        if (policy.canSignSnapshots &&
                            policy.canRunChainDependentAction(memory.head))
                          AppPrimaryButton(
                            label: l.tr('Confirm Snapshot & Sign', '确认快照并签名'),
                            icon: AppIcons.sign(ui),
                            onPressed: () {
                              ref
                                  .read(transactionControllerProvider.notifier)
                                  .prepareSnapshot();
                              context.push('/transaction');
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],

            // 独立功能入口：“记住”与“回忆”严格分开
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    l.tr('Quick Actions', '常用动作'),
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: <Widget>[
                      if (policy.canRememberWithModel)
                        AppPrimaryButton(
                          label: l.tr('Remember Statement (LLM)', '记住一句话（模型提取）'),
                          icon: AppIcons.spark(ui),
                          onPressed: () => context.push('/remember'),
                        ),
                      AppPrimaryButton(
                        label: l.tr('Recall & Proof Search', '语义回忆 / 证据检索'),
                        icon: AppIcons.search(ui),
                        onPressed: () => context.push('/recall'),
                      ),
                      if (policy.canEdit)
                        AppSecondaryButton(
                          label: l.tr('New Note', '手工新建笔记'),
                          icon: AppIcons.add(ui),
                          onPressed: () => context.push('/edit'),
                        ),
                      AppSecondaryButton(
                        label: l.tr('Snapshot History', '历史快照时间轴'),
                        icon: AppIcons.history(ui),
                        onPressed: () => context.push('/history'),
                      ),
                      if (policy.canDiff)
                        AppSecondaryButton(
                          label: l.tr('Compare Versions', '版本对比'),
                          icon: AppIcons.diff(ui),
                          onPressed: () => context.push('/diff'),
                        ),
                    ],
                  ),
                ],
              ),
            ),

            // 空工作区首条记忆引导
            if (memory.notes.isEmpty) ...<Widget>[
              const SizedBox(height: 14),
              AppBanner(
                title: l.tr('No memory notes in this workspace yet', '当前工作区尚无记忆笔记'),
                content: policy.canEdit
                    ? l.tr(
                        'Click "New Note" or "Remember Statement" above to create your first verifiable note, then sign a snapshot for v1.',
                        '你可以点击上方“手工新建笔记”或“记住一句话”创建第一条可复查记忆，随后确认快照生成 v1。',
                      )
                    : l.tr('Current environment is read-only and empty.', '当前环境为只读模式且工作区为空。'),
                severity: AppBannerSeverity.info,
              ),
            ] else ...<Widget>[
              const SizedBox(height: 16),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      l.tr('Recent Snapshots', '最近快照'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  AppSecondaryButton(
                    label: l.tr('All History', '全部历史'),
                    onPressed: () => context.push('/history'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (memory.snapshots.isEmpty)
                AppBanner(
                  title: l.tr('No signed snapshots yet', '暂无已签名快照'),
                  content: l.tr(
                    'Save a note and confirm a snapshot to create a verifiable version.',
                    '保存笔记后确认一次快照即可产生可核验版本。',
                  ),
                )
              else
                ...memory.snapshots.take(3).map(
                      (snap) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: AppCard(
                          onTap: () => context.push('/history/${snap.version}'),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: <Widget>[
                                        Text(
                                          l.tr('Version v${snap.version}', '版本 v${snap.version}'),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        StatusBadge(
                                          status: snap.status,
                                          isMock: policy.isMock,
                                        ),
                                        if (snap.restoredFrom != null)
                                          AppChip(
                                            label: l.tr(
                                              'Restored from v${snap.restoredFrom}',
                                              '恢复自 v${snap.restoredFrom}',
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      l.tr(
                                        '${snap.noteCount} notes · ${formatLocalTime(snap.createdAt)}',
                                        '${snap.noteCount} 条笔记 · ${formatLocalTime(snap.createdAt)}',
                                      ),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color:
                                            AppColors.textSecondary(context, ui),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(AppIcons.chevronRight(ui), size: 16),
                            ],
                          ),
                        ),
                      ),
                    ),
            ],
          ],
        ],
      ),
    );
  }
}

class _StatCard extends ConsumerWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.hint,
  });

  final String label;
  final String value;
  final String hint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary(context, ui),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            hint,
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary(context, ui),
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
