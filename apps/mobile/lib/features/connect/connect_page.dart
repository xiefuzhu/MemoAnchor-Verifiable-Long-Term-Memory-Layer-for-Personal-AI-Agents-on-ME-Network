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
import '../memory/memory_controller.dart';

/// `/connect` 服务连接与环境切换页
class ConnectPage extends ConsumerStatefulWidget {
  const ConnectPage({super.key});

  @override
  ConsumerState<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends ConsumerState<ConnectPage> {
  late final TextEditingController _urlController;
  final TextEditingController _ownerController = TextEditingController();
  final TextEditingController _agentController =
      TextEditingController(text: 'personal');
  String? _urlError;

  @override
  void initState() {
    super.initState();
    final initialUrl = ref.read(sessionControllerProvider).baseUrl;
    _urlController = TextEditingController(text: initialUrl);
  }

  @override
  void dispose() {
    _urlController.dispose();
    _ownerController.dispose();
    _agentController.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final urlErr = InputValidator.validateBaseUrl(_urlController.text);
    if (urlErr != null) {
      setState(() => _urlError = urlErr);
      return;
    }
    setState(() => _urlError = null);

    final ok = await ref.read(sessionControllerProvider.notifier).connect(
          _urlController.text,
          customOwner: _ownerController.text.trim().isEmpty
              ? null
              : _ownerController.text.trim(),
          customAgentId: _agentController.text.trim().isEmpty
              ? null
              : _agentController.text.trim(),
        );
    if (!mounted || !ok) return;

    final session = ref.read(sessionControllerProvider);
    if (session.policy?.isConfigInvalid == true) return;
    if (session.needsLogin) {
      context.go('/login');
      return;
    }
    if (session.isWorkspaceReady) {
      ref.read(memoryControllerProvider.notifier).loadWorkspace();
      context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(uiFamilyProvider);
    final session = ref.watch(sessionControllerProvider);
    final health = session.health;
    final policy = session.policy;

    return AppPageScaffold(
      title: '连接 MemoAnchor 服务',
      subtitle: '当前界面引擎：${ui.displayName}',
      showBack: context.canPop(),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AppBanner(
            title: '联调地址说明',
            content:
                '电脑本机使用 http://127.0.0.1:8787；Android 官方模拟器使用 http://10.0.2.2:8787；'
                'USB 真机请先执行 adb reverse tcp:8787 tcp:8787 后使用 http://127.0.0.1:8787。'
                '连接失败时不会静默切换为示例数据。',
            severity: AppBannerSeverity.info,
          ),
          const SizedBox(height: 16),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                AppTextField(
                  controller: _urlController,
                  label: 'API 服务基址',
                  placeholder: 'http://127.0.0.1:8787',
                  errorText: _urlError,
                  onSubmitted: (_) => _connect(),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    AppChip(
                      label: '本机回环 127.0.0.1:8787',
                      onTap: () =>
                          _urlController.text = 'http://127.0.0.1:8787',
                    ),
                    AppChip(
                      label: 'Android 模拟器 10.0.2.2:8787',
                      onTap: () =>
                          _urlController.text = 'http://10.0.2.2:8787',
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                AppTextField(
                  controller: _ownerController,
                  label: '自定义账户地址（可选，留空自动采用服务 demoOwner）',
                  placeholder: '0x... 或 me1...',
                ),
                const SizedBox(height: 10),
                AppTextField(
                  controller: _agentController,
                  label: 'Agent ID',
                  placeholder: 'personal',
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: <Widget>[
                    AppPrimaryButton(
                      label: '读取 /health 并连接',
                      icon: AppIcons.connect(ui),
                      loading: session.isConnecting,
                      onPressed: _connect,
                    ),
                    if (session.isWorkspaceReady)
                      AppSecondaryButton(
                        label: '返回首页',
                        onPressed: () => context.go('/home'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (session.lastError != null) ...<Widget>[
            const SizedBox(height: 16),
            ErrorPanel(
              failure: session.lastError!,
              onRetry: _connect,
            ),
          ],
          if (policy != null && policy.isConfigInvalid) ...<Widget>[
            const SizedBox(height: 16),
            AppBanner(
              title: '服务配置异常，已禁止签名',
              content: policy.configErrorMessage ?? '请检查后端模式、链 ID 与合约地址配置。',
              severity: AppBannerSeverity.error,
            ),
          ],
          if (health != null && policy != null) ...<Widget>[
            const SizedBox(height: 16),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '最近一次健康检查结果',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text('环境模式：${policy.environmentLabel}（mode=${health.mode}）'),
                  const SizedBox(height: 4),
                  Text(
                    '链 ID：${health.chainId} · 检索引擎：${health.recall} · ME Pass：${health.mePass ?? 'off'}',
                  ),
                  const SizedBox(height: 6),
                  HashView(label: '合约地址', value: health.registry),
                  if (health.demoOwner != null) ...<Widget>[
                    const SizedBox(height: 4),
                    HashView(label: '演示地址', value: health.demoOwner!),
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
