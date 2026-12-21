import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/app_locale.dart';
import '../../core/network/api_failure.dart';
import '../../core/providers.dart';
import '../../data/models/auth_models.dart';

enum PassFlowStatus {
  idle,
  starting,
  pending,
  approved,
  cancelled,
  denied,
  expired,
  error,
}

/// 登录与授权状态（pollToken 仅驻留内存，绝不落盘或打印）
class AuthFlowState {
  const AuthFlowState({
    this.passStatus = PassFlowStatus.idle,
    this.passStart,
    this.challenge,
    this.isBusy = false,
    this.error,
    this.statusMessage,
  });

  final PassFlowStatus passStatus;
  final PassStartModel? passStart;
  final LoginChallengeModel? challenge;
  final bool isBusy;
  final ApiFailure? error;
  final String? statusMessage;

  AuthFlowState copyWith({
    PassFlowStatus? passStatus,
    PassStartModel? passStart,
    bool clearPassStart = false,
    LoginChallengeModel? challenge,
    bool clearChallenge = false,
    bool? isBusy,
    ApiFailure? error,
    bool clearError = false,
    String? statusMessage,
    bool clearMessage = false,
  }) {
    return AuthFlowState(
      passStatus: passStatus ?? this.passStatus,
      passStart: clearPassStart ? null : (passStart ?? this.passStart),
      challenge: clearChallenge ? null : (challenge ?? this.challenge),
      isBusy: isBusy ?? this.isBusy,
      error: clearError ? null : (error ?? this.error),
      statusMessage:
          clearMessage ? null : (statusMessage ?? this.statusMessage),
    );
  }
}

/// 认证状态机：
/// - ME Pass 2 秒串行轮询，离开/取消/过期/领取后立即停止；
/// - approved 只领取一次 login；
/// - 钱包挑战严格核对地址、链、合约与 65 字节签名。
class AuthController extends Notifier<AuthFlowState> {
  Timer? _pollTimer;
  bool _pollingInFlight = false;
  bool _consumed = false;
  int _flowGeneration = 0;

  @override
  AuthFlowState build() {
    ref.onDispose(stopPolling);
    // 工作区切换或断开时自动终止轮询
    ref.listen(
      sessionControllerProvider.select((s) => (s.workspaceEpoch, s.isAuthenticated)),
      (prev, next) {
        if (prev?.$1 != next.$1) {
          // 若本次 epoch 变化是由刚完成的授权登录触发，则保留 approved 状态；否则重置授权流。
          if (!(_consumed && next.$2)) {
            reset();
          }
        }
      },
    );
    return const AuthFlowState();
  }

