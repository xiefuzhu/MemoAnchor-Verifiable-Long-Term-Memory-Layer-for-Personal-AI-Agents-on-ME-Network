import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/ui_family.dart';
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

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final err = InputValidator.validateRememberText(_textController.text);
    setState(() => _inputError = err);
    if (err != null) return;

    // 保留提交原文（不 trim）
    final res = await ref
        .read(memoryControllerProvider.notifier)
        .remember(_textController.text);
    if (!mounted || res == null) return;
    setState(() => _result = res);
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(uiFamilyProvider);
    final session = ref.watch(sessionControllerProvider);
    final policy = session.policy;
    final memState = ref.watch(memoryControllerProvider);

    if (policy == null || !policy.canRememberWithModel) {
      return AppPageScaffold(
        title: '记住一句话',
        showBack: true,
        body: AppBanner(
          title: '当前环境不支持模型写入',
          content: '需要后端启用 recall=model 且当前工作区可写。你仍可使用手工编辑保存笔记。',
          severity: AppBannerSeverity.warning,
          action: policy?.canEdit == true
              ? AppPrimaryButton(
                  label: '改用手工编辑',
                  onPressed: () => context.push('/edit'),
                )
              : null,
        ),
      );
    }

    return AppPageScaffold(
      title: '记住一句话（模型提取）',
      subtitle: '由后端模型从原话提取长期偏好并写入本地草稿',
      showBack: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const AppBanner(
            title: '模型数据披露提示',
            content:
                '提交后，本次输入的完整原话及现有笔记的标题/标签/ID 索引将发送至已配置的模型网关（不包含旧笔记正文）。请勿输入助记词、密钥或敏感凭据。模型无权自动签名上链。',
            severity: AppBannerSeverity.info,
          ),
          const SizedBox(height: 14),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                AppTextField(
                  controller: _textController,
                  label: '你想让 Agent 记住的话',
                  placeholder: '例如：我写代码默认使用 TypeScript。我的常用时区是新加坡时间。',
                  minLines: 4,
                  maxLines: 8,
                  errorText: _inputError,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: <Widget>[
                    AppPrimaryButton(
                      label: '提取并写入草稿',
                      icon: AppIcons.spark(ui),
                      loading: memState.isSaving,
                      onPressed: _submit,
                    ),
                    AppSecondaryButton(
                      label: '改用手工新建',
                      icon: AppIcons.edit(ui),
                      onPressed: () => context.push('/edit'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (memState.error != null) ...<Widget>[
            const SizedBox(height: 14),
            ErrorPanel(
              failure: memState.error!,
              onRetry: _submit,
            ),
          ],
          if (_result != null) ...<Widget>[
            const SizedBox(height: 16),
            switch (_result!) {
              RememberedUnchanged() => const AppBanner(
                  title: '无需更新记忆（unchanged）',
                  content: '模型判断本次原话不包含需要写入或修改的长期偏好，未改动草稿，也未产生签名请求。',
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
                    AppBanner(
                      title: '已写入本地草稿（共 ${changes.length} 项变更）',
                      content: '提取有误时可前往记忆库手工修正。若要存证，请先确认对应根的快照，再锚定本次操作回执。',
                      severity: AppBannerSeverity.success,
                    ),
                    const SizedBox(height: 12),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          HashView(
                            label: '候选快照根（v${candidate.version}）',
                            value: candidate.root,
                          ),
                          HashView(
                            label: '关联操作回执 ID',
                            value: action.id,
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: <Widget>[
                              AppPrimaryButton(
                                label: '确认快照并签名',
                                icon: AppIcons.sign(ui),
                                onPressed: () {
                                  ref
                                      .read(transactionControllerProvider.notifier)
                                      .prepareSnapshot();
                                  context.push('/transaction');
                                },
                              ),
                              AppSecondaryButton(
                                label: '查看版本对比',
                                icon: AppIcons.diff(ui),
                                onPressed: () => context.push('/diff'),
                              ),
                              AppSecondaryButton(
                                label: '查看回执详情',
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
