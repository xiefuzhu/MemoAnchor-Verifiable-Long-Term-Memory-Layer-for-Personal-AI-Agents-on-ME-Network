import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/ui_family.dart';
import '../../core/i18n/app_locale.dart';
import '../../core/providers.dart';
import '../../core/validation/input_validator.dart';
import '../../data/models/proof_models.dart';
import '../../shared/ui/adaptive_icons.dart';
import '../../shared/ui/adaptive_widgets.dart';
import '../../shared/widgets/diff_view.dart';
import '../../shared/widgets/error_panel.dart';
import '../../shared/widgets/hash_view.dart';
import '../transaction/transaction_controller.dart';
import 'memory_controller.dart';

/// `/remember` 自然语言模型记住页（POST /agent/remember）
class RememberPage extends ConsumerStatefulWidget {
  const RememberPage({super.key});

  @override
  ConsumerState<RememberPage> createState() => _RememberPageState();
}

class _RememberPageState extends ConsumerState<RememberPage> {
  final TextEditingController _textController = TextEditingController();
  String? _inputError;
  RememberedResult? _result;
  int _inputRevision = 0;
  bool _submitting = false;
  bool _refreshing = false;
  bool _postFailed = false;

  bool _refreshPending(WorkspaceMemoryState state) =>
      _result is RememberedSaved &&
      (_refreshing || state.isLoading || state.error != null);

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  void _inputChanged(String _) {
    setState(() {
      _inputRevision++;
      _postFailed = false;
      _inputError = null;
      _result = null;
    });
  }

