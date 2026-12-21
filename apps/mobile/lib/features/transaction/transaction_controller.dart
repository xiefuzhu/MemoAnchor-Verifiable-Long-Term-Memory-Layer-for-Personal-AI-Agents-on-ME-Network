import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/app_locale.dart';
import '../../core/network/api_failure.dart';
import '../../core/providers.dart';
import '../../core/session/workspace_scope.dart';
import '../../core/wallet/wallet_adapter.dart';
import '../../data/models/operation_models.dart';
import '../memory/memory_controller.dart';

enum TxFlowStep {
  idle,
  preparing,
  awaitingConfirmation,
  sending,
  confirming,
  confirmed,
  rejected,
  unknownRecovery,
  failed,
}

class TransactionFlowState {
  const TransactionFlowState({
    this.step = TxFlowStep.idle,
    this.kind = 'snapshot',
    this.actionId,
    this.expectedDigest,
    this.prepared,
    this.txHash,
    this.confirmation,
    this.statusMessage,
    this.error,
    this.refreshFailedAfterConfirm = false,
  });

  final TxFlowStep step;
  final String kind; // snapshot | action
  final String? actionId;
  final String? expectedDigest;
  final PreparedModel? prepared;
  final String? txHash;
  final ConfirmationModel? confirmation;
  final String? statusMessage;
  final ApiFailure? error;
  final bool refreshFailedAfterConfirm;

  bool get isBusy =>
      step == TxFlowStep.preparing ||
      step == TxFlowStep.sending ||
      step == TxFlowStep.confirming;

  TransactionFlowState copyWith({
    TxFlowStep? step,
    String? kind,
    String? actionId,
    bool clearActionId = false,
    String? expectedDigest,
    bool clearExpectedDigest = false,
    PreparedModel? prepared,
    bool clearPrepared = false,
    String? txHash,
    bool clearTxHash = false,
    ConfirmationModel? confirmation,
    bool clearConfirmation = false,
    String? statusMessage,
    bool clearMessage = false,
    ApiFailure? error,
    bool clearError = false,
    bool? refreshFailedAfterConfirm,
  }) {
    return TransactionFlowState(
      step: step ?? this.step,
      kind: kind ?? this.kind,
      actionId: clearActionId ? null : (actionId ?? this.actionId),
      expectedDigest:
          clearExpectedDigest ? null : (expectedDigest ?? this.expectedDigest),
      prepared: clearPrepared ? null : (prepared ?? this.prepared),
      txHash: clearTxHash ? null : (txHash ?? this.txHash),
      confirmation:
          clearConfirmation ? null : (confirmation ?? this.confirmation),
      statusMessage:
          clearMessage ? null : (statusMessage ?? this.statusMessage),
      error: clearError ? null : (error ?? this.error),
      refreshFailedAfterConfirm:
          refreshFailedAfterConfirm ?? this.refreshFailedAfterConfirm,
    );
  }
}

/// 共用快照与操作回执交易状态机：
/// - 同一操作防重入；
/// - 准备后严格校验 kind/chainId/registry/version/root/digest/tx.from/tx.to/tx.value==0x0；
/// - 发送前持久化 phase=sending，拿到 txHash 后先持久化再 /confirm；
/// - pending 串行退避重查，离开页面停止前台等待并保留恢复记录；
/// - 断线恢复先查 GET /operation，已发起无哈希严禁自动重发。
class TransactionController extends Notifier<TransactionFlowState> {
  bool _sendInProgress = false;
  bool _cancelWaiting = false;

  @override
  TransactionFlowState build() {
    ref.onDispose(() {
      _cancelWaiting = true;
    });
    ref.listen(
      sessionControllerProvider.select((s) => s.workspaceEpoch),
      (prev, next) {
        if (prev != next) {
          _cancelWaiting = true;
          _sendInProgress = false;
          state = const TransactionFlowState();
        }
      },
    );
    return const TransactionFlowState();
  }

  /// 停止前台轮询等待（但保留本地恢复记录，可稍后继续确认）。
  void stopForegroundWaiting() {
    _cancelWaiting = true;
  }

