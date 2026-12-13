import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/ui_family.dart';
import '../../core/providers.dart';
import '../../core/validation/input_validator.dart';
import '../../shared/ui/adaptive_icons.dart';
import '../../shared/ui/adaptive_widgets.dart';
import '../../shared/widgets/error_panel.dart';
import '../../shared/widgets/hash_view.dart';
import 'transaction_controller.dart';

/// `/transaction` 共用交易确认与断线恢复页
class TransactionPage extends ConsumerStatefulWidget {
  const TransactionPage({super.key});

  @override
  ConsumerState<TransactionPage> createState() => _TransactionPageState();
}

class _TransactionPageState extends ConsumerState<TransactionPage> {
  final TextEditingController _manualTxHashController = TextEditingController();

  @override
  void dispose() {
    ref.read(transactionControllerProvider.notifier).stopForegroundWaiting();
    _manualTxHashController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(uiFamilyProvider);
    final session = ref.watch(sessionControllerProvider);
    final txState = ref.watch(transactionControllerProvider);
    final policy = session.policy;
    final adapter = ref.watch(walletAdapterProvider);
    final prepared = txState.prepared;

    return AppPageScaffold(
      title: txState.kind == 'snapshot' ? '确认快照交易' : '确认回执存证交易',
      subtitle: '发送器：${adapter.adapterName}',
      showBack: true,
      onBack: () {
        ref.read(transactionControllerProvider.notifier).stopForegroundWaiting();
        context.pop();
      },
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (txState.statusMessage != null) ...<Widget>[
            AppBanner(
              title: switch (txState.step) {
                TxFlowStep.confirmed => '交易已确认上链',
                TxFlowStep.rejected => '已取消发送',
                TxFlowStep.unknownRecovery => '需要核对与恢复',
                TxFlowStep.failed => '交易未完成',
                _ => '交易进度',
              },
              content: txState.statusMessage,
              severity: switch (txState.step) {
                TxFlowStep.confirmed => AppBannerSeverity.success,
                TxFlowStep.failed => AppBannerSeverity.error,
                TxFlowStep.rejected ||
                TxFlowStep.unknownRecovery =>
                  AppBannerSeverity.warning,
                _ => AppBannerSeverity.info,
              },
            ),
            const SizedBox(height: 14),
          ],

          if (txState.error != null) ...<Widget>[
            ErrorPanel(failure: txState.error!),
            const SizedBox(height: 14),
          ],

          if (txState.step == TxFlowStep.preparing)
            const AppProgress(label: '正在准备交易并核对参数…'),

          if (prepared != null) ...<Widget>[
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    '交易确认摘要（已通过工作区、合约与 0x0 金额预检）',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  Text('环境：${policy?.environmentLabel ?? ''}'),
                  Text(
                    '操作类型：${prepared.kind == 'snapshot' ? '记忆快照 (append)' : '操作回执 (approve)'} · 目标版本：v${prepared.version}',
                  ),
                  Text('链 ID：${prepared.chainId} · 附带金额：${prepared.tx.value}'),
                  const AppDivider(height: 16),
                  HashView(label: '发送账户 (from)', value: prepared.tx.from),
                  HashView(label: '目标合约 (to)', value: prepared.tx.to),
                  HashView(label: '操作 ID', value: prepared.operationId),
                  HashView(label: '记忆根 (root)', value: prepared.root),
                  if (prepared.digest != null)
                    HashView(label: '回执摘要 (digest)', value: prepared.digest!),
                  if (!adapter.isLocalDev) ...<Widget>[
                    const AppDivider(height: 16),
                    const Text(
                      '外部钱包原样 tx 载荷（禁止重写 data）：',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    AppSecondaryButton(
                      label: '复制原样 tx JSON',
                      icon: AppIcons.copy(ui),
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(
                            text: const JsonEncoder.withIndent('  ')
                                .convert(prepared.tx.rawJson),
                          ),
                        );
                        if (context.mounted) {
                          showAppToast(context, ui, '已复制原样 tx JSON');
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    AppTextField(
                      controller: _manualTxHashController,
                      label: '钱包广播后填入交易哈希 (0x…64位十六进制) 进行确认',
                      placeholder: '0x...',
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],

          if (txState.txHash != null) ...<Widget>[
            AppCard(
              child: HashView(
                label: '已记录交易哈希 (txHash)',
                value: txState.txHash!,
                expandFull: true,
              ),
            ),
            const SizedBox(height: 14),
          ],

          // 动作区
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              if (txState.step == TxFlowStep.awaitingConfirmation) ...<Widget>[
                AppPrimaryButton(
                  label: adapter.isLocalDev ? '确认并通过本地临时钱包发送' : '提交外部钱包交易哈希并确认',
                  icon: AppIcons.sign(ui),
                  loading: txState.isBusy,
                  onPressed: () {
                    if (!adapter.isLocalDev) {
                      final hash = _manualTxHashController.text.trim();
                      if (!InputValidator.isValidHash32(hash)) {
                        showAppToast(
                          context,
                          ui,
                          '请输入有效的 0x 开头 64 位十六进制交易哈希。',
                          severity: AppBannerSeverity.error,
                        );
                        return;
                      }
                      ref
                          .read(transactionControllerProvider.notifier)
                          .confirmAndSend(manualExternalTxHash: hash);
                    } else {
                      ref
                          .read(transactionControllerProvider.notifier)
                          .confirmAndSend();
                    }
                  },
                ),
                AppSecondaryButton(
                  label: '取消（保留草稿）',
                  onPressed: () async {
                    await ref
                        .read(sessionControllerProvider.notifier)
                        .clearPendingOperation();
                    ref.read(transactionControllerProvider.notifier).reset();
                    if (context.mounted) context.pop();
                  },
                ),
              ],

              if (txState.step == TxFlowStep.unknownRecovery ||
                  session.pendingOperation != null &&
                      txState.step != TxFlowStep.awaitingConfirmation &&
                      txState.step != TxFlowStep.confirmed) ...<Widget>[
                AppPrimaryButton(
                  label: '查询操作状态并恢复（GET /operation）',
                  icon: AppIcons.restore(ui),
                  loading: txState.isBusy,
                  onPressed: () {
                    final manual = _manualTxHashController.text.trim();
                    ref
                        .read(transactionControllerProvider.notifier)
                        .resumePendingOperation(
                          manualTxHash: manual.isEmpty ? null : manual,
                        );
                  },
                ),
              ],

              if (txState.step == TxFlowStep.confirmed &&
                  txState.refreshFailedAfterConfirm)
                AppPrimaryButton(
                  label: '仅重试读取工作区',
                  icon: AppIcons.refresh(ui),
                  onPressed: () => ref
                      .read(transactionControllerProvider.notifier)
                      .retryWorkspaceRefreshAfterConfirm(),
                ),

              if (txState.step == TxFlowStep.confirmed ||
                  txState.step == TxFlowStep.rejected)
                AppPrimaryButton(
                  label: '返回首页',
                  onPressed: () => context.go('/home'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
