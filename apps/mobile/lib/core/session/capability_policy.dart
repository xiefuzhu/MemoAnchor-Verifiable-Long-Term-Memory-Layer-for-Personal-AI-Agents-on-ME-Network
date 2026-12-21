import '../../data/models/common_models.dart';
import '../i18n/app_locale.dart';

/// 集中推导当前服务与工作区的所有能力边界（页面与仓库层共用）。
class CapabilityPolicy {
  const CapabilityPolicy({
    required this.mode,
    required this.isMock,
    required this.isReadOnly,
    required this.requiresAuth,
    required this.isAuthenticated,
    required this.canEdit,
    required this.canRememberWithModel,
    required this.canSignSnapshots,
    required this.canUseDevSend,
    required this.canUseSandboxPass,
    required this.canUseConfiguredPass,
    required this.canUseWalletAuth,
    required this.canVerify,
    required this.canDiff,
    required this.canRollback,
    required this.canQueryDa,
    required this.canExportMarkdown,
    required this.canBackupOrImport,
    required this.isConfigInvalid,
    required String environmentLabelEn,
    String? environmentLabelZh,
    String? configErrorMessageEn,
    String? configErrorMessageZh,
  })  : _environmentLabelEn = environmentLabelEn,
        _environmentLabelZh = environmentLabelZh ?? environmentLabelEn,
        _configErrorMessageEn = configErrorMessageEn,
        _configErrorMessageZh = configErrorMessageZh ?? configErrorMessageEn;

