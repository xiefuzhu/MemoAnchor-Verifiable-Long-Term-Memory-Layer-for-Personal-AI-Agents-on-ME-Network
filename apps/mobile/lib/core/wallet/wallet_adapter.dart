import '../../data/models/auth_models.dart';
import '../../data/models/operation_models.dart';
import '../../data/repositories/transaction_repository.dart';
import '../i18n/app_locale.dart';
import '../network/api_failure.dart';
import '../session/workspace_scope.dart';

/// 钱包发送结果
class WalletSendOutcome {
  const WalletSendOutcome({
    required this.txHash,
    this.isRejected = false,
  });

  final String? txHash;
  final bool isRejected;
}

/// 交易预检校验器（第 6.1 节强制核对规则）
class PreparedTxValidator {
  static String? validate({
    required PreparedModel prepared,
    required String expectedKind,
    required int expectedChainId,
    required String expectedRegistry,
    required String expectedOwner,
    String? expectedDigest,
  }) {
    if (prepared.kind != expectedKind) {
      return tr(
        'Transaction kind mismatch: expected $expectedKind, got ${prepared.kind}.',
        '交易类型不匹配：预期 $expectedKind，实际 ${prepared.kind}。',
      );
    }
    if (prepared.chainId != expectedChainId) {
      return tr(
        'Chain ID mismatch: expected $expectedChainId, got ${prepared.chainId}.',
        '链 ID 不匹配：预期 $expectedChainId，实际 ${prepared.chainId}。',
      );
    }
    if (prepared.registry.toLowerCase() != expectedRegistry.toLowerCase()) {
      return tr(
        'Registry contract address does not match the connected environment.',
        '目标合约地址与当前环境不一致。',
      );
    }
    if (prepared.tx.from.toLowerCase() != expectedOwner.toLowerCase()) {
      return tr(
        'Transaction sender tx.from does not match the active workspace owner.',
        '交易发送账户 tx.from 与当前工作区地址不一致。',
      );
    }
    if (prepared.tx.to.toLowerCase() != expectedRegistry.toLowerCase()) {
      return tr(
        'Transaction target tx.to does not match the registry contract.',
        '交易目标地址 tx.to 与当前合约地址不一致。',
      );
    }
    if (prepared.tx.value.toLowerCase() != '0x0') {
      return tr(
        'Transaction tx.value must be 0x0. Send aborted.',
        '交易附带金额 tx.value 必须为 0x0，已中止发送。',
      );
    }
    if (expectedDigest != null &&
        prepared.digest?.toLowerCase() != expectedDigest.toLowerCase()) {
      return tr(
        'Action receipt digest mismatch. Send aborted.',
        '操作回执摘要 digest 不匹配，已中止发送。',
      );
    }
    return null;
  }
}

/// 隔离真实钱包与本地模拟发送的统一适配器接口（禁止隐式切换）。
abstract class WalletAdapter {
  String get adapterName;
  bool get isLocalDev;

  Future<String> signMessage(LoginChallengeModel challenge);
  Future<WalletSendOutcome> sendTransaction({
    required WorkspaceScope scope,
    required String workspaceKey,
    required PreparedModel prepared,
  });
}

/// 仅限 mode=local 且 demoOwner 使用的本地模拟发送适配器。
class LocalDevWalletAdapter implements WalletAdapter {
  LocalDevWalletAdapter({
    required this.repository,
    required this.canUseDevSend,
  });

  final TransactionRepository repository;
  final bool canUseDevSend;

  @override
  String get adapterName => tr('Local Dev Wallet (/dev/send)', '本地临时钱包（/dev/send）');

  @override
  bool get isLocalDev => true;

  @override
  Future<String> signMessage(LoginChallengeModel challenge) async {
    throw ApiFailure(
      code: 'DEMO_ONLY',
      message: 'Local dev adapter does not sign external wallet challenges.',
      userMessage: tr(
        'Local dev sender does not sign external wallet challenges.',
        '本地模拟发送器不支持外部钱包签名。',
      ),
    );
  }

  @override
  Future<WalletSendOutcome> sendTransaction({
    required WorkspaceScope scope,
    required String workspaceKey,
    required PreparedModel prepared,
  }) async {
    if (!canUseDevSend) {
      throw ApiFailure(
        code: 'DEMO_ONLY',
        message: 'Dev send is forbidden in this environment.',
        userMessage: tr(
          'Local /dev/send is disabled in this environment.',
          '当前环境禁止调用 /dev/send 本地模拟发送。',
        ),
      );
    }
    final txHash = await repository.devSend(
      scope: scope,
      workspaceKey: workspaceKey,
      operationId: prepared.operationId,
    );
    return WalletSendOutcome(txHash: txHash);
  }
}

/// 真实钱包外部协作适配器（严格原样交接 tx，不隐式切到本地发送）。
class ExternalWalletAdapter implements WalletAdapter {
  ExternalWalletAdapter({
    this.onManualSignMessage,
    this.onManualSendTransaction,
  });

  final Future<String?> Function(LoginChallengeModel challenge)?
      onManualSignMessage;
  final Future<WalletSendOutcome> Function(PreparedModel prepared)?
      onManualSendTransaction;

  @override
  String get adapterName => tr('External Wallet (Raw Sign)', '外部钱包（原样签名）');

  @override
  bool get isLocalDev => false;

  @override
  Future<String> signMessage(LoginChallengeModel challenge) async {
    final handler = onManualSignMessage;
    if (handler == null) {
      throw ApiFailure(
        code: 'WALLET_UNAVAILABLE',
        message: 'External wallet signer not attached.',
        userMessage: tr(
          'No external wallet connected. Copy the challenge on the login screen, sign via personal_sign, and paste the signature.',
          '当前未连接外部钱包，请在登录页复制挑战并在钱包完成 personal_sign 后粘贴签名。',
        ),
      );
    }
    final sig = await handler(challenge);
    if (sig == null || sig.trim().isEmpty) {
      throw ApiFailure(
        code: 'WALLET_REJECTED',
        message: 'User cancelled wallet signature.',
        userMessage: tr('Wallet signature cancelled.', '已取消钱包签名。'),
      );
    }
    return sig.trim();
  }

  @override
  Future<WalletSendOutcome> sendTransaction({
    required WorkspaceScope scope,
    required String workspaceKey,
    required PreparedModel prepared,
  }) async {
    final handler = onManualSendTransaction;
    if (handler == null) {
      throw ApiFailure(
        code: 'WALLET_UNAVAILABLE',
        message: 'External wallet sender not attached.',
        userMessage: tr(
          'Live chain transactions must be sent verbatim by an external wallet and confirmed via txHash. Local dev send is forbidden.',
          '真实链交易需由已验收的外部钱包原样发送 tx 并填入交易哈希进行确认，禁止切换本地发送。',
        ),
      );
    }
    return handler(prepared);
  }
}
