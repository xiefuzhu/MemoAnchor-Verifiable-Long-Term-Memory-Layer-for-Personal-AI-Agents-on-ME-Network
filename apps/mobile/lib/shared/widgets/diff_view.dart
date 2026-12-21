import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/ui_family.dart';
import '../../core/i18n/app_locale.dart';
import '../../data/models/proof_models.dart';
import '../ui/adaptive_widgets.dart';
import 'hash_view.dart';

/// 分组展示 NoteChange（新增、修改、移除）及可展开字段级差异。
class DiffView extends ConsumerWidget {
  const DiffView({
    super.key,
    required this.changes,
    this.emptyHint,
  });

  final List<NoteChangeModel> changes;
  final String? emptyHint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    final l = ref.watch(appLocaleProvider);
    if (changes.isEmpty) {
      return AppBanner(
        title: emptyHint ?? l.tr('No differences between the two revisions.', '两端笔记内容无差异。'),
        severity: AppBannerSeverity.info,
      );
    }

    final added = changes.where((c) => c.kind == 'added').toList();
    final updated = changes.where((c) => c.kind == 'updated').toList();
    final removed = changes.where((c) => c.kind == 'removed').toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (added.isNotEmpty) ...<Widget>[
          _SectionTitle(
            title: l.tr('Added (${added.length})', '新增（${added.length}）'),
            color: AppColors.success(context, ui),
          ),
          const SizedBox(height: 8),
          ...added.map((c) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _ChangeCard(change: c),
              )),
        ],
        if (updated.isNotEmpty) ...<Widget>[
          _SectionTitle(
            title: l.tr('Updated (${updated.length})', '修改（${updated.length}）'),
            color: AppColors.warning(context, ui),
          ),
          const SizedBox(height: 8),
          ...updated.map((c) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _ChangeCard(change: c),
              )),
        ],
        if (removed.isNotEmpty) ...<Widget>[
          _SectionTitle(
            title: l.tr('Removed (${removed.length})', '移除（${removed.length}）'),
            color: AppColors.danger(context, ui),
          ),
          const SizedBox(height: 8),
          ...removed.map((c) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _ChangeCard(change: c),
              )),
        ],
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.color});

  final String title;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: color,
      ),
    );
  }
}

class _ChangeCard extends ConsumerStatefulWidget {
  const _ChangeCard({required this.change});

  final NoteChangeModel change;

  @override
  ConsumerState<_ChangeCard> createState() => _ChangeCardState();
}

class _ChangeCardState extends ConsumerState<_ChangeCard> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(uiFamilyProvider);
    final l = ref.watch(appLocaleProvider);
    final change = widget.change;
    final title = change.after?.title ?? change.before?.title ?? change.id;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              AppSecondaryButton(
                label: _expanded
                    ? l.tr('Hide Fields', '收起字段')
                    : l.tr('Show Fields', '展开字段'),
                onPressed: () => setState(() => _expanded = !_expanded),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            l.tr(
              'ID: ${change.id} · Changed fields: ${change.fields.isEmpty ? 'Full note' : change.fields.join(', ')}',
              'ID: ${change.id} · 变化字段: ${change.fields.isEmpty ? '整条' : change.fields.join(', ')}',
            ),
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary(context, ui),
            ),
          ),
          if (_expanded) ...<Widget>[
            const AppDivider(height: 16),
            if (change.before != null) ...<Widget>[
              Text(
                l.tr('Before:', '变更前：'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.danger(context, ui),
                ),
              ),
              const SizedBox(height: 4),
              _NoteDiffSummary(
                locale: l,
                title: change.before!.title,
                body: change.before!.body,
                tags: change.before!.tags,
                links: change.before!.links,
                updatedAt: change.before!.updatedAt,
              ),
            ],
            if (change.before != null && change.after != null)
              const SizedBox(height: 10),
            if (change.after != null) ...<Widget>[
              Text(
                l.tr('After:', '变更后：'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.success(context, ui),
                ),
              ),
              const SizedBox(height: 4),
              _NoteDiffSummary(
                locale: l,
                title: change.after!.title,
                body: change.after!.body,
                tags: change.after!.tags,
                links: change.after!.links,
                updatedAt: change.after!.updatedAt,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _NoteDiffSummary extends StatelessWidget {
  const _NoteDiffSummary({
    required this.locale,
    required this.title,
    required this.body,
    required this.tags,
    required this.links,
    required this.updatedAt,
  });

  final AppLocale locale;
  final String title;
  final String body;
  final List<String> tags;
  final List<String> links;
  final String updatedAt;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(locale.tr('Title: $title', '标题：$title'),
            style: const TextStyle(fontSize: 13)),
        const SizedBox(height: 2),
        Text(locale.tr('Body: $body', '正文：$body'),
            style: const TextStyle(fontSize: 13)),
        if (tags.isNotEmpty)
          Text(
            locale.tr('Tags: ${tags.join(', ')}', '标签：${tags.join('、')}'),
            style: const TextStyle(fontSize: 12),
          ),
        if (links.isNotEmpty)
          Text(
            locale.tr('Links: ${links.join(', ')}', '关联：${links.join(', ')}'),
            style: const TextStyle(fontSize: 12),
          ),
        Text(
          locale.tr(
            'Updated: ${formatLocalTime(updatedAt)}',
            '更新时间：${formatLocalTime(updatedAt)}',
          ),
          style: const TextStyle(fontSize: 11),
        ),
      ],
    );
  }
}