  void reset() {
    _cancelWaiting = true;
    _sendInProgress = false;
    state = const TransactionFlowState();
  }

  /// 准备快照交易（POST /snapshots）
  Future<void> prepareSnapshot() async {
    await _prepare(kind: 'snapshot');
  }

  /// 准备操作回执锚定交易（POST /actions/anchor）
  Future<void> prepareActionAnchor({
    required String actionId,
    required String expectedDigest,
  }) async {
    await _prepare(
      kind: 'action',
      actionId: actionId,
      expectedDigest: expectedDigest,
    );
  }

  Future<void> _prepare({
    required String kind,
    String? actionId,
    String? expectedDigest,
  }) async {
    if (_sendInProgress || state.isBusy) return;
    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    final health = session.health;
    final policy = session.policy;
    if (scope == null || key == null || health == null || policy == null) return;

    if (!policy.canSignSnapshots || policy.isConfigInvalid) {
      state = TransactionFlowState(
        step: TxFlowStep.failed,
        kind: kind,
        error: ApiFailure(
          code: 'READ_ONLY',
          message: 'Signing is disabled.',
          userMessage: tr('Signing transactions is disabled in this environment.', '当前环境不允许签名发送交易。'),
        ),
      );
      return;
    }

    _cancelWaiting = false;
    state = TransactionFlowState(
      step: TxFlowStep.preparing,
      kind: kind,
      actionId: actionId,
      expectedDigest: expectedDigest,
      statusMessage: kind == 'snapshot'
          ? tr('Preparing snapshot transaction…', '正在准备快照交易…')
          : tr('Preparing action receipt transaction…', '正在准备回执锚定交易…'),
    );

    try {
      final repo = ref.read(transactionRepositoryProvider);
      final prepared = kind == 'snapshot'
          ? await repo.prepareSnapshot(scope: scope, workspaceKey: key)
          : await repo.prepareActionAnchor(
              scope: scope,
              workspaceKey: key,
              actionId: actionId!,
            );

      final validationError = PreparedTxValidator.validate(
        prepared: prepared,
        expectedKind: kind,
        expectedChainId: health.chainId,
        expectedRegistry: health.registry,
        expectedOwner: scope.owner,
        expectedDigest: expectedDigest,
      );

      if (validationError != null) {
        state = state.copyWith(
          step: TxFlowStep.failed,
          error: ApiFailure(
            code: 'PROOF_MISMATCH',
            message: validationError,
            userMessage: validationError,
            nextStep: tr('Send aborted. Check workspace and backend contract config.', '已中止发送，请核对当前工作区和后端合约配置。'),
          ),
        );
        return;
      }

      // 持久化已准备的待确认记录
      await ref.read(sessionControllerProvider.notifier).savePendingOperation(
            PendingOperationRecord(
              workspaceKey: key,
              kind: kind,
              operationId: prepared.operationId,
              version: prepared.version,
              root: prepared.root,
              digest: prepared.digest,
              actionId: actionId,
              phase: PendingTxPhase.prepared,
              updatedAt: DateTime.now().toUtc().toIso8601String(),
            ),
          );

      state = state.copyWith(
        step: TxFlowStep.awaitingConfirmation,
        prepared: prepared,
        statusMessage: tr('Review the transaction parameters below before confirming.', '请核对以下交易参数后确认发送。'),
        clearError: true,
      );
    } on ApiFailure catch (e) {
      state = state.copyWith(step: TxFlowStep.failed, error: e);
    }
  }