  factory CapabilityPolicy.fromHealth(
    HealthModel health, {
    bool isAuthenticated = false,
    String? activeOwner,
  }) {
    final mode = health.mode;
    final knownMode = mode == 'mock' || mode == 'local' || mode == 'me';
    final hasValidRegistry = _isHexAddress(health.registry);
    final hasValidAgent = health.agentId.trim().isNotEmpty;

    if (!knownMode || !hasValidRegistry || !hasValidAgent || health.chainId < 0) {
      return const CapabilityPolicy(
        mode: 'invalid',
        isMock: false,
        isReadOnly: true,
        requiresAuth: false,
        isAuthenticated: false,
        canEdit: false,
        canRememberWithModel: false,
        canSignSnapshots: false,
        canUseDevSend: false,
        canUseSandboxPass: false,
        canUseConfiguredPass: false,
        canUseWalletAuth: false,
        canVerify: false,
        canDiff: false,
        canRollback: false,
        canQueryDa: false,
        canExportMarkdown: false,
        canBackupOrImport: false,
        isConfigInvalid: true,
        environmentLabelEn: 'Invalid Config',
        environmentLabelZh: '配置异常',
        configErrorMessageEn:
            'Server returned an unknown mode or missing chain/contract config. Signing and editing are disabled.',
        configErrorMessageZh: '服务返回了未知模式或缺失链/合约配置，已禁止所有签名与写入操作。',
      );
    }

    // 规则 1：mode=mock 优先级最高，即使没有 readOnly 也仅允许四个 GET。
    if (mode == 'mock') {
      final hasDemo = _isHexAddress(health.demoOwner ?? '');
      return CapabilityPolicy(
        mode: mode,
        isMock: true,
        isReadOnly: true,
        requiresAuth: false,
        isAuthenticated: false,
        canEdit: false,
        canRememberWithModel: false,
        canSignSnapshots: false,
        canUseDevSend: false,
        canUseSandboxPass: false,
        canUseConfiguredPass: false,
        canUseWalletAuth: false,
        canVerify: false,
        canDiff: false,
        canRollback: false,
        canQueryDa: false,
        canExportMarkdown: false,
        canBackupOrImport: false,
        isConfigInvalid: !hasDemo,
        environmentLabelEn: 'Sample Mode (Static Mock)',
        environmentLabelZh: '示例模式（静态 Mock）',
        configErrorMessageEn: hasDemo ? null : 'Mock server did not provide a valid demoOwner.',
        configErrorMessageZh: hasDemo ? null : 'Mock 服务未提供有效的演示地址。',
      );
    }

    final readOnly = health.readOnly == true;
    final mePass = health.mePass ?? 'off';

    // 规则 2：readOnly=true（例如 dev:me 公开样例）
    if (readOnly) {
      final hasDemo = _isHexAddress(health.demoOwner ?? '');
      return CapabilityPolicy(
        mode: mode,
        isMock: false,
        isReadOnly: true,
        requiresAuth: false,
        isAuthenticated: false,
        canEdit: false,
        canRememberWithModel: false,
        canSignSnapshots: false,
        canUseDevSend: false,
        canUseSandboxPass: false,
        canUseConfiguredPass: false,
        canUseWalletAuth: false,
        canVerify: hasDemo,
        canDiff: hasDemo,
        canRollback: false,
        canQueryDa: hasDemo && health.chainId == 400,
        canExportMarkdown: hasDemo,
        canBackupOrImport: false,
        isConfigInvalid: !hasDemo,
        environmentLabelEn:
            mode == 'me' ? 'ME Hub Public Read-Only Sample' : 'Read-Only Sample',
        environmentLabelZh: mode == 'me' ? 'ME Hub 公开只读样例' : '只读样例',
        configErrorMessageEn: hasDemo ? null : 'Read-only sample is missing demoOwner.',
        configErrorMessageZh: hasDemo ? null : '只读样例缺失 demoOwner。',
      );
    }

    // 规则 3：local 模式（带或不带 ME Pass 沙盒）
    if (mode == 'local') {
      final hasDemo = _isHexAddress(health.demoOwner ?? '');
      if (!hasDemo) {
        return const CapabilityPolicy(
          mode: 'local',
          isMock: false,
          isReadOnly: true,
          requiresAuth: false,
          isAuthenticated: false,
          canEdit: false,
          canRememberWithModel: false,
          canSignSnapshots: false,
          canUseDevSend: false,
          canUseSandboxPass: false,
          canUseConfiguredPass: false,
          canUseWalletAuth: false,
          canVerify: false,
          canDiff: false,
          canRollback: false,
          canQueryDa: false,
          canExportMarkdown: false,
          canBackupOrImport: false,
          isConfigInvalid: true,
          environmentLabelEn: 'Local Config Error',
          environmentLabelZh: '本地配置异常',
          configErrorMessageEn:
              'Local server is missing demoOwner for this session. Signing is disabled.',
          configErrorMessageZh: '本地服务缺少本轮演示地址 demoOwner，已禁止签名。',
        );
      }

      final isSandbox = mePass == 'sandbox';
      final effectiveOwner = activeOwner ?? health.demoOwner!;
      final isDemoOwner =
          effectiveOwner.toLowerCase() == health.demoOwner!.toLowerCase();
      final requiresAuth = isSandbox || !isDemoOwner;
      final hasAccess = !requiresAuth || isAuthenticated;

      return CapabilityPolicy(
        mode: mode,
        isMock: false,
        isReadOnly: false,
        requiresAuth: requiresAuth,
        isAuthenticated: isAuthenticated,
        canEdit: hasAccess,
        canRememberWithModel: hasAccess && health.recall == 'model',
        canSignSnapshots: hasAccess && isDemoOwner,
        canUseDevSend: hasAccess && isDemoOwner,
        canUseSandboxPass: isSandbox,
        canUseConfiguredPass: false,
        canUseWalletAuth: false,
        canVerify: hasAccess,
        canDiff: hasAccess,
        canRollback: hasAccess,
        canQueryDa: false,
        canExportMarkdown: hasAccess,
        canBackupOrImport: hasAccess,
        isConfigInvalid: false,
        environmentLabelEn: isSandbox
            ? (health.recall == 'model'
                ? 'Local Chain · ME Pass Sandbox · Model'
                : 'Local Chain · ME Pass Sandbox')
            : (health.recall == 'model'
                ? 'Local Chain · Model Mode'
                : 'Local Chain · Text Mode'),
        environmentLabelZh: isSandbox
            ? (health.recall == 'model'
                ? '本地临时链 · ME Pass 沙盒 · 模型'
                : '本地临时链 · ME Pass 沙盒')
            : (health.recall == 'model' ? '本地临时链 · 模型模式' : '本地临时链 · 文本模式'),
      );
    }

    // 规则 4：可写 mode=me（ME Hub 测试网持久化工作区）
    final isConfiguredPass = mePass == 'configured';
    final hasAccess = isAuthenticated;
    return CapabilityPolicy(
      mode: mode,
      isMock: false,
      isReadOnly: false,
      requiresAuth: true,
      isAuthenticated: isAuthenticated,
      canEdit: hasAccess,
      canRememberWithModel: hasAccess && health.recall == 'model',
      canSignSnapshots: hasAccess,
      canUseDevSend: false,
      canUseSandboxPass: false,
      canUseConfiguredPass: isConfiguredPass,
      canUseWalletAuth: true,
      canVerify: hasAccess,
      canDiff: hasAccess,
      canRollback: hasAccess,
      canQueryDa: hasAccess && health.chainId == 400,
      canExportMarkdown: hasAccess,
      canBackupOrImport: hasAccess,
      isConfigInvalid: false,
      environmentLabelEn:
          health.chainId == 400 ? 'ME Hub Testnet (Writable)' : 'ME Network (Writable)',
      environmentLabelZh:
          health.chainId == 400 ? 'ME Hub 测试网（可写）' : 'ME 网络（可写）',
    );
  }

  /// 是否允许在当前 head 状态下执行依赖最新链状态的操作（如快照、回滚、锚定）。
  bool canRunChainDependentAction(int? head) => !isConfigInvalid && head != null;

  final String mode;
  final bool isMock;
  final bool isReadOnly;
  final bool requiresAuth;
  final bool isAuthenticated;
  final bool canEdit;
  final bool canRememberWithModel;
  final bool canSignSnapshots;
  final bool canUseDevSend;
  final bool canUseSandboxPass;
  final bool canUseConfiguredPass;
  final bool canUseWalletAuth;
  final bool canVerify;
  final bool canDiff;
  final bool canRollback;
  final bool canQueryDa;
  final bool canExportMarkdown;
  final bool canBackupOrImport;
  final bool isConfigInvalid;
  final String _environmentLabelEn;
  final String _environmentLabelZh;
  final String? _configErrorMessageEn;
  final String? _configErrorMessageZh;

  String get environmentLabel => tr(_environmentLabelEn, _environmentLabelZh);
  String? get configErrorMessage => _configErrorMessageEn == null
      ? null
      : tr(_configErrorMessageEn, _configErrorMessageZh ?? _configErrorMessageEn);

  static bool _isHexAddress(String value) {
    return RegExp(r'^0x[0-9a-fA-F]{40}$').hasMatch(value);
  }
}
