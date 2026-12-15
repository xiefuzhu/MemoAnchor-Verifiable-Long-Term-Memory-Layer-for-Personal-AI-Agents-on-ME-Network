import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/ui_family.dart';
import '../../core/network/api_failure.dart';
import '../../core/providers.dart';
import '../../core/validation/input_validator.dart';
import '../../data/models/common_models.dart';
import '../../data/models/proof_models.dart';
import '../../shared/ui/adaptive_icons.dart';
import '../../shared/ui/adaptive_widgets.dart';
import '../../shared/widgets/error_panel.dart';
import '../../shared/widgets/hash_view.dart';
import '../../shared/widgets/status_badge.dart';
import '../memory/memory_controller.dart';
import '../transaction/transaction_controller.dart';

/// `/recall` 语义回忆与单条包含证明核验页
/// 明确区分“只读检索 GET /recall”与“记录操作 POST /agent/run”。
class RecallPage extends ConsumerStatefulWidget {
  const RecallPage({super.key});

  @override
  ConsumerState<RecallPage> createState() => _RecallPageState();
}

class _RecallPageState extends ConsumerState<RecallPage> {
  final TextEditingController _queryController = TextEditingController();
  bool _recordAction = false;
  bool _includeProof = false;
  int? _selectedVersion; // null 表示当前工作副本
  bool _loading = false;
  String? _queryError;
  ApiFailure? _failure;
  RecallModel? _recall;
  ActionModel? _recordedAction;
  int _searchSeq = 0;

  // 每次搜索生成独立的命中对象，原件与篡改副本各自只接受最新请求。
  final _verifications = <(RecallHitModel, bool), VerificationModel>{};
  final _requests = <(RecallHitModel, bool), Object>{};

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _execute() async {
    final err = InputValidator.validateQuery(_queryController.text);
    setState(() => _queryError = err);
    if (err != null) return;

    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    if (scope == null || key == null) return;

    final seq = ++_searchSeq;
    setState(() {
      _loading = true;
      _failure = null;
      _recordedAction = null;
      _recall = null;
      _requests.clear();
      _verifications.clear();
    });

    try {
      final repo = ref.read(recallRepositoryProvider);
      if (_recordAction) {
        final runRes = await repo.runAgent(
          scope: scope,
          workspaceKey: key,
          query: _queryController.text,
          includeProof: _includeProof,
        );
        if (!mounted || seq != _searchSeq) return;
        setState(() {
          _recall = runRes.recall;
          _recordedAction = runRes.action;
          _loading = false;
        });
        // 记录操作后同步刷新审计列表
        ref.read(memoryControllerProvider.notifier).loadWorkspace();
      } else {
        final res = await repo.search(
          scope: scope,
          workspaceKey: key,
          query: _queryController.text,
          version: _selectedVersion,
          includeProof: _includeProof ? true : null,
        );
        if (!mounted || seq != _searchSeq) return;
        setState(() {
          _recall = res;
          _loading = false;
        });
      }
    } on ApiFailure catch (e) {
      if (!mounted || seq != _searchSeq || e.isCancelled) return;
      setState(() {
        _loading = false;
        _failure = e;
      });
    }
  }

  Future<void> _verifySingleHit(RecallHitModel hit, {bool tamper = false}) async {
    if (_loading || _recall?.hits.contains(hit) != true) return;
    final proof = hit.proof;
    final version = hit.version;
    if (proof == null || version == null) return;

    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    if (scope == null || key == null) return;

    final slot = (hit, tamper);
    final request = Object();
    _requests[slot] = request;
    final targetNote = tamper
        ? hit.note.tamperedCopyWith(body: '${hit.note.body} ')
        : hit.note;

    try {
      final res = await ref.read(memoryRepositoryProvider).verify(
            scope: scope,
            workspaceKey: key,
            version: version,
            notes: <NoteModel>[targetNote],
            proof: proof,
          );
      if (!mounted || _requests[slot] != request) return;
      setState(() => _verifications[slot] = res);
    } on ApiFailure catch (e) {
      if (!mounted || _requests[slot] != request || e.isCancelled) return;
      final ui = ref.read(uiFamilyProvider);
      showAppToast(context, ui, e.userMessage, severity: AppBannerSeverity.error);
    }
  }