  Future<void> _submit() async {
    final state = ref.read(memoryControllerProvider);
    if (_submitting || _refreshing || state.isSaving || _refreshPending(state)) {
      return;
    }
    final text = _textController.text;
    final revision = _inputRevision;
    final err = InputValidator.validateRememberText(text);
    setState(() {
      _result = null;
      _postFailed = false;
      _inputError = err;
      _submitting = err == null;
    });
    if (err != null) return;

    try {
      final result = await ref
          .read(memoryControllerProvider.notifier)
          .remember(text);
      if (!mounted || revision != _inputRevision) return;
      setState(() {
        _result = result;
        _postFailed = result == null;
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _retryRefresh() async {
    if (_refreshing || _result is! RememberedSaved) return;
    setState(() => _refreshing = true);
    try {
      await ref.read(memoryControllerProvider.notifier).loadWorkspace();
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(uiFamilyProvider);
    final l = ref.watch(appLocaleProvider);
    final session = ref.watch(sessionControllerProvider);
    final policy = session.policy;
    final memState = ref.watch(memoryControllerProvider);
    final pending = _refreshPending(memState);
    final refreshing = _refreshing || memState.isLoading;

    if (policy == null || !policy.canRememberWithModel) {
      return AppPageScaffold(
        title: l.tr('Remember Statement', '记住一句话'),
        showBack: true,
        body: AppBanner(
          title: l.tr('Model-assisted capture unavailable', '当前环境不支持模型写入'),
          content: l.tr(
            'Requires backend recall=model and a writable workspace. You can still save notes manually.',
            '需要后端启用 recall=model 且当前工作区可写。你仍可使用手工编辑保存笔记。',
          ),
          severity: AppBannerSeverity.warning,
          action: policy?.canEdit == true
              ? AppPrimaryButton(
                  label: l.tr('Edit Manually', '改用手工编辑'),
                  onPressed: () => context.push('/edit'),
                )
              : null,
        ),
      );
    }

    return AppPageScaffold(
      title: l.tr('Remember Statement (LLM Capture)', '记住一句话（模型提取）'),
      subtitle: l.tr(
        'Extracts quoted long-term preferences into local draft',
        '由后端模型从原话提取长期偏好并写入本地草稿',
      ),
      showBack: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AppBanner(
            title: l.tr('Model Data Disclosure', '模型数据披露提示'),
            content: l.tr(
              'Submitting sends your statement plus existing note titles/tags/IDs (never old note bodies) to the configured LLM gateway. Never enter keys or secrets. The model cannot sign or broadcast transactions.',
              '提交后，本次输入的完整原话及现有笔记的标题/标签/ID 索引将发送至已配置的模型网关（不包含旧笔记正文）。请勿输入助记词、密钥或敏感凭据。模型无权自动签名上链。',
            ),
            severity: AppBannerSeverity.info,
          ),
          const SizedBox(height: 14),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                AppTextField(
                  controller: _textController,
                  label: l.tr('What should the agent remember?', '你想让 Agent 记住的话'),
                  placeholder: l.tr(
                    'e.g. I use TypeScript by default. My preferred timezone is Singapore (UTC+8).',
                    '例如：我写代码默认使用 TypeScript。我的常用时区是新加坡时间。',
                  ),
                  minLines: 4,
                  maxLines: 8,
                  errorText: _inputError,
                  onChanged: _inputChanged,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: <Widget>[
                    AppPrimaryButton(
                      label: l.tr('Extract & Save to Draft', '提取并写入草稿'),
                      icon: AppIcons.spark(ui),
                      loading: _submitting || memState.isSaving,
                      onPressed: pending || _refreshing ? null : _submit,
                    ),
                    AppSecondaryButton(
                      label: l.tr('Create Manually', '改用手工新建'),
                      icon: AppIcons.edit(ui),
                      onPressed: () => context.push('/edit'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_postFailed && memState.error != null) ...<Widget>[
            const SizedBox(height: 14),
            ErrorPanel(
              failure: memState.error!,
              onRetry: _submit,
            ),
          ],
          if (_result != null) ...<Widget>[
            const SizedBox(height: 16),
            switch (_result!) {
              RememberedUnchanged() => AppBanner(
                  title: l.tr('No memory update needed (unchanged)', '无需更新记忆（unchanged）'),
                  content: l.tr(
                    'The model determined this statement contains no durable preferences to save. Draft unchanged and no signature requested.',
                    '模型判断本次原话不包含需要写入或修改的长期偏好，未改动草稿，也未产生签名请求。',
                  ),
                  severity: AppBannerSeverity.info,
                ),
              RememberedSaved(
                :final changes,
                :final action,
                :final candidate,
              ) =>
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (pending)
                      AppBanner(
                        title: refreshing
                            ? l.tr('Saved to local draft — refreshing workspace', '已写入本地草稿，正在刷新工作区')
                            : l.tr('Saved to local draft — workspace refresh failed', '已写入本地草稿，但工作区刷新失败'),
                        content: l.tr(
                          'Receipt preserved; do not resubmit. Confirm snapshot after refresh succeeds.',
                          '回执已保留，无需重复写入。刷新成功后可确认快照并签名。',
                        ),
                        severity: AppBannerSeverity.warning,
                        action: AppPrimaryButton(
                          label: l.tr('Retry Refresh', '重试刷新'),
                          loading: refreshing,
                          onPressed: refreshing ? null : _retryRefresh,
                        ),
                      )
                    else
                      AppBanner(
                        title: l.tr(
                          'Saved to local draft (${changes.length} changes)',
                          '已写入本地草稿（共 ${changes.length} 项变更）',
                        ),
                        content: l.tr(
                          'You can manually edit any note in the Memory Vault. To anchor on-chain, confirm the snapshot for this root first, then anchor the action receipt.',
                          '提取有误时可前往记忆库手工修正。若要存证，请先确认对应根的快照，再锚定本次操作回执。',
                        ),
                        severity: AppBannerSeverity.success,
                      ),
                    const SizedBox(height: 12),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          HashView(
                            label: l.tr('Candidate Root (v${candidate.version})', '候选快照根（v${candidate.version}）'),
                            value: candidate.root,
                          ),
                          HashView(
                            label: l.tr('Action Receipt ID', '关联操作回执 ID'),
                            value: action.id,
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: <Widget>[
                              if (!pending) ...<Widget>[
                                AppPrimaryButton(
                                  label: l.tr('Confirm Snapshot & Sign', '确认快照并签名'),
                                  icon: AppIcons.sign(ui),
                                  onPressed: () {
                                    final state = ref.read(memoryControllerProvider);
                                    if (_result is! RememberedSaved ||
                                        _submitting ||
                                        _refreshPending(state)) {
                                      return;
                                    }
                                    ref
                                        .read(transactionControllerProvider.notifier)
                                        .prepareSnapshot();
                                    context.push('/transaction');
                                  },
                                ),
                                AppSecondaryButton(
                                  label: l.tr('View Version Diff', '查看版本对比'),
                                  icon: AppIcons.diff(ui),
                                  onPressed: () => context.push('/diff'),
                                ),
                              ],
                              AppSecondaryButton(
                                label: l.tr('View Receipt Details', '查看回执详情'),
                                icon: AppIcons.audit(ui),
                                onPressed: () =>
                                    context.push('/audit/${action.id}'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    DiffView(changes: changes),
                  ],
                ),
            },
          ],
        ],
      ),
    );
  }
}
