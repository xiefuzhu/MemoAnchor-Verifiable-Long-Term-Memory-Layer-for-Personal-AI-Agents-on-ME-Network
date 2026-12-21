import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/ui_family.dart';
import '../../core/i18n/app_locale.dart';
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
      title: tr('Review Disclosure Scope Before Sharing', '分享单条证明前请确认披露范围'),
      message: tr(
        'Sharing this single-note inclusion proof discloses:\n'
            '• Note title: ${hit.note.title}\n'
            '• Full note body text\n'
            '• Tags (${hit.note.tags.length}), linked IDs (${hit.note.links.length}), and timestamp\n'
            '• Merkle path for signed v${hit.version} (no other note bodies included)\n\n'
            'Note: A single-note proof verifies inclusion in the signed version, not factual truth.',
        '分享该单条包含证明将披露以下内容：\n'
            '• 笔记标题：${hit.note.title}\n'
            '• 笔记正文原文\n'
            '• 标签（${hit.note.tags.length} 个）、关联 ID（${hit.note.links.length} 个）与更新时间\n'
            '• 所属版本 v${hit.version} 的 Merkle 路径（不包含其他笔记正文）\n\n'
            '注意：单条证明仅证明该笔记属于对应签名版本，不能证明事实本身正确。',
      ),
      confirmLabel: tr('Confirm & View Proof', '确认披露并查看材料'),
      cancelLabel: tr('Cancel', '取消'),
    );
    if (!confirmed || !mounted) return;
    showAppToast(
      context,
      ui,
      tr('Proof details are shown below; copy hashes to verify independently.', '证明材料已在下方展开，可逐项复制哈希核验。'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(uiFamilyProvider);
    final l = ref.watch(appLocaleProvider);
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
      title: l.tr('Recall & Single-Note Proofs', '语义回忆与单条证明'),
      subtitle: l.tr(
        'Distinguishes read-only search from audited agent actions',
        '区分只读检索与生成审计回执的操作',
      ),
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
                  label: l.tr('Search Query', '输入检索问题'),
                  placeholder: l.tr('e.g. What are my travel preferences?', '例如：我出行时的交通偏好'),
                  errorText: _queryError,
                  onSubmitted: (_) => _execute(),
                ),
                const SizedBox(height: 12),
                if (canRecord)
                  AppSwitchTile(
                    title: l.tr('Record as Agent Action (POST /agent/run)', '记录为一次 Agent 操作（POST /agent/run）'),
                    subtitle: l.tr(
                      'Creates a local action receipt ready to anchor (does not write notes); off runs read-only GET /recall.',
                      '开启后会生成一条待锚定的本机操作回执，不创建记忆笔记；关闭则执行只读 GET /recall。',
                    ),
                    value: _recordAction,
                    onChanged: (v) => setState(() {
                      _recordAction = v;
                      if (v) _selectedVersion = null;
                    }),
                  ),
                const SizedBox(height: 8),
                if (policy?.isMock == false)
                  AppSwitchTile(
                    title: l.tr('Include Single-Note Merkle Proof (includeProof)', '附带单条 Merkle 包含证明（includeProof）'),
                    subtitle: l.tr(
                      'Supported on signed versions only. If a draft exists, use read-only mode and pick a signed version.',
                      '仅支持已签名版本。若当前有草稿，请改用只读模式并显式选择已签名历史版本。',
                    ),
                    value: _includeProof,
                    onChanged: (v) => setState(() => _includeProof = v),
                  ),
                if (!_recordAction && snapshots.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  AppDropdown<int?>(
                    label: l.tr('Target Version', '检索目标版本'),
                    value: _selectedVersion,
                    items: <int?>[
                      null,
                      ...snapshots.map((s) => s.version),
                    ],
                    labelBuilder: (v) => v == null
                        ? (memory?.dirty == true
                            ? l.tr('Current Working Copy (with draft)', '当前工作副本（含草稿）')
                            : l.tr('Current Latest Version', '当前最新版本'))
                        : l.tr('Signed Historical v$v', '已签名历史版本 v$v'),
                    onChanged: (v) => setState(() => _selectedVersion = v),
                  ),
                ],
                const SizedBox(height: 14),
                AppPrimaryButton(
                  label: _recordAction
                      ? l.tr('Run & Record Action', '执行并记录操作')
                      : l.tr('Read-Only Search', '只读检索'),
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
              title: l.tr('Action Receipt Created (${action.tool})', '已生成操作回执（${action.tool}）'),
              content: !hasSignedSnapshot
                  ? l.tr(
                      'No signed snapshot matches this version and root yet. Inspect receipt details first.',
                      '尚无版本和根均匹配的已签名快照，请先查看回执详情。',
                    )
                  : canAnchor
                      ? l.tr(
                          'Currently stored locally (local). Anchor on-chain to verify in Audit.',
                          '当前状态为仅本机记录（local），可前往锚定上链并在审计页复验。',
                        )
                      : l.tr('View receipt status in Audit.', '可在审计页查看回执状态。'),
              severity: AppBannerSeverity.success,
              action: Wrap(
                spacing: 8,
                children: <Widget>[
                  if (canAnchor)
                    AppPrimaryButton(
                      label: l.tr('Anchor Receipt', '锚定此回执'),
                      icon: AppIcons.sign(ui),
                      onPressed: () {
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
                    label: l.tr('View Receipt Details', '查看回执详情'),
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
                  l.tr('Matched Notes (${_recall!.hits.length})', '命中结果（${_recall!.hits.length} 条）'),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                AppChip(
                  label: _recall!.mode == 'model'
                      ? l.tr('Model Semantic Recall', '模型语义检索')
                      : l.tr('Local Text Recall', '本地文本检索'),
                ),
                if (policy?.isMock == true)
                  AppChip(label: l.tr('Static Sample Result', '示例固定返回（不代表检索质量）')),
              ],
            ),
            const SizedBox(height: 10),
            if (_recall!.hits.isEmpty)
              AppBanner(
                title: l.tr('No matching notes found', '未命中相关笔记'),
                content: l.tr(
                  'An empty result is normal. Try another keyword or target version.',
                  '无匹配属于正常结果，可尝试更换关键词或检查目标版本。',
                ),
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
                                  ? l.tr('Source: Draft', '来源：草稿')
                                  : l.tr('Source: v${hit.version}', '来源：v${hit.version}'),
                              isMock: policy?.isMock == true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          l.tr('Match reason: ${hit.reason}', '命中理由：${hit.reason}'),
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
                          Text(
                            l.tr('Single-Note Merkle Inclusion Proof', '单条 Merkle 包含证明'),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          HashView(label: l.tr('Version Root', '版本根'), value: hit.proof!.root),
                          HashView(label: l.tr('Tx Hash', '交易哈希'), value: hit.proof!.txHash),
                          Text(
                            l.tr(
                              'Leaf Index: ${hit.proof!.leafIndex} · Siblings: ${hit.proof!.siblings.length}',
                              '叶子索引：${hit.proof!.leafIndex} · 兄弟节点：${hit.proof!.siblings.length} 个',
                            ),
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
                                label: l.tr('Verify Note Independently', '独立核验此条'),
                                icon: AppIcons.verify(ui),
                                onPressed: () => _verifySingleHit(hit),
                              ),
                              AppDangerButton(
                                label: l.tr('Simulate Tamper (+1 Space)', '篡改副本演练（追加空格）'),
                                icon: AppIcons.warning(ui),
                                onPressed: () =>
                                    _verifySingleHit(hit, tamper: true),
                              ),
                              AppSecondaryButton(
                                label: l.tr('Share Proof Guide', '分享证明说明'),
                                onPressed: () => _confirmShareProof(hit),
                              ),
                            ],
                          ),
                          if (verResult != null) ...<Widget>[
                            const SizedBox(height: 8),
                            Row(
                              children: <Widget>[
                                Text(l.tr('Original Note Check: ', '原件核验结果：')),
                                StatusBadge(status: verResult.status),
                              ],
                            ),
                          ],
                          if (tamperResult != null) ...<Widget>[
                            const SizedBox(height: 8),
                            AppBanner(
                              title: l.tr(
                                'Tampered Copy Check: ${tamperResult.status}',
                                '篡改副本核验：${tamperResult.status}',
                              ),
                              content: tamperResult.status == 'mismatch'
                                  ? l.tr(
                                      'Appending a single space to a deep copy triggered a mismatch alert. Original archive untouched.',
                                      '仅在深拷贝副本正文追加一个空格即触发不符告警，原件未被修改。',
                                    )
                                  : l.tr(
                                      'Returned status: ${tamperResult.status}',
                                      '返回状态：${tamperResult.status}',
                                    ),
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
