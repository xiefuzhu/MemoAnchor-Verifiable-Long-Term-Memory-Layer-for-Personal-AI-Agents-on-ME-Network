import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/ui_family.dart';
import '../../core/i18n/app_locale.dart';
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
    final l = ref.watch(appLocaleProvider);
    final session = ref.watch(sessionControllerProvider);
    final txState = ref.watch(transactionControllerProvider);
    final policy = session.policy;
    final adapter = ref.watch(walletAdapterProvider);
    final prepared = txState.prepared;

    return AppPageScaffold(
      title: txState.kind == 'snapshot'
          ? l.tr('Confirm Snapshot Transaction', '确认快照交易')
          : l.tr('Confirm Receipt Anchor Transaction', '确认回执存证交易'),
      subtitle: l.tr('Sender: ${adapter.adapterName}', '发送器：${adapter.adapterName}'),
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
                TxFlowStep.confirmed => l.tr('Transaction Confirmed On-Chain', '交易已确认上链'),
                TxFlowStep.rejected => l.tr('Send Cancelled', '已取消发送'),
                TxFlowStep.unknownRecovery => l.tr('Check & Recover Required', '需要核对与恢复'),
                TxFlowStep.failed => l.tr('Transaction Failed', '交易未完成'),
                _ => l.tr('Transaction Status', '交易进度'),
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
            AppProgress(label: l.tr('Preparing and validating transaction…', '正在准备交易并核对参数…')),

          if (prepared != null) ...<Widget>[
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    l.tr(
                      'Transaction Summary (Workspace, Contract & 0x0 Value Verified)',
                      '交易确认摘要（已通过工作区、合约与 0x0 金额预检）',
                    ),
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  Text(l.tr('Environment: ${policy?.environmentLabel ?? ''}', '环境：${policy?.environmentLabel ?? ''}')),
                  Text(
                    l.tr(
                      'Action: ${prepared.kind == 'snapshot' ? 'Memory Snapshot (append)' : 'Action Receipt (approve)'} · Target Version: v${prepared.version}',
                      '操作类型：${prepared.kind == 'snapshot' ? '记忆快照 (append)' : '操作回执 (approve)'} · 目标版本：v${prepared.version}',
                    ),
                  ),
                  Text(
                    l.tr(
                      'Chain ID: ${prepared.chainId} · Value: ${prepared.tx.value}',
                      '链 ID：${prepared.chainId} · 附带金额：${prepared.tx.value}',
                    ),
                  ),
                  const AppDivider(height: 16),
                  HashView(label: l.tr('Sender (from)', '发送账户 (from)'), value: prepared.tx.from),
                  HashView(label: l.tr('Contract (to)', '目标合约 (to)'), value: prepared.tx.to),
                  HashView(label: l.tr('Operation ID', '操作 ID'), value: prepared.operationId),
                  HashView(label: l.tr('Memory Root', '记忆根 (root)'), value: prepared.root),
                  if (prepared.digest != null)
                    HashView(label: l.tr('Receipt Digest', '回执摘要 (digest)'), value: prepared.digest!),
                  if (!adapter.isLocalDev) ...<Widget>[
                    const AppDivider(height: 16),
                    Text(
                      l.tr(
                        'External Wallet Raw tx Payload (do not alter data):',
                        '外部钱包原样 tx 载荷（禁止重写 data）：',
                      ),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    AppSecondaryButton(
                      label: l.tr('Copy Raw tx JSON', '复制原样 tx JSON'),
                      icon: AppIcons.copy(ui),
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(
                            text: const JsonEncoder.withIndent('  ')
                                .convert(prepared.tx.rawJson),
                          ),
                        );
                        if (context.mounted) {
                          showAppToast(context, ui, l.tr('Copied raw tx JSON', '已复制原样 tx JSON'));
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    AppTextField(
                      controller: _manualTxHashController,
                      label: l.tr('Paste txHash (0x…64 hex) after wallet broadcast to confirm', '钱包广播后填入交易哈希 (0x…64位十六进制) 进行确认'),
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
                label: l.tr('Recorded txHash', '已记录交易哈希 (txHash)'),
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
                  label: adapter.isLocalDev
                      ? l.tr('Confirm & Send via Local Dev Wallet', '确认并通过本地临时钱包发送')
                      : l.tr('Submit External txHash & Confirm', '提交外部钱包交易哈希并确认'),
                  icon: AppIcons.sign(ui),
                  loading: txState.isBusy,
                  onPressed: () {
                    if (!adapter.isLocalDev) {
                      final hash = _manualTxHashController.text.trim();
                      if (!InputValidator.isValidHash32(hash)) {
                        showAppToast(
                          context,
                          ui,
                          l.tr(
                            'Please enter a valid 0x-prefixed 64-hex transaction hash.',
                            '请输入有效的 0x 开头 64 位十六进制交易哈希。',
                          ),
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
                  label: l.tr('Cancel (Keep Draft)', '取消（保留草稿）'),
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
                  label: l.tr('Check Operation Status & Recover (GET /operation)', '查询操作状态并恢复（GET /operation）'),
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
                  label: l.tr('Retry Workspace Refresh Only', '仅重试读取工作区'),
                  icon: AppIcons.refresh(ui),
                  onPressed: () => ref
                      .read(transactionControllerProvider.notifier)
                      .retryWorkspaceRefreshAfterConfirm(),
                ),

              if (txState.step == TxFlowStep.confirmed ||
                  txState.step == TxFlowStep.rejected)
                AppPrimaryButton(
                  label: l.tr('Back to Home', '返回首页'),
                  onPressed: () => context.go('/home'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
