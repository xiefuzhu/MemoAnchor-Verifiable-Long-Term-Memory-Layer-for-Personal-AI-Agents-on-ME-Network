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
import '../memory/memory_controller.dart';
import 'auth_controller.dart';

/// `/login` 授权登录页（ME Pass 沙盒/平台 + 钱包 personal_sign 挑战）
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage>
    with WidgetsBindingObserver {
  final TextEditingController _ownerController = TextEditingController();
  final TextEditingController _agentController =
      TextEditingController(text: 'personal');
  final TextEditingController _signatureController = TextEditingController();
  String? _formError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final session = ref.read(sessionControllerProvider);
    _ownerController.text =
        session.scope?.owner ?? session.health?.demoOwner ?? '';
    _agentController.text =
        session.scope?.agentId ?? session.health?.agentId ?? 'personal';
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // 回到前台时先检查过期时间并拉一次状态
      final flow = ref.read(authControllerProvider);
      if (flow.passStatus == PassFlowStatus.pending) {
        ref.read(authControllerProvider.notifier).pollOnce();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ref.read(authControllerProvider.notifier).stopPolling();
    _ownerController.dispose();
    _agentController.dispose();
    _signatureController.dispose();
    super.dispose();
  }

  bool _validateInputs() {
    final owner = _ownerController.text.trim();
    if (!InputValidator.isValidWalletAddress(owner)) {
      setState(
        () => _formError = tr(
          'Enter a valid 0x... EVM address or me1... ME address.',
          '请输入合法的 0x... EVM 地址或 me1... ME 地址。',
        ),
      );
      return false;
    }
    final agentErr = InputValidator.validateAgentId(_agentController.text);
    if (agentErr != null) {
      setState(() => _formError = agentErr);
      return false;
    }
    setState(() => _formError = null);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(uiFamilyProvider);
    final l = ref.watch(appLocaleProvider);
    final session = ref.watch(sessionControllerProvider);
    final flow = ref.watch(authControllerProvider);
    final policy = session.policy;
    final health = session.health;

    ref.listen(
      sessionControllerProvider.select((s) => s.isWorkspaceReady),
      (prev, next) {
        if (next && mounted) {
          ref.read(memoryControllerProvider.notifier).loadWorkspace();
          context.go('/home');
        }
      },
    );

    if (policy == null || health == null) {
      return AppPageScaffold(
        title: l.tr('Sign In', '登录授权'),
        body: AppBanner(
          title: l.tr('Not connected to a server', '尚未连接到服务'),
          content: l.tr('Please choose a backend server on the connection page first.', '请先在连接页选择后端服务。'),
          severity: AppBannerSeverity.warning,
          action: AppPrimaryButton(
            label: l.tr('Go to Connect', '前往连接'),
            onPressed: () => context.go('/connect'),
          ),
        ),
      );
    }

    return AppPageScaffold(
      title: l.tr('Workspace Authorization', '工作区授权登录'),
      subtitle: l.tr(
        '${policy.environmentLabel} · Private notes remain hidden until authorized',
        '${policy.environmentLabel} · 授权完成前不会展示任何私人笔记',
      ),
      actions: <Widget>[
        AppSecondaryButton(
          label: l.tr('Switch Server', '切换服务'),
          icon: AppIcons.connect(ui),
          onPressed: () {
            ref.read(authControllerProvider.notifier).stopPolling();
            context.go('/connect');
          },
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l.tr('Target Workspace', '目标工作区'),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                AppTextField(
                  controller: _ownerController,
                  label: l.tr('Account Address (0x… or me1…)', '账户地址（0x… 或 me1…）'),
                  placeholder: l.tr('0x... or me1...', '0x... 或 me1...'),
                  enabled: !policy.canUseSandboxPass,
                ),
                const SizedBox(height: 10),
                AppTextField(
                  controller: _agentController,
                  label: 'Agent ID',
                  placeholder: 'personal',
                ),
                const SizedBox(height: 8),
                HashView(label: l.tr('Registry Contract', '目标合约'), value: health.registry),
                Text(
                  l.tr(
                    'Chain ID: ${health.chainId} · Session valid for 8 hours (resets on server restart)',
                    '链 ID：${health.chainId} · 登录会话有效期 8 小时（服务重启将失效）',
                  ),
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary(context, ui),
                  ),
                ),
                if (_formError != null) ...<Widget>[
                  const SizedBox(height: 8),
                  AppBanner(
                    title: _formError!,
                    severity: AppBannerSeverity.error,
                  ),
                ],
              ],
            ),
          ),
          if (flow.error != null) ...<Widget>[
            const SizedBox(height: 14),
            ErrorPanel(failure: flow.error!),
          ],
          if (flow.statusMessage != null) ...<Widget>[
            const SizedBox(height: 14),
            AppBanner(
              title: switch (flow.passStatus) {
                PassFlowStatus.approved => l.tr('Authorized', '授权成功'),
                PassFlowStatus.cancelled => l.tr('Authorization Cancelled', '授权已取消'),
                PassFlowStatus.denied => l.tr('Address Mismatch (Denied)', '地址不匹配（已拒绝）'),
                PassFlowStatus.expired => l.tr('Authorization Expired', '授权已过期'),
                PassFlowStatus.error => l.tr('Authorization Error', '授权异常'),
                _ => l.tr('Authorization Status', '授权进度'),
              },
              content: flow.statusMessage,
              severity: switch (flow.passStatus) {
                PassFlowStatus.approved => AppBannerSeverity.success,
                PassFlowStatus.denied ||
                PassFlowStatus.error =>
                  AppBannerSeverity.error,
                PassFlowStatus.cancelled ||
                PassFlowStatus.expired =>
                  AppBannerSeverity.warning,
                _ => AppBannerSeverity.info,
              },
            ),
          ],

          // ME Pass 授权区块（仅 sandbox 或 configured 时显示）
          if (policy.canUseSandboxPass || policy.canUseConfiguredPass) ...<Widget>[
            const SizedBox(height: 16),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    policy.canUseSandboxPass
                        ? l.tr('ME Pass Sandbox Authorization (Local)', 'ME Pass 沙盒授权（本地模拟平台）')
                        : l.tr('ME Pass Platform Authorization', 'ME Pass 平台授权'),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    policy.canUseSandboxPass
                        ? l.tr(
                            'Request a one-time auth code for the demo owner and simulate approve, cancel, mismatch, or expiry branches. pollToken stays in memory only.',
                            '使用本轮演示地址申请一次性授权码，并通过模拟决定验证批准、取消、地址不符与过期分支。pollToken 仅驻留内存。',
                          )
                        : l.tr(
                            'Backend ME Pass credentials are configured. Request an auth code and approve in ME Pass; status polls automatically every 2s.',
                            '后端已配置 ME Pass 应用参数。申请授权码后请在获批的 ME Pass 平台入口完成确认，本页自动每 2 秒轮询状态。',
                          ),
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary(context, ui),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: <Widget>[
                      AppPrimaryButton(
                        label: flow.passStart == null
                            ? l.tr('Start ME Pass Authorization', '发起 ME Pass 授权')
                            : l.tr('Request New Auth Code', '重新申请授权码'),
                        icon: AppIcons.sign(ui),
                        loading: flow.isBusy &&
                            flow.passStatus == PassFlowStatus.starting,
                        onPressed: () {
                          if (!_validateInputs()) return;
                          ref.read(authControllerProvider.notifier).startMePass(
                                owner: _ownerController.text.trim(),
                                agentId: _agentController.text.trim(),
                              );
                        },
                      ),
                      if (flow.passStatus == PassFlowStatus.pending)
                        AppSecondaryButton(
                          label: l.tr('Check Status', '手动检查状态'),
                          icon: AppIcons.refresh(ui),
                          onPressed: () => ref
                              .read(authControllerProvider.notifier)
                              .pollOnce(),
                        ),
                      if (flow.passStatus == PassFlowStatus.pending)
                        AppSecondaryButton(
                          label: l.tr('Stop Polling', '停止轮询'),
                          onPressed: () => ref
                              .read(authControllerProvider.notifier)
                              .reset(),
                        ),
                    ],
                  ),
                  if (flow.passStart != null) ...<Widget>[
                    const AppDivider(height: 20),
                    HashView(label: l.tr('Auth Code', '授权码 authCode'), value: flow.passStart!.authCode),
                    Text(
                      l.tr(
                        'App Code: ${flow.passStart!.appCode} · Expires: ${formatLocalTime(flow.passStart!.expiresAt)}',
                        '应用编号：${flow.passStart!.appCode} · 过期时间：${formatLocalTime(flow.passStart!.expiresAt)}',
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary(context, ui),
                      ),
                    ),
                    if (policy.canUseSandboxPass &&
                        flow.passStatus == PassFlowStatus.pending) ...<Widget>[
                      const SizedBox(height: 12),
                      Text(
                        l.tr('Sandbox Decision (POST /dev/me-pass):', '沙盒模拟用户决定（POST /dev/me-pass）：'),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Widget>[
                          AppPrimaryButton(
                            label: l.tr('Simulate Approve', '模拟批准 (approve)'),
                            onPressed: flow.isBusy
                                ? null
                                : () => ref
                                    .read(authControllerProvider.notifier)
                                    .submitSandboxDecision('approve'),
                          ),
                          AppSecondaryButton(
                            label: l.tr('Simulate Cancel', '模拟取消 (cancel)'),
                            onPressed: flow.isBusy
                                ? null
                                : () => ref
                                    .read(authControllerProvider.notifier)
                                    .submitSandboxDecision('cancel'),
                          ),
                          AppDangerButton(
                            label: l.tr('Simulate Mismatch', '模拟地址不符 (mismatch)'),
                            onPressed: flow.isBusy
                                ? null
                                : () => ref
                                    .read(authControllerProvider.notifier)
                                    .submitSandboxDecision('mismatch'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ],

          // 钱包挑战登录区块（仅可写 ME 模式显示）
          if (policy.canUseWalletAuth) ...<Widget>[
            const SizedBox(height: 16),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    l.tr('Wallet Challenge Login (personal_sign)', '钱包挑战登录（personal_sign）'),
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l.tr(
                      'Single-use challenge valid for 5 minutes. Sign the exact challenge message via personal_sign without altering line breaks or encoding.',
                      '挑战 5 分钟内单次有效。请将 challenge 原文原样交由支持 personal_sign 的钱包签名，不得改动换行或编码。',
                    ),
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary(context, ui),
                    ),
                  ),
                  const SizedBox(height: 12),
                  AppPrimaryButton(
                    label: l.tr('Get Login Challenge', '获取登录挑战'),
                    icon: AppIcons.sign(ui),
                    loading: flow.isBusy && flow.challenge == null,
                    onPressed: () {
                      if (!_validateInputs()) return;
                      ref
                          .read(authControllerProvider.notifier)
                          .requestWalletChallenge(
                            owner: _ownerController.text.trim(),
                            agentId: _agentController.text.trim(),
                          );
                    },
                  ),
                  if (flow.challenge != null) ...<Widget>[
                    const AppDivider(height: 20),
                    HashView(
                      label: l.tr('Normalized Address', '规范化地址'),
                      value: flow.challenge!.owner,
                    ),
                    HashView(
                      label: l.tr('ME Address', 'ME 地址'),
                      value: flow.challenge!.meAddress,
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSubtle(context, ui),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: AppSelectableText(
                        flow.challenge!.message,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: <Widget>[
                        AppSecondaryButton(
                          label: l.tr('Copy Challenge', '复制挑战原文'),
                          icon: AppIcons.copy(ui),
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: flow.challenge!.message),
                            );
                            if (context.mounted) {
                              showAppToast(context, ui, l.tr('Challenge copied', '已复制挑战原文'));
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    AppTextField(
                      controller: _signatureController,
                      label: l.tr('Paste 65-byte 0x Signature', '粘贴 65 字节 0x 签名结果'),
                      placeholder: '0x...',
                      maxLines: 2,
                    ),
                    const SizedBox(height: 10),
                    AppPrimaryButton(
                      label: l.tr('Verify Signature & Sign In', '验证签名并登录'),
                      loading: flow.isBusy,
                      onPressed: () async {
                        final sig = _signatureController.text.trim();
                        if (!InputValidator.isValidSignature65(sig)) {
                          showAppToast(
                            context,
                            ui,
                            l.tr(
                              'Invalid signature: expected a 65-byte 0x hex string (132 chars).',
                              '签名格式无效：需要 0x 开头的 65 字节十六进制串（共 132 字符）。',
                            ),
                            severity: AppBannerSeverity.error,
                          );
                          return;
                        }
                        await ref
                            .read(authControllerProvider.notifier)
                            .submitWalletSignature(sig);
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