  /// 确认并发送交易（同一操作严格禁止重复发送）。
  Future<void> confirmAndSend({String? manualExternalTxHash}) async {
    final prepared = state.prepared;
    if (prepared == null || _sendInProgress) return;

    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    final health = session.health;
    if (scope == null || key == null || health == null) return;

    // 再次预检，防止状态篡改
    final validationError = PreparedTxValidator.validate(
      prepared: prepared,
      expectedKind: state.kind,
      expectedChainId: health.chainId,
      expectedRegistry: health.registry,
      expectedOwner: scope.owner,
      expectedDigest: state.expectedDigest,
    );
    if (validationError != null) {
      state = state.copyWith(
        step: TxFlowStep.failed,
        error: ApiFailure(
          code: 'PROOF_MISMATCH',
          message: validationError,
          userMessage: validationError,
        ),
      );
      return;
    }

    _sendInProgress = true;
    _cancelWaiting = false;

    try {
      // 发送前先持久化 phase=sending
      final baseRecord = PendingOperationRecord(
        workspaceKey: key,
        kind: state.kind,
        operationId: prepared.operationId,
        version: prepared.version,
        root: prepared.root,
        digest: prepared.digest,
        actionId: state.actionId,
        phase: PendingTxPhase.sending,
        updatedAt: DateTime.now().toUtc().toIso8601String(),
      );
      await ref
          .read(sessionControllerProvider.notifier)
          .savePendingOperation(baseRecord);

      state = state.copyWith(
        step: TxFlowStep.sending,
        statusMessage: tr('Submitting transaction…', '正在提交交易…'),
        clearError: true,
      );

      String? txHash;
      if (manualExternalTxHash != null && manualExternalTxHash.trim().isNotEmpty) {
        txHash = manualExternalTxHash.trim();
      } else {
        final adapter = ref.read(walletAdapterProvider);
        final outcome = await adapter.sendTransaction(
          scope: scope,
          workspaceKey: key,
          prepared: prepared,
        );
        if (outcome.isRejected || outcome.txHash == null || outcome.txHash!.isEmpty) {
          // 拒签：清除本地恢复记录并保留草稿
          await ref.read(sessionControllerProvider.notifier).clearPendingOperation(key);
          state = state.copyWith(
            step: TxFlowStep.rejected,
            statusMessage: tr('Transaction cancelled or rejected. Draft preserved.', '已取消或拒签交易，原草稿已完整保留。'),
          );
          return;
        }
        txHash = outcome.txHash;
      }

      // 拿到 txHash 后先持久化再请求 /confirm
      await ref.read(sessionControllerProvider.notifier).savePendingOperation(
            baseRecord.copyWith(
              phase: PendingTxPhase.confirming,
              txHash: txHash,
              updatedAt: DateTime.now().toUtc().toIso8601String(),
            ),
          );

      state = state.copyWith(
        step: TxFlowStep.confirming,
        txHash: txHash,
        statusMessage: tr('Transaction submitted. Waiting for on-chain confirmation…', '交易已提交，正在确认上链回执…'),
      );

      await _confirmWithBackoff(
        scope: scope,
        workspaceKey: key,
        operationId: prepared.operationId,
        txHash: txHash!,
      );
    } on ApiFailure catch (e) {
      if (e.code == 'WALLET_REJECTED') {
        await ref.read(sessionControllerProvider.notifier).clearPendingOperation(key);
        state = state.copyWith(
          step: TxFlowStep.rejected,
          statusMessage: tr('Transaction cancelled or rejected. Draft preserved.', '已取消或拒签交易，原草稿已保留。'),
        );
      } else {
        // 发送响应丢失或超时：保留 sending 记录，严禁自动重发，引导通过 /operation 恢复。
        state = state.copyWith(
          step: TxFlowStep.unknownRecovery,
          error: e,
          statusMessage: tr(
            'Send result unknown. Auto-resend is disabled; click "Check Operation Status" to recover.',
            '发送阶段未收到明确结果，已禁止自动重发，请点击“查询操作状态”进行恢复。',
          ),
        );
      }
    } finally {
      _sendInProgress = false;
    }
  }

