import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/ui_family.dart';
import '../../core/i18n/app_locale.dart';
import '../../core/providers.dart';
import '../../data/models/common_models.dart';
import '../../shared/ui/adaptive_icons.dart';
import '../../shared/ui/adaptive_widgets.dart';
import '../../shared/widgets/hash_view.dart';
import 'memory_controller.dart';

/// `/memory/:id` 笔记详情页（支持同版 links 跳转，缺失目标提示不可用，不递归展开循环关联）
class NoteDetailPage extends ConsumerWidget {
  const NoteDetailPage({
    super.key,
    required this.noteId,
    this.readonlyNote,
    this.readonlySiblings,
    this.readonlyVersion,
  });

  final String noteId;
  final NoteModel? readonlyNote;
  final List<NoteModel>? readonlySiblings;
  final int? readonlyVersion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    final l = ref.watch(appLocaleProvider);
    final policy = ref.watch(sessionControllerProvider).policy;
    final workspaceMemory = ref.watch(memoryControllerProvider).memory;

    final isHistorical = readonlyVersion != null;
    final pool = isHistorical
        ? (readonlySiblings ?? const <NoteModel>[])
        : (workspaceMemory?.notes ?? const <NoteModel>[]);

    NoteModel? note = readonlyNote;
    if (note == null) {
      for (final candidate in pool) {
        if (candidate.id == noteId) {
          note = candidate;
          break;
        }
      }
    }

    if (note == null) {
      return AppPageScaffold(
        title: l.tr('Note Unavailable', '笔记不可用'),
        showBack: true,
        body: AppBanner(
          title: l.tr('Target note not found (ID: $noteId)', '未找到目标笔记（ID: $noteId）'),
          content: l.tr(
            'This linked note does not exist or was removed in this version.',
            '该关联目标在当前版本中不存在或已被移除。',
          ),
          severity: AppBannerSeverity.warning,
        ),
      );
    }

    final currentNote = note;
    final poolById = <String, NoteModel>{for (final n in pool) n.id: n};

    return AppPageScaffold(
      title: currentNote.title,
      subtitle: isHistorical
          ? l.tr('Historical v$readonlyVersion (Read-Only)', '历史版本 v$readonlyVersion（只读）')
          : (currentNote.isAgentOrigin
              ? l.tr('Agent-Extracted Note', '模型提取笔记')
              : l.tr('Manual Note', '手工笔记')),
      showBack: true,
      actions: <Widget>[
        if (!isHistorical && policy?.canEdit == true)
          AppPrimaryButton(
            label: l.tr('Edit', '编辑'),
            icon: AppIcons.edit(ui),
            onPressed: () => context.push('/edit', extra: currentNote),
          ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: <Widget>[
                    AppChip(label: 'ID: ${currentNote.id}'),
                    AppChip(
                      label: currentNote.isAgentOrigin
                          ? l.tr('Origin: Agent Model', '来源：Agent 模型')
                          : l.tr('Origin: Manual Edit', '来源：手工编辑'),
                    ),
                    AppChip(
                      label: l.tr(
                        'Updated: ${formatLocalTime(currentNote.updatedAt)}',
                        '更新：${formatLocalTime(currentNote.updatedAt)}',
                      ),
                    ),
                  ],
                ),
                const AppDivider(height: 20),
                AppSelectableText(
                  currentNote.body,
                  style: const TextStyle(fontSize: 15, height: 1.55),
                ),
                if (currentNote.tags.isNotEmpty) ...<Widget>[
                  const AppDivider(height: 20),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: currentNote.tags
                        .map((t) => AppChip(label: '#$t'))
                        .toList(),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(AppIcons.link(ui), size: 16),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        l.tr(
                          'Linked Notes (${currentNote.links.length})',
                          '关联笔记（${currentNote.links.length}）',
                        ),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (currentNote.links.isEmpty)
                  Text(
                    l.tr('No outgoing links on this note.', '此笔记暂无正向关联。'),
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary(context, ui),
                    ),
                  )
                else
                  ...currentNote.links.map((targetId) {
                    final target = poolById[targetId];
                    if (target == null) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: AppBanner(
                          title: l.tr('Linked target unavailable: $targetId', '关联目标不可用：$targetId'),
                          content: l.tr('This note does not exist in this version.', '该笔记在当前版本中不存在。'),
                          severity: AppBannerSeverity.warning,
                        ),
                      );
                    }
                    final isSelf = target.id == currentNote.id;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AppCard(
                        onTap: isSelf
                            ? null
                            : () {
                                if (isHistorical) {
                                  context.push(
                                    '/memory/${target.id}',
                                    extra: <String, dynamic>{
                                      'note': target,
                                      'siblings': pool,
                                      'version': readonlyVersion,
                                    },
                                  );
                                } else {
                                  context.push('/memory/${target.id}');
                                }
                              },
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    target.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    isSelf
                                        ? l.tr('Self-reference (not expanded)', '指向自身（不循环展开）')
                                        : 'ID: ${target.id}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary(context, ui),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (!isSelf)
                              Icon(AppIcons.chevronRight(ui), size: 16),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