  void stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _pollingInFlight = false;
  }

  void reset() {
    _flowGeneration++;
    stopPolling();
    _consumed = false;
    state = const AuthFlowState();
  }

  Future<void> startMePass({
    required String owner,
    required String agentId,
    Duration pollInterval = const Duration(seconds: 2),
  }) async {
    if (state.isBusy) return;
    _flowGeneration++;
    final gen = _flowGeneration;
    stopPolling();
    _consumed = false;

    state = state.copyWith(
      passStatus: PassFlowStatus.starting,
      isBusy: true,
      clearError: true,
      clearPassStart: true,
      statusMessage: tr('Requesting one-time auth code from backend…', '正在向后端申请一次性授权码…'),
    );

    try {
      final repo = ref.read(authRepositoryProvider);
      final start = await repo.startMePass(owner: owner, agentId: agentId);
      if (gen != _flowGeneration) return;

      state = state.copyWith(
        passStatus: PassFlowStatus.pending,
        passStart: start,
        isBusy: false,
        statusMessage: tr(
          'Auth code issued. Waiting for approval (polling every 2s)…',
          '已生成授权码，等待确认授权（每 2 秒自动检查状态）…',
        ),
      );
      _scheduleNextPoll(gen, pollInterval);
    } on ApiFailure catch (e) {
      if (gen != _flowGeneration) return;
      state = state.copyWith(
        passStatus: PassFlowStatus.error,
        isBusy: false,
        error: e,
        clearMessage: true,
      );
    }
  }

  /// 沙盒专用：发送模拟用户决定（approve / cancel / mismatch），随即立即轮询一次。
  Future<void> submitSandboxDecision(String decision) async {
    final start = state.passStart;
    if (start == null || state.isBusy) return;
    final gen = _flowGeneration;

    state = state.copyWith(
      isBusy: true,
      clearError: true,
      statusMessage: tr('Submitting sandbox decision: $decision…', '正在提交沙盒决定：$decision…'),
    );

    try {
      final repo = ref.read(authRepositoryProvider);
      await repo.devMePassDecision(authCode: start.authCode, decision: decision);
      if (gen != _flowGeneration) return;
      state = state.copyWith(isBusy: false);
      await pollOnce();
    } on ApiFailure catch (e) {
      if (gen != _flowGeneration) return;
      state = state.copyWith(
        passStatus: PassFlowStatus.error,
        isBusy: false,
        error: e,
      );
    }
  }

  /// 单次串行轮询（回到前台或定时器触发）。
  Future<void> pollOnce({
    Duration pollInterval = const Duration(seconds: 2),
  }) async {
    final start = state.passStart;
    if (start == null || _pollingInFlight || _consumed) return;
    final gen = _flowGeneration;

    final exp = start.expiresAtDateTime;
    if (exp != null && !exp.isAfter(DateTime.now().toUtc())) {
      stopPolling();
      state = state.copyWith(
        passStatus: PassFlowStatus.expired,
        statusMessage: tr('Authorization code expired. Please request a new one.', '授权码已过期，请重新申请。'),
      );
      return;
    }

    _pollingInFlight = true;
    try {
      final repo = ref.read(authRepositoryProvider);
      final result = await repo.pollMePass(
        authCode: start.authCode,
        pollToken: start.pollToken,
      );
      if (gen != _flowGeneration) return;

      switch (result) {
        case PassPollApproved(:final login):
          _consumed = true;
          stopPolling();
          state = state.copyWith(
            passStatus: PassFlowStatus.approved,
            statusMessage: tr('Authorization approved. Entering workspace…', '授权成功，正在进入工作区。'),
            clearError: true,
          );
          await ref.read(sessionControllerProvider.notifier).applyLogin(login);
        case PassPollState(:final status):
          if (status == 'pending') {
            state = state.copyWith(
              passStatus: PassFlowStatus.pending,
              statusMessage: tr('Waiting for authorization approval…', '等待授权确认中…'),
            );
            _scheduleNextPoll(gen, pollInterval);
          } else if (status == 'cancelled') {
            stopPolling();
            state = state.copyWith(
              passStatus: PassFlowStatus.cancelled,
              statusMessage: tr('Authorization cancelled by user. No session created.', '用户已取消本次授权，未建立会话。'),
            );
          } else if (status == 'denied') {
            stopPolling();
            state = state.copyWith(
              passStatus: PassFlowStatus.denied,
              statusMessage: tr(
                'Authorized address does not match target workspace. Verify wallet and retry.',
                '授权地址与目标工作区不匹配，请核对钱包地址后重试。',
              ),
            );
          } else {
            stopPolling();
            state = state.copyWith(
              passStatus: PassFlowStatus.expired,
              statusMessage: tr('Authorization code expired. Please restart login.', '授权码已过期，请重新发起授权。'),
            );
          }
      }
    } on ApiFailure catch (e) {
      if (gen != _flowGeneration) return;
      stopPolling();
      state = state.copyWith(
        passStatus: PassFlowStatus.error,
        error: e,
      );
    } finally {
      _pollingInFlight = false;
    }
  }

  void _scheduleNextPoll(int gen, Duration interval) {
    _pollTimer?.cancel();
    _pollTimer = Timer(interval, () {
      if (gen == _flowGeneration && state.passStatus == PassFlowStatus.pending) {
        pollOnce(pollInterval: interval);
      }
    });
  }

  /// 钱包挑战第 1 步：获取一次性挑战原文。
  Future<void> requestWalletChallenge({
    required String owner,
    required String agentId,
  }) async {
    if (state.isBusy) return;
    state = state.copyWith(
      isBusy: true,
      clearError: true,
      clearChallenge: true,
      statusMessage: tr('Generating wallet login challenge…', '正在生成钱包登录挑战…'),
    );
    try {
      final repo = ref.read(authRepositoryProvider);
      final challenge = await repo.requestWalletChallenge(
        owner: owner,
        agentId: agentId,
      );
      state = state.copyWith(
        challenge: challenge,
        isBusy: false,
        statusMessage: tr(
          'Verify chain ID, contract, and address, then sign with personal_sign in your wallet.',
          '请核对链 ID、合约与地址后，在钱包完成 personal_sign 签名。',
        ),
      );
    } on ApiFailure catch (e) {
      state = state.copyWith(isBusy: false, error: e, clearMessage: true);
    }
  }

  /// 钱包挑战第 2 步：提交 65 字节签名完成登录。
  Future<bool> submitWalletSignature(String signature) async {
    final challenge = state.challenge;
    if (challenge == null || state.isBusy) return false;
    state = state.copyWith(
      isBusy: true,
      clearError: true,
      statusMessage: tr('Verifying wallet signature…', '正在核验钱包签名…'),
    );
    try {
      final repo = ref.read(authRepositoryProvider);
      final login = await repo.verifyWalletSignature(
        owner: challenge.owner,
        agentId: challenge.agentId,
        nonce: challenge.nonce,
        signature: signature,
      );
      await ref.read(sessionControllerProvider.notifier).applyLogin(login);
      state = state.copyWith(
        isBusy: false,
        clearChallenge: true,
        statusMessage: tr('Wallet signature verified.', '钱包签名验证通过。'),
      );
      return true;
    } on ApiFailure catch (e) {
      state = state.copyWith(isBusy: false, error: e, clearMessage: true);
      return false;
    }
  }
}

final authControllerProvider =
    NotifierProvider<AuthController, AuthFlowState>(AuthController.new);
