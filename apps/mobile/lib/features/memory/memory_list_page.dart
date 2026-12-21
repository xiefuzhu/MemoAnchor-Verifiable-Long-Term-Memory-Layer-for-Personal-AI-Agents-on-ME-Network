import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/ui_family.dart';
import '../../core/i18n/app_locale.dart';
import '../../core/providers.dart';
import '../../data/models/common_models.dart';
import '../../shared/ui/adaptive_icons.dart';
import '../../shared/ui/adaptive_widgets.dart';
import '../../shared/widgets/error_panel.dart';
import '../../shared/widgets/hash_view.dart';
import 'memory_controller.dart';

enum _NoteSortMode { updatedDesc, titleAsc }

/// `/memory` 记忆库列表页（本地标签筛选与排序不修改原始核验材料）
class MemoryListPage extends ConsumerStatefulWidget {
  const MemoryListPage({super.key});

  @override
  ConsumerState<MemoryListPage> createState() => _MemoryListPageState();
}

class _MemoryListPageState extends ConsumerState<MemoryListPage> {
  String? _selectedTag;
  _NoteSortMode _sortMode = _NoteSortMode.updatedDesc;

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(uiFamilyProvider);
    final l = ref.watch(appLocaleProvider);
    final session = ref.watch(sessionControllerProvider);
    final memState = ref.watch(memoryControllerProvider);
    final policy = session.policy;
    final memory = memState.memory;

    final changedIds = <String>{
      if (memState.draftDiff != null)
        ...memState.draftDiff!.changes.map((c) => c.id),
    };

    // 收集所有标签用于本地筛选
    final allTags = <String>{};
    if (memory != null) {
      for (final note in memory.notes) {
        allTags.addAll(note.tags);
      }
    }
    final sortedTags = allTags.toList()..sort();

    // 生成仅用于展示的副本列表（绝不改动 memory.notes 原顺序）
    final displayNotes = <NoteModel>[
      if (memory != null)
        ...memory.notes.where(
          (n) => _selectedTag == null || n.tags.contains(_selectedTag),
        ),
    ];
    displayNotes.sort((a, b) {
      if (_sortMode == _NoteSortMode.titleAsc) {
        return a.title.compareTo(b.title);
      }
      return b.updatedAt.compareTo(a.updatedAt);
    });

    return AppPageScaffold(
      title: l.tr('Memory Vault', '记忆库'),
      subtitle: memory != null
          ? l.tr(
              '${memory.notes.length} notes${memory.dirty ? ' · Unanchored draft' : ''}',
              '共 ${memory.notes.length} 条笔记${memory.dirty ? ' · 含未存证草稿' : ''}',
            )
          : null,
      actions: <Widget>[
        AppIconButton(
          icon: AppIcons.history(ui),
          tooltip: l.tr('Snapshot history', '历史快照'),
          onPressed: () => context.push('/history'),
        ),
        if (policy?.canEdit == true)
          AppPrimaryButton(
            label: l.tr('New', '新建'),
            icon: AppIcons.add(ui),
            onPressed: () => context.push('/edit'),
          ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (memState.error != null) ...<Widget>[
            ErrorPanel(
              failure: memState.error!,
              onRetry: () =>
                  ref.read(memoryControllerProvider.notifier).loadWorkspace(),
            ),
            const SizedBox(height: 12),
          ],

          if (memState.isLoading && memory == null)
            AppProgress(label: l.tr('Loading memory vault…', '正在读取记忆库…'))
          else if (memory != null) ...<Widget>[
            // 筛选与排序条
            Row(
              children: <Widget>[
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: <Widget>[
                        AppChip(
                          label: l.tr('All (${memory.notes.length})', '全部 (${memory.notes.length})'),
                          selected: _selectedTag == null,
                          onTap: () => setState(() => _selectedTag = null),
                        ),
                        const SizedBox(width: 8),
                        ...sortedTags.map(
                          (tag) => Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: AppChip(
                              label: tag,
                              selected: _selectedTag == tag,
                              onTap: () => setState(() {
                                _selectedTag = _selectedTag == tag ? null : tag;
                              }),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 165,
                  child: AppDropdown<_NoteSortMode>(
                    value: _sortMode,
                    items: _NoteSortMode.values,
                    labelBuilder: (m) => m == _NoteSortMode.updatedDesc
                        ? l.tr('Sort by Updated', '按更新时间')
                        : l.tr('Sort by Title', '按标题排序'),
                    onChanged: (v) {
                      if (v != null) setState(() => _sortMode = v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            if (displayNotes.isEmpty)
              AppBanner(
                title: l.tr('No notes match the current filter', '当前筛选条件下暂无笔记'),
                severity: AppBannerSeverity.info,
              )
            else
              ...displayNotes.map(
                (note) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AppCard(
                    onTap: () => context.push('/memory/${note.id}'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                note.title,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (changedIds.contains(note.id))
                              AppChip(label: l.tr('Draft Modified', '草稿已修改'), selected: true),
                            const SizedBox(width: 6),
                            AppChip(
                              label: note.isAgentOrigin
                                  ? l.tr('Agent Extracted', '模型提取')
                                  : l.tr('Manual Note', '手工笔记'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          note.body,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            ...note.tags.map((t) => AppChip(label: '#$t')),
                            if (note.links.isNotEmpty)
                              Text(
                                l.tr('${note.links.length} links', '关联 ${note.links.length} 条'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textSecondary(context, ui),
                                ),
                              ),
                            Text(
                              l.tr(
                                'Updated ${formatLocalTime(note.updatedAt)}',
                                '更新于 ${formatLocalTime(note.updatedAt)}',
                              ),
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary(context, ui),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
