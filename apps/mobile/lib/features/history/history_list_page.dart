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

/// `/history` 快照时间轴与两版对比入口
class HistoryListPage extends ConsumerStatefulWidget {
  const HistoryListPage({super.key});

  @override
  ConsumerState<HistoryListPage> createState() => _HistoryListPageState();
}

class _HistoryListPageState extends ConsumerState<HistoryListPage> {
  int? _fromVersion;
  int? _toVersion; // null 表示草稿或默认

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(uiFamilyProvider);
    final l = ref.watch(appLocaleProvider);
    final policy = ref.watch(sessionControllerProvider).policy;
    final memory = ref.watch(memoryControllerProvider).memory;

    if (memory == null) {
      return AppPageScaffold(
        title: l.tr('Snapshot History', '历史快照'),
        showBack: true,
        body: AppProgress(label: l.tr('Loading snapshots…', '正在读取快照列表…')),
      );
    }

    final snapshots = memory.snapshots;

    return AppPageScaffold(
      title: l.tr('Snapshot Timeline', '历史快照时间轴'),
      subtitle: l.tr(
        'Newest first · On-chain head: ${memory.head != null ? 'v${memory.head}' : 'Unavailable'}',
        '按版本由新到旧展示 · 链上最高版本：${memory.head != null ? 'v${memory.head}' : '暂不可读'}',
      ),
      showBack: true,
      actions: <Widget>[
        AppIconButton(
          icon: AppIcons.refresh(ui),
          tooltip: l.tr('Refresh', '刷新'),
          onPressed: () =>
              ref.read(memoryControllerProvider.notifier).loadWorkspace(),
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (policy?.canDiff == true &&
              (snapshots.isNotEmpty || memory.dirty)) ...<Widget>[
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    l.tr('Compare Two Versions', '选择两个版本对比'),
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: AppDropdown<int?>(
                          label: l.tr('From Version (from)', '起始版本 (from)'),
                          value: _fromVersion,
                          items: <int?>[
                            null,
                            0,
                            ...snapshots.map((s) => s.version),
                          ],
                          labelBuilder: (v) {
                            if (v == null) return l.tr('Auto (Previous)', '自动（上一版）');
                            if (v == 0) return l.tr('Empty (v0)', '空集 (v0)');
                            return 'v$v';
                          },
                          onChanged: (v) => setState(() => _fromVersion = v),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: AppDropdown<int?>(
                          label: l.tr('Target Version (to)', '目标版本 (to)'),
                          value: _toVersion,
                          items: <int?>[
                            null,
                            ...snapshots.map((s) => s.version),
                          ],
                          labelBuilder: (v) => v == null
                              ? (memory.dirty
                                  ? l.tr('Current Draft', '当前未存证草稿')
                                  : l.tr('Latest Signed', '最新签名版'))
                              : 'v$v',
                          onChanged: (v) => setState(() => _toVersion = v),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  AppPrimaryButton(
                    label: l.tr('Compare Diff', '查看差异对比'),
                    icon: AppIcons.diff(ui),
                    onPressed: () {
                      final params = <String, String>{
                        if (_fromVersion != null) 'from': '$_fromVersion',
                        if (_toVersion != null) 'to': '$_toVersion',
                      };
                      final uri = Uri(path: '/diff', queryParameters: params.isEmpty ? null : params);
                      context.push(uri.toString());
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // 候选草稿卡片
          if (memory.dirty) ...<Widget>[
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          l.tr('Current Working Copy (Unanchored Draft)', '当前工作副本（未存证草稿）'),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      const StatusBadge(status: 'draft'),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(l.tr('Current notes: ${memory.notes.length}', '当前笔记数：${memory.notes.length} 条')),
                  if (memory.restoredFrom != null)
                    Text(l.tr('Restored from: v${memory.restoredFrom}', '恢复来源：v${memory.restoredFrom}')),
                  if (memory.candidate != null) ...<Widget>[
                    const SizedBox(height: 4),
                    HashView(
                      label: l.tr('Candidate Root (v${memory.candidate!.version})', '候选根（v${memory.candidate!.version}）'),
                      value: memory.candidate!.root,
                    ),
                    Text(
                      l.tr(
                        'Candidate built: ${formatLocalTime(memory.candidate!.createdAt)} (no confirmed tx yet)',
                        '候选生成时间：${formatLocalTime(memory.candidate!.createdAt)}（尚无已确认交易）',
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary(context, ui),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          if (snapshots.isEmpty)
            AppBanner(
              title: l.tr('No signed snapshots yet', '暂无已签名历史快照'),
              content: l.tr(
                'Sign your first snapshot to see the full verifiable version timeline here.',
                '完成首次快照签名后，所有历史版本将按新到旧排列在此处。',
              ),
            )
          else
            ...snapshots.map(
              (snap) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppCard(
                  onTap: () => context.push('/history/${snap.version}'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: <Widget>[
                                Text(
                                  l.tr('Version v${snap.version}', '版本 v${snap.version}'),
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                StatusBadge(
                                  status: snap.status,
                                  isMock: policy?.isMock == true,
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
                          ),
                          Icon(AppIcons.chevronRight(ui), size: 16),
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
                          color: AppColors.textSecondary(context, ui),
                        ),
                      ),
                      const SizedBox(height: 4),
                      HashView(label: 'Root', value: snap.root),
                      HashView(label: 'Tx', value: snap.txHash),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
