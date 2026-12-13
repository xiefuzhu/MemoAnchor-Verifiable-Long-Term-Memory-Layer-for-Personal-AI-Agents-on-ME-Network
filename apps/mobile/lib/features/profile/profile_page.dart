import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/ui_family.dart';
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
    final themeMode = ref.watch(themeModeProvider);
    final session = ref.watch(sessionControllerProvider);
    final health = session.health;
    final policy = session.policy;
    final scope = session.scope;

    return AppPageScaffold(
      title: '我的与环境设置',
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
                    const Expanded(
                      child: Text(
                        '账户与 ME ID 关联',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    AppIconButton(
                      icon: AppIcons.refresh(ui),
                      tooltip: '刷新 ME ID 关联',
                      onPressed: _loadIdentity,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '登录授权、ME ID 关联与链上交易签名三者相互独立，ME ID 关联不可替代钱包签名。',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary(context, ui),
                  ),
                ),
                const SizedBox(height: 10),
                if (scope != null) ...<Widget>[
                  HashView(label: '当前账户', value: scope.owner, expandFull: true),
                  Text('Agent ID：${scope.agentId}'),
                ],
                const SizedBox(height: 8),
                if (_loadingIdentity)
                  const AppProgress(label: '正在查询 ME ID 关联…')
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
                          label: _identity!.via == 'main' ? '主账户关联' : '子账户关联',
                        ),
                    ],
                  ),
                  if (_identity!.meAddress.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 6),
                    HashView(label: 'ME 地址', value: _identity!.meAddress),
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
                const Text(
                  '服务与网络信息',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text('服务地址：${session.baseUrl}'),
                if (policy != null && health != null) ...<Widget>[
                  Text('当前模式：${policy.environmentLabel}'),
                  Text('链 ID：${health.chainId} · 检索：${health.recall}'),
                  const SizedBox(height: 4),
                  HashView(label: '合约地址', value: health.registry),
                ],
                if (session.session != null) ...<Widget>[
                  const AppDivider(height: 16),
                  Text(
                    '已授权会话：方式 ${session.session!.authMethod} · 过期时间 ${formatLocalTime(session.session!.expiresAt)}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    AppSecondaryButton(
                      label: '切换服务 / 重连',
                      icon: AppIcons.connect(ui),
                      onPressed: () => context.push('/connect'),
                    ),
                    if (policy?.canExportMarkdown == true ||
                        policy?.canBackupOrImport == true)
                      AppPrimaryButton(
                        label: '导出与加密迁移',
                        icon: AppIcons.backup(ui),
                        onPressed: () => context.push('/backup'),
                      ),
                    if (session.isAuthenticated)
                      AppDangerButton(
                        label: '退出登录',
                        icon: AppIcons.logout(ui),
                        onPressed: () async {
                          final ok = await showAppConfirmDialog(
                            context: context,
                            ui: ui,
                            title: '退出当前工作区登录？',
                            message: '退出后将取消所有在途请求并清空当前内存中的笔记、检索与证明视图。',
                            confirmLabel: '退出登录',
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

          // 外观与主题设置
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  '界面与主题',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  '当前 UI 家族：${ui.displayName}',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary(context, ui),
                  ),
                ),
                const SizedBox(height: 10),
                AppDropdown<AppThemeMode>(
                  label: '色彩主题',
                  value: themeMode,
                  items: AppThemeMode.values,
                  labelBuilder: (m) => switch (m) {
                    AppThemeMode.system => '跟随系统',
                    AppThemeMode.light => '浅色模式',
                    AppThemeMode.dark => '深色模式',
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