  /// 断线或重启恢复（先查 GET /operation，严格遵守第 6.1.4 节规则）。
  Future<void> resumePendingOperation({String? manualTxHash}) async {
    if (_sendInProgress) return;
    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    final pending = session.pendingOperation;
    if (scope == null || key == null || pending == null) return;

    _sendInProgress = true;
    _cancelWaiting = false;

    state = TransactionFlowState(
      step: TxFlowStep.confirming,
      kind: pending.kind,
      actionId: pending.actionId,
      expectedDigest: pending.digest,
      txHash: pending.txHash,
      statusMessage: tr('Querying server operation status (GET /operation)…', '正在向服务端查询操作状态（GET /operation）…'),
    );

    try {
      final repo = ref.read(transactionRepositoryProvider);
      final result = await repo.getOperation(
        scope: scope,
        workspaceKey: key,
        operationId: pending.operationId,
      );

      switch (result) {
        case OperationConfirmation(:final confirmation):
          // 检查与本地已保存哈希是否冲突
          if (pending.txHash != null &&
              pending.txHash!.isNotEmpty &&
              pending.txHash!.toLowerCase() != confirmation.txHash.toLowerCase()) {
            state = state.copyWith(
              step: TxFlowStep.failed,
              error: ApiFailure(
                code: 'TX_MISMATCH',
                message: 'Stored txHash conflicts with server operation confirmation.',
                userMessage: tr(
                  'Stored txHash conflicts with server record. Recovery halted; verify transaction history.',
                  '本地保存的交易哈希与服务端记录冲突，已停止恢复，请核对交易记录。',
                ),
              ),
            );
            return;
          }

          if (confirmation.isConfirmed) {
            await _finishConfirmed(key, confirmation);
          } else {
            await ref.read(sessionControllerProvider.notifier).savePendingOperation(
                  pending.copyWith(
                    phase: PendingTxPhase.confirming,
                    txHash: confirmation.txHash,
                    updatedAt: DateTime.now().toUtc().toIso8601String(),
                  ),
                );
            state = state.copyWith(
              txHash: confirmation.txHash,
              statusMessage: tr('Transaction pending. Continuing confirmation with original txHash…', '交易待确认，正在使用原交易哈希继续确认…'),
            );
            await _confirmWithBackoff(
              scope: scope,
              workspaceKey: key,
              operationId: pending.operationId,
              txHash: confirmation.txHash,
            );
          }

        case OperationPrepared(:final prepared):
          final effectiveHash = (manualTxHash != null && manualTxHash.trim().isNotEmpty)
              ? manualTxHash.trim()
              : pending.txHash;

          if (effectiveHash != null && effectiveHash.isNotEmpty) {
            // 已有原哈希，直接补确认
            await ref.read(sessionControllerProvider.notifier).savePendingOperation(
                  pending.copyWith(
                    phase: PendingTxPhase.confirming,
                    txHash: effectiveHash,
                    updatedAt: DateTime.now().toUtc().toIso8601String(),
                  ),
                );
            state = state.copyWith(
              prepared: prepared,
              txHash: effectiveHash,
              statusMessage: tr('Confirming with saved original txHash…', '使用已保存的原交易哈希补交确认…'),
            );
            await _confirmWithBackoff(
              scope: scope,
              workspaceKey: key,
              operationId: pending.operationId,
              txHash: effectiveHash,
            );
            return;
          }

          if (pending.phase == PendingTxPhase.prepared) {
            // 明确尚未发起发送，回到用户确认页
            state = state.copyWith(
              step: TxFlowStep.awaitingConfirmation,
              prepared: prepared,
              statusMessage: tr('Operation has not been sent yet. Review and confirm.', '该操作尚未发起发送，请核对参数后确认。'),
              clearError: true,
            );
            return;
          }

          // 已发起或阶段未知且无哈希：严禁自动重发！
          await ref.read(sessionControllerProvider.notifier).savePendingOperation(
                pending.copyWith(
                  phase: PendingTxPhase.unknownResult,
                  updatedAt: DateTime.now().toUtc().toIso8601String(),
                ),
              );
          state = state.copyWith(
            step: TxFlowStep.unknownRecovery,
            prepared: prepared,
            statusMessage: tr(
              'Send was initiated without a recorded txHash. Auto-resend is disabled. For external wallets, paste the original txHash from wallet history; for local dev, check operation status again.',
              '该操作曾发起发送但未记录交易哈希，已禁止自动重发。若使用外部钱包，请从钱包历史复制原 txHash 填入补确认；若使用本地模拟发送，请稍后重查操作状态。',
            ),
          );
      }
    } on ApiFailure catch (e) {
      state = state.copyWith(step: TxFlowStep.failed, error: e);
    } finally {
      _sendInProgress = false;
    }
  }

