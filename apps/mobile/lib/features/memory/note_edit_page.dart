import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/ui_family.dart';
import '../../core/i18n/app_locale.dart';
import '../../core/validation/input_validator.dart';
import '../../data/models/common_models.dart';
import '../../shared/ui/adaptive_icons.dart';
import '../../shared/ui/adaptive_widgets.dart';
import '../../shared/widgets/error_panel.dart';
import 'memory_controller.dart';

/// `/edit` 手工新增或编辑笔记页
class NoteEditPage extends ConsumerStatefulWidget {
  const NoteEditPage({super.key, this.existing});

  final NoteModel? existing;

  @override
  ConsumerState<NoteEditPage> createState() => _NoteEditPageState();
}

class _NoteEditPageState extends ConsumerState<NoteEditPage> {
  late final TextEditingController _titleController;
  late final TextEditingController _bodyController;
  final TextEditingController _tagInputController = TextEditingController();

  late List<String> _tags;
  late List<String> _links;
  bool _tagsTouched = false;
  bool _linksTouched = false;
  bool _dirty = false;
  bool _saving = false;
  String? _titleError;
  String? _bodyError;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.existing?.title ?? '');
    _bodyController = TextEditingController(text: widget.existing?.body ?? '');
    _tags = List<String>.from(widget.existing?.tags ?? const <String>[]);
    _links = List<String>.from(widget.existing?.links ?? const <String>[]);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    _tagInputController.dispose();
    super.dispose();
  }

  void _addTag() {
    if (_saving) return;
    final raw = _tagInputController.text.trim();
    if (raw.isEmpty) return;
    final err = InputValidator.validateTagOrLink(raw, label: tr('Tag', '标签'));
    final ui = ref.read(uiFamilyProvider);
    if (err != null) {
      showAppToast(context, ui, err, severity: AppBannerSeverity.warning);
      return;
    }
    if (!_tags.contains(raw)) {
      setState(() {
        _tags.add(raw);
        _tagsTouched = true;
        _dirty = true;
      });
    }
    _tagInputController.clear();
  }

  Future<bool> _confirmLeaveIfDirty() async {
    if (_saving) return false;
    if (!_dirty) return true;
    final ui = ref.read(uiFamilyProvider);
    return showAppConfirmDialog(
      context: context,
      ui: ui,
      title: tr('Discard unsaved edits?', '放弃未提交修改？'),
      message: tr(
        'This form has unsaved edits. Leaving now will discard them.',
        '当前表单有尚未保存的内容，离开后将丢失这些编辑。',
      ),
      confirmLabel: tr('Discard & Leave', '放弃离开'),
      cancelLabel: tr('Keep Editing', '继续编辑'),
      isDanger: true,
    );
  }

  Future<void> _submit() async {
    if (_saving || ref.read(memoryControllerProvider).isSaving) return;
    final titleErr = InputValidator.validateTitle(_titleController.text);
    final bodyErr = InputValidator.validateBody(_bodyController.text);
    setState(() {
      _titleError = titleErr;
      _bodyError = bodyErr;
    });
    if (titleErr != null || bodyErr != null) return;

    // 精确语义：编辑已有笔记时，若未改动 tags/links 则省略字段以保留原值；
    // 若改动或显式清空，则传当前列表（空数组 [] 即清空）。
    final input = NoteInput(
      id: widget.existing?.id,
      title: _titleController.text.trim(),
      body: _bodyController.text.trim(),
      tags: widget.existing == null || _tagsTouched
          ? List<String>.unmodifiable(_tags)
          : null,
      links: widget.existing == null || _linksTouched
          ? List<String>.unmodifiable(_links)
          : null,
    );

    setState(() => _saving = true);
    FocusScope.of(context).unfocus();
    try {
      final updated = await ref.read(memoryControllerProvider.notifier).saveNote(input);
      if (!mounted || updated == null) return;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    final ui = ref.read(uiFamilyProvider);
    setState(() => _dirty = false);
    showAppToast(
      context,
      ui,
      tr('Saved to local draft (unanchored)', '已保存到本地草稿（未存证）'),
      severity: AppBannerSeverity.success,
    );
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(uiFamilyProvider);
    final l = ref.watch(appLocaleProvider);
    final memState = ref.watch(memoryControllerProvider);
    final allNotes = memState.memory?.notes ?? const <NoteModel>[];
    final linkCandidates = allNotes
        .where((n) => n.id != widget.existing?.id)
        .toList(growable: false);

    return PopScope(
      canPop: !_dirty && !_saving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await _confirmLeaveIfDirty();
        if (leave && context.mounted) {
          context.pop();
        }
      },
      child: AppPageScaffold(
        title: widget.existing == null
            ? l.tr('New Note', '新建笔记')
            : l.tr('Edit Note', '编辑笔记'),
        subtitle: widget.existing != null
            ? 'ID: ${widget.existing!.id}'
            : l.tr('Writes to local draft', '写入本地草稿'),
        showBack: true,
        onBack: () async {
          final leave = await _confirmLeaveIfDirty();
          if (leave && context.mounted) {
            context.pop();
          }
        },
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (widget.existing?.isAgentOrigin == true) ...<Widget>[
              AppBanner(
                title: l.tr('Manual Takeover Notice', '手工接管提示'),
                content: l.tr(
                  'This note was originally extracted by the model. Saving manually transfers ownership so future LLM calls cannot overwrite it in-place.',
                  '该笔记原本由模型提取创建。手工保存后将转为人工接管笔记，后续模型将无法原地改写此笔记。',
                ),
                severity: AppBannerSeverity.warning,
              ),
              const SizedBox(height: 14),
            ],
            if (memState.error != null) ...<Widget>[
              ErrorPanel(failure: memState.error!),
              const SizedBox(height: 14),
            ],
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  AppTextField(
                    controller: _titleController,
                    enabled: !_saving,
                    label: l.tr('Title (required, 1–120 chars)', '标题（必填，1~120 字符）'),
                    placeholder: l.tr('e.g. Travel Preference', '例如：出行偏好'),
                    errorText: _titleError,
                    onChanged: (_) => setState(() => _dirty = true),
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _bodyController,
                    enabled: !_saving,
                    label: l.tr('Body (required, 1–32000 chars)', '正文（必填，1~32000 字符）'),
                    placeholder: l.tr('Enter long-term memory content…', '输入长期记忆内容…'),
                    minLines: 5,
                    maxLines: 12,
                    errorText: _bodyError,
                    onChanged: (_) => setState(() => _dirty = true),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: AppTextField(
                          controller: _tagInputController,
                          enabled: !_saving,
                          label: l.tr('Tags', '标签'),
                          placeholder: l.tr('Type a tag and click Add', '输入标签后点击添加'),
                          onSubmitted: (_) => _addTag(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Padding(
                        padding: const EdgeInsets.only(top: 18),
                        child: AppSecondaryButton(
                          label: l.tr('Add', '添加'),
                          icon: AppIcons.add(ui),
                          onPressed: _saving ? null : _addTag,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_tags.isNotEmpty) ...<Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        ..._tags.map(
                          (tag) => AppChip(
                            label: '#$tag',
                            onDeleted: _saving ? null : () => setState(() {
                              _tags.remove(tag);
                              _tagsTouched = true;
                              _dirty = true;
                            }),
                          ),
                        ),
                        AppSecondaryButton(
                          label: l.tr('Clear All Tags', '清空全部标签'),
                          onPressed: _saving ? null : () => setState(() {
                            _tags.clear();
                            _tagsTouched = true;
                            _dirty = true;
                          }),
                        ),
                      ],
                    ),
                  ] else
                    Text(
                      widget.existing != null && !_tagsTouched
                          ? l.tr(
                              'Tags unchanged (omitted on save to preserve existing tags).',
                              '未修改标签（保存时省略字段以保留原值）。',
                            )
                          : l.tr(
                              'No tags (submits empty array on save).',
                              '当前无标签（保存时将提交空数组）。',
                            ),
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary(context, ui),
                      ),
                    ),
                  const AppDivider(height: 24),
                  Text(
                    l.tr('Link Other Notes', '关联其他笔记'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  if (linkCandidates.isEmpty)
                    Text(
                      l.tr('No other notes available to link in this workspace.', '当前工作区暂无其他可关联笔记。'),
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary(context, ui),
                      ),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: linkCandidates.map((n) {
                        final selected = _links.contains(n.id);
                        return AppChip(
                          label: '${n.title} (${n.id})',
                          selected: selected,
                          onTap: _saving ? null : () => setState(() {
                            if (selected) {
                              _links.remove(n.id);
                            } else {
                              _links.add(n.id);
                            }
                            _linksTouched = true;
                            _dirty = true;
                          }),
                        );
                      }).toList(),
                    ),
                  const SizedBox(height: 20),
                  Row(
                    children: <Widget>[
                      AppPrimaryButton(
                        label: l.tr('Save to Working Copy', '保存到工作副本'),
                        icon: AppIcons.verify(ui),
                        loading: _saving || memState.isSaving,
                        onPressed: _submit,
                      ),
                      const SizedBox(width: 10),
                      AppSecondaryButton(
                        label: l.tr('Cancel', '取消'),
                        onPressed: _saving ? null : () async {
                          final leave = await _confirmLeaveIfDirty();
                          if (leave && context.mounted) {
                            context.pop();
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
