import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/ui_family.dart';
import '../../core/i18n/app_locale.dart';
import '../../core/network/api_failure.dart';
import '../../core/providers.dart';
import '../../data/models/common_models.dart';
import '../../shared/ui/adaptive_icons.dart';
import '../../shared/ui/adaptive_widgets.dart';
import '../../shared/widgets/error_panel.dart';
import '../../shared/widgets/hash_view.dart';
import '../../shared/widgets/status_badge.dart';

/// `/profile` 我的：身份关联、服务/网络、会话、主题切换与备份迁移入口
class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key});

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  IdentityModel? _identity;
  bool _loadingIdentity = false;
  ApiFailure? _identityError;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_loadIdentity);
  }

  Future<void> _loadIdentity() async {
    final owner = ref.read(sessionControllerProvider).scope?.owner;
    if (owner == null || owner.isEmpty) return;

    setState(() {
      _loadingIdentity = true;
      _identityError = null;
    });
    try {
      final res = await ref.read(systemRepositoryProvider).getIdentity(owner);
      if (!mounted) return;
      setState(() {
        _identity = res;
        _loadingIdentity = false;
      });
    } on ApiFailure catch (e) {
      if (!mounted || e.isCancelled) return;
      setState(() {
        _identityError = e;
        _loadingIdentity = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(uiFamilyProvider);
    final l = ref.watch(appLocaleProvider);
    final themeMode = ref.watch(themeModeProvider);
    final session = ref.watch(sessionControllerProvider);
    final health = session.health;
    final policy = session.policy;
    final scope = session.scope;

    return AppPageScaffold(
      title: l.tr('Profile & Settings', '我的与环境设置'),
      subtitle: ui.displayName,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // 身份关联卡片（严格区分登录、ME ID 关联与交易签名）
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        l.tr('Account & ME ID Association', '账户与 ME ID 关联'),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    AppIconButton(
                      icon: AppIcons.refresh(ui),
                      tooltip: l.tr('Refresh ME ID association', '刷新 ME ID 关联'),
                      onPressed: _loadIdentity,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  l.tr(
                    'Login authorization, ME ID association, and on-chain signing are strictly independent. ME ID linkage never replaces wallet signatures.',
                    '登录授权、ME ID 关联与链上交易签名三者相互独立，ME ID 关联不可替代钱包签名。',
                  ),
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary(context, ui),
                  ),
                ),
                const SizedBox(height: 10),
                if (scope != null) ...<Widget>[
                  HashView(label: l.tr('Active Account', '当前账户'), value: scope.owner, expandFull: true),
                  Text('Agent ID: ${scope.agentId}'),
                ],
                const SizedBox(height: 8),
                if (_loadingIdentity)
                  AppProgress(label: l.tr('Querying ME ID association…', '正在查询 ME ID 关联…'))
                else if (_identityError != null)
                  ErrorPanel(failure: _identityError!, onRetry: _loadIdentity)
                else if (_identity != null) ...<Widget>[
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      StatusBadge(
                        status: _identity!.status,
                        isMock: policy?.isMock == true,
                      ),
                      if (_identity!.via != null)
                        AppChip(
                          label: _identity!.via == 'main'
                              ? l.tr('Main Account Linked', '主账户关联')
                              : l.tr('Sub-Account Linked', '子账户关联'),
                        ),
                    ],
                  ),
                  if (_identity!.meAddress.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 6),
                    HashView(label: l.tr('ME Address', 'ME 地址'), value: _identity!.meAddress),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 服务与网络状态
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l.tr('Service & Network', '服务与网络信息'),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(l.tr('Server URL: ${session.baseUrl}', '服务地址：${session.baseUrl}')),
                if (policy != null && health != null) ...<Widget>[
                  Text(l.tr('Mode: ${policy.environmentLabel}', '当前模式：${policy.environmentLabel}')),
                  Text(l.tr('Chain ID: ${health.chainId} · Recall: ${health.recall}', '链 ID：${health.chainId} · 检索：${health.recall}')),
                  const SizedBox(height: 4),
                  HashView(label: l.tr('Registry', '合约地址'), value: health.registry),
                ],
                if (session.session != null) ...<Widget>[
                  const AppDivider(height: 16),
                  Text(
                    l.tr(
                      'Authorized Session: ${session.session!.authMethod} · Expires ${formatLocalTime(session.session!.expiresAt)}',
                      '已授权会话：方式 ${session.session!.authMethod} · 过期时间 ${formatLocalTime(session.session!.expiresAt)}',
                    ),
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    AppSecondaryButton(
                      label: l.tr('Switch Server / Reconnect', '切换服务 / 重连'),
                      icon: AppIcons.connect(ui),
                      onPressed: () => context.push('/connect'),
                    ),
                    if (policy?.canExportMarkdown == true ||
                        policy?.canBackupOrImport == true)
                      AppPrimaryButton(
                        label: l.tr('Export & Encrypted Migration', '导出与加密迁移'),
                        icon: AppIcons.backup(ui),
                        onPressed: () => context.push('/backup'),
                      ),
                    if (session.isAuthenticated)
                      AppDangerButton(
                        label: l.tr('Sign Out', '退出登录'),
                        icon: AppIcons.logout(ui),
                        onPressed: () async {
                          final ok = await showAppConfirmDialog(
                            context: context,
                            ui: ui,
                            title: l.tr('Sign out of this workspace?', '退出当前工作区登录？'),
                            message: l.tr(
                              'Signing out cancels in-flight requests and clears in-memory notes, recall results, and proofs.',
                              '退出后将取消所有在途请求并清空当前内存中的笔记、检索与证明视图。',
                            ),
                            confirmLabel: l.tr('Sign Out', '退出登录'),
                            isDanger: true,
                          );
                          if (!ok || !context.mounted) return;
                          await ref
                              .read(sessionControllerProvider.notifier)
                              .logout();
                          if (context.mounted) {
                            context.go('/login');
                          }
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 外观、语言与主题设置
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l.tr('Appearance & Language', '界面、语言与主题'),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  l.tr('UI Engine: ${ui.displayName}', '当前 UI 家族：${ui.displayName}'),
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary(context, ui),
                  ),
                ),
                const SizedBox(height: 10),
                AppDropdown<AppLocale>(
                  label: l.tr('Language / 语言', '语言 / Language'),
                  value: l,
                  items: AppLocale.values,
                  labelBuilder: (item) => item.nativeLabel,
                  onChanged: (next) {
                    if (next != null) {
                      ref.read(appLocaleProvider.notifier).setLocale(next);
                    }
                  },
                ),
                const SizedBox(height: 12),
                AppDropdown<AppThemeMode>(
                  label: l.tr('Color Theme', '色彩主题'),
                  value: themeMode,
                  items: AppThemeMode.values,
                  labelBuilder: (m) => switch (m) {
                    AppThemeMode.system => l.tr('System Default', '跟随系统'),
                    AppThemeMode.light => l.tr('Light Mode', '浅色模式'),
                    AppThemeMode.dark => l.tr('Dark Mode', '深色模式'),
                  },
                  onChanged: (m) {
                    if (m != null) {
                      ref.read(themeModeProvider.notifier).setThemeMode(m);
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