  Future<void> _confirmShareProof(RecallHitModel hit) async {
    final ui = ref.read(uiFamilyProvider);
    final confirmed = await showAppConfirmDialog(
      context: context,
      ui: ui,
      title: '分享单条证明前请确认披露范围',
      message: '分享该单条包含证明将披露以下内容：\n'
          '• 笔记标题：${hit.note.title}\n'
          '• 笔记正文原文\n'
          '• 标签（${hit.note.tags.length} 个）、关联 ID（${hit.note.links.length} 个）与更新时间\n'
          '• 所属版本 v${hit.version} 的 Merkle 路径（不包含其他笔记正文）\n\n'
          '注意：单条证明仅证明该笔记属于对应签名版本，不能证明事实本身正确。',
      confirmLabel: '确认披露并查看材料',
      cancelLabel: '取消',
    );
    if (!confirmed || !mounted) return;
    showAppToast(context, ui, '证明材料已在下方展开，可逐项复制哈希核验。');
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(uiFamilyProvider);
    final session = ref.watch(sessionControllerProvider);
    final policy = session.policy;
    final workspace = ref.watch(memoryControllerProvider);
    final memory = workspace.memory;
    final snapshots = memory?.snapshots ?? const <SnapshotModel>[];
    final canRecord = policy != null && policy.canEdit && !policy.isMock;
    final recorded = _recordedAction;
    final action = recorded == null || memory == null
        ? recorded
        : memory.actions.firstWhere(
            (item) => item.id == recorded.id,
            orElse: () => recorded,
          );
    final hasSignedSnapshot = action != null &&
        action.version > 0 &&
        action.root.trim().isNotEmpty &&
        snapshots.any((s) =>
            s.version == action.version &&
            s.root.toLowerCase() == action.root.toLowerCase() &&
            s.txHash.trim().isNotEmpty &&
            (s.status == 'current' || s.status == 'historical'));
    final canAnchor = hasSignedSnapshot &&
        !workspace.isLoading &&
        workspace.error == null &&
        action.txHash == null &&
        action.status == 'local' &&
        policy != null &&
        policy.canSignSnapshots &&
        policy.canRunChainDependentAction(memory?.head);

    return AppPageScaffold(
      title: '语义回忆与单条证明',
      subtitle: '区分只读检索与生成审计回执的操作',
      showBack: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                AppTextField(
                  controller: _queryController,
                  label: '输入检索问题',
                  placeholder: '例如：我出行时的交通偏好',
                  errorText: _queryError,
                  onSubmitted: (_) => _execute(),
                ),
                const SizedBox(height: 12),
                if (canRecord)
                  AppSwitchTile(
                    title: '记录为一次 Agent 操作（POST /agent/run）',
                    subtitle: '开启后会生成一条待锚定的本机操作回执，不创建记忆笔记；关闭则执行只读 GET /recall。',
                    value: _recordAction,
                    onChanged: (v) => setState(() {
                      _recordAction = v;
                      if (v) _selectedVersion = null;
                    }),
                  ),
                const SizedBox(height: 8),
                if (policy?.isMock == false)
                  AppSwitchTile(
                    title: '附带单条 Merkle 包含证明（includeProof）',
                    subtitle: '仅支持已签名版本。若当前有草稿，请改用只读模式并显式选择已签名历史版本。',
                    value: _includeProof,
                    onChanged: (v) => setState(() => _includeProof = v),
                  ),
                if (!_recordAction && snapshots.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  AppDropdown<int?>(
                    label: '检索目标版本',
                    value: _selectedVersion,
                    items: <int?>[
                      null,
                      ...snapshots.map((s) => s.version),
                    ],
                    labelBuilder: (v) => v == null
                        ? (memory?.dirty == true ? '当前工作副本（含草稿）' : '当前最新版本')
                        : '已签名历史版本 v$v',
                    onChanged: (v) => setState(() => _selectedVersion = v),
                  ),
                ],
                const SizedBox(height: 14),
                AppPrimaryButton(
                  label: _recordAction ? '执行并记录操作' : '只读检索',
                  icon: AppIcons.search(ui),
                  loading: _loading,
                  onPressed: _execute,
                ),
              ],
            ),
          ),

          if (_failure != null) ...<Widget>[
            const SizedBox(height: 14),
            ErrorPanel(failure: _failure!, onRetry: _execute),
          ],

          if (action != null) ...<Widget>[
            const SizedBox(height: 14),
            AppBanner(
              title: '已生成操作回执（${action.tool}）',
              content: !hasSignedSnapshot
                  ? '尚无版本和根均匹配的已签名快照，请先查看回执详情。'
                  : canAnchor
                      ? '当前状态为仅本机记录（local），可前往锚定上链并在审计页复验。'
                      : '可在审计页查看回执状态。',
              severity: AppBannerSeverity.success,
              action: Wrap(
                spacing: 8,
                children: <Widget>[
                  if (canAnchor)
                    AppPrimaryButton(
                      label: '锚定此回执',
                      icon: AppIcons.sign(ui),
                      onPressed: () {
                        // 工作区可能已刷新，但旧按钮尚未随下一帧移除。
                        if (!mounted ||
                            _recordedAction != recorded ||
                            ref.read(memoryControllerProvider) != workspace ||
                            ref.read(sessionControllerProvider).policy != policy) {
                          return;
                        }
                        ref
                            .read(transactionControllerProvider.notifier)
                            .prepareActionAnchor(
                              actionId: action.id,
                              expectedDigest: action.digest,
                            );
                        context.push('/transaction');
                      },
                    ),
                  AppSecondaryButton(
                    label: '查看回执详情',
                    onPressed: () => context.push('/audit/${action.id}'),
                  ),
                ],
              ),
            ),
          ],

          if (_recall != null) ...<Widget>[
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  '命中结果（${_recall!.hits.length} 条）',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                AppChip(
                  label: _recall!.mode == 'model' ? '模型语义检索' : '本地文本检索',
                ),
                if (policy?.isMock == true)
                  const AppChip(label: '示例固定返回（不代表检索质量）'),
              ],
            ),
            const SizedBox(height: 10),
            if (_recall!.hits.isEmpty)
              const AppBanner(
                title: '未命中相关笔记',
                content: '无匹配属于正常结果，可尝试更换关键词或检查目标版本。',
                severity: AppBannerSeverity.info,
              )
            else
              ..._recall!.hits.map((hit) {
                final verResult = _verifications[(hit, false)];
                final tamperResult = _verifications[(hit, true)];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                hit.note.title,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            StatusBadge(
                              status: hit.version == null ? 'draft' : 'current',
                              customLabel: hit.version == null
                                  ? '来源：草稿'
                                  : '来源：v${hit.version}',
                              isMock: policy?.isMock == true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '命中理由：${hit.reason}',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.accent(context, ui),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(hit.note.body),
                        if (hit.proof != null) ...<Widget>[
                          const AppDivider(height: 20),
                          const Text(
                            '单条 Merkle 包含证明',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          HashView(label: '版本根', value: hit.proof!.root),
                          HashView(label: '交易哈希', value: hit.proof!.txHash),
                          Text(
                            '叶子索引：${hit.proof!.leafIndex} · 兄弟节点：${hit.proof!.siblings.length} 个',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary(context, ui),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: <Widget>[
                              AppPrimaryButton(
                                label: '独立核验此条',
                                icon: AppIcons.verify(ui),
                                onPressed: () => _verifySingleHit(hit),
                              ),
                              AppDangerButton(
                                label: '篡改副本演练（追加空格）',
                                icon: AppIcons.warning(ui),
                                onPressed: () =>
                                    _verifySingleHit(hit, tamper: true),
                              ),
                              AppSecondaryButton(
                                label: '分享证明说明',
                                onPressed: () => _confirmShareProof(hit),
                              ),
                            ],
                          ),
                          if (verResult != null) ...<Widget>[
                            const SizedBox(height: 8),
                            Row(
                              children: <Widget>[
                                const Text('原件核验结果：'),
                                StatusBadge(status: verResult.status),
                              ],
                            ),
                          ],
                          if (tamperResult != null) ...<Widget>[
                            const SizedBox(height: 8),
                            AppBanner(
                              title: '篡改副本核验：${tamperResult.status}',
                              content: tamperResult.status == 'mismatch'
                                  ? '仅在深拷贝副本正文追加一个空格即触发不符告警，原件未被修改。'
                                  : '返回状态：${tamperResult.status}',
                              severity: tamperResult.status == 'mismatch'
                                  ? AppBannerSeverity.error
                                  : AppBannerSeverity.warning,
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                );
              }),
          ],
        ],
      ),
    );
  }
}