  /// 确认后仅重试读取工作区（绝不重发交易）。
  Future<void> retryWorkspaceRefreshAfterConfirm() async {
    try {
      await ref.read(memoryControllerProvider.notifier).loadWorkspace();
      state = state.copyWith(
        refreshFailedAfterConfirm: false,
        statusMessage: tr('Transaction confirmed. Workspace synced to latest state.', '交易已确认，工作区已同步至最新状态。'),
      );
    } catch (_) {
      state = state.copyWith(
        refreshFailedAfterConfirm: true,
        statusMessage: tr('Transaction confirmed, but workspace refresh failed. Click "Retry Refresh Only".', '交易已确认，但刷新工作区失败，请点击“仅重试读取”。'),
      );
    }
  }

  Future<void> _confirmWithBackoff({
    required WorkspaceScope scope,
    required String workspaceKey,
    required String operationId,
    required String txHash,
  }) async {
    final repo = ref.read(transactionRepositoryProvider);
    const delays = <Duration>[
      Duration(milliseconds: 800),
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 6),
    ];

    for (var attempt = 0; attempt < 6; attempt++) {
      if (_cancelWaiting) {
        state = state.copyWith(
          statusMessage: tr('Foreground wait stopped. Recovery record saved; resume anytime.', '已停止前台等待，交易恢复记录已保留，可随时返回继续确认。'),
        );
        return;
      }

      final confirmation = await repo.confirm(
        scope: scope,
        workspaceKey: workspaceKey,
        operationId: operationId,
        txHash: txHash,
      );

      if (confirmation.isConfirmed) {
        await _finishConfirmed(workspaceKey, confirmation);
        return;
      }

      state = state.copyWith(
        step: TxFlowStep.confirming,
        confirmation: confirmation,
        statusMessage: tr(
          'Waiting for block confirmation (attempt ${attempt + 1})…',
          '交易正在等待出块确认（第 ${attempt + 1} 次查询）…',
        ),
      );

      final wait = delays[attempt < delays.length ? attempt : delays.length - 1];
      await Future<void>.delayed(wait);
    }

    state = state.copyWith(
      step: TxFlowStep.unknownRecovery,
      statusMessage: tr(
        'Transaction is still pending on-chain. Recovery record saved; check operation status again shortly.',
        '交易仍在等待链上确认，已保留恢复记录，请稍后点击“查询操作状态”继续确认。',
      ),
    );
  }

  Future<void> _finishConfirmed(
    String workspaceKey,
    ConfirmationModel confirmation,
  ) async {
    await ref
        .read(sessionControllerProvider.notifier)
        .clearPendingOperation(workspaceKey);

    var refreshFailed = false;
    try {
      await ref.read(memoryControllerProvider.notifier).loadWorkspace();
    } catch (_) {
      refreshFailed = true;
    }

    state = state.copyWith(
      step: TxFlowStep.confirmed,
      txHash: confirmation.txHash,
      confirmation: confirmation,
      refreshFailedAfterConfirm: refreshFailed,
      statusMessage: refreshFailed
          ? tr(
              'Transaction confirmed on-chain, but workspace refresh failed. Click "Retry Refresh Only" (do not re-sign).',
              '交易已确认上链，但刷新工作区失败，请点击“仅重试读取”（勿重复签名）。',
            )
          : tr(
              'Transaction confirmed on-chain. Workspace synced to latest snapshot.',
              '交易已确认上链，工作区已同步至最新快照。',
            ),
      clearError: true,
    );
  }
}

final transactionControllerProvider =
    NotifierProvider<TransactionController, TransactionFlowState>(
  TransactionController.new,
);
