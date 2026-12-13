import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/ui_family.dart';
import '../../core/network/api_failure.dart';
import '../../core/providers.dart';
import '../../core/validation/input_validator.dart';
import '../../data/models/common_models.dart';
import '../../data/models/operation_models.dart';
import '../../shared/ui/adaptive_icons.dart';
import '../../shared/ui/adaptive_widgets.dart';
import '../../shared/widgets/error_panel.dart';
import '../../shared/widgets/hash_view.dart';
import '../../shared/widgets/status_badge.dart';
import '../memory/memory_controller.dart';
import '../transaction/transaction_controller.dart';

/// `/audit/:id` 操作审计详情页（锚定、复验、独立回执复验、ME-DA 批次与回读）
class AuditDetailPage extends ConsumerStatefulWidget {
  const AuditDetailPage({super.key, required this.actionId});

  final String actionId;

  @override
  ConsumerState<AuditDetailPage> createState() => _AuditDetailPageState();
}

class _AuditDetailPageState extends ConsumerState<AuditDetailPage> {
  bool _busy = false;
  ApiFailure? _error;
  ActionModel? _verifiedAction;
  ToolReceiptModel? _receipt;
  ActionModel? _portableVerifyResult;
  bool _portableIncludedRawPayload = false;
  DaEvidenceModel? _daEvidence;

  final TextEditingController _inputJsonController = TextEditingController();
  final TextEditingController _outputJsonController = TextEditingController();
  final TextEditingController _daHeightController = TextEditingController();

  @override
  void dispose() {
    _inputJsonController.dispose();
    _outputJsonController.dispose();
    _daHeightController.dispose();
    super.dispose();
  }

  Future<void> _verifyOnServer() async {
    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    if (scope == null || key == null) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await ref.read(auditRepositoryProvider).verifyAction(
            scope: scope,
            workspaceKey: key,
            actionId: widget.actionId,
          );
      if (!mounted) return;
      setState(() {
        _verifiedAction = res;
        _busy = false;
      });
      ref.read(memoryControllerProvider.notifier).loadWorkspace();
    } on ApiFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _busy = false;
      });
    }
  }

  Future<void> _loadReceipt() async {
    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    if (scope == null || key == null) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final receipt = await ref.read(auditRepositoryProvider).getReceipt(
            scope: scope,
            workspaceKey: key,
            actionId: widget.actionId,
          );
      if (!mounted) return;
      setState(() {
        _receipt = receipt;
        _busy = false;
      });
    } on ApiFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _busy = false;
      });
    }
  }

  Future<void> _verifyPortableReceipt() async {
    final receipt = _receipt;
    if (receipt == null) return;
    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    if (scope == null || key == null) return;

    dynamic parsedInput;
    dynamic parsedOutput;
    final ui = ref.read(uiFamilyProvider);

    try {
      if (_inputJsonController.text.trim().isNotEmpty) {
        parsedInput = jsonDecode(_inputJsonController.text.trim());
      }
      if (_outputJsonController.text.trim().isNotEmpty) {
        parsedOutput = jsonDecode(_outputJsonController.text.trim());
      }
    } catch (_) {
      showAppToast(
        context,
        ui,
        '原始 input 或 output 不是合法 JSON，请检查格式。',
        severity: AppBannerSeverity.error,
      );
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await ref.read(auditRepositoryProvider).verifyReceipt(
            scope: scope,
            workspaceKey: key,
            receipt: receipt,
            input: parsedInput,
            output: parsedOutput,
          );
      if (!mounted) return;
      setState(() {
        _portableVerifyResult = res;
        _portableIncludedRawPayload =
            parsedInput != null || parsedOutput != null;
        _busy = false;
      });
    } on ApiFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _busy = false;
      });
    }
  }

  Future<void> _queryDa({bool withHeight = false}) async {
    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    if (scope == null || key == null) return;

    int? height;
    if (withHeight && _daHeightController.text.trim().isNotEmpty) {
      final err = InputValidator.validatePositiveIntString(
        _daHeightController.text,
        label: 'ME-DA 区块高度',
      );
      if (err != null) {
        final ui = ref.read(uiFamilyProvider);
        showAppToast(context, ui, err, severity: AppBannerSeverity.error);
        return;
      }
      height = int.parse(_daHeightController.text.trim());
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ev = await ref.read(auditRepositoryProvider).loadDaEvidence(
            scope: scope,
            workspaceKey: key,
            actionId: widget.actionId,
            height: height,
          );
      if (!mounted) return;
      setState(() {
        _daEvidence = ev;
        _busy = false;
      });
    } on ApiFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(uiFamilyProvider);
    final session = ref.watch(sessionControllerProvider);
    final policy = session.policy;
    final memory = ref.watch(memoryControllerProvider).memory;

    ActionModel? action = _verifiedAction;
    if (action == null && memory != null) {
      for (final a in memory.actions) {
        if (a.id == widget.actionId) {
          action = a;
          break;
        }
      }
    }

    if (action == null) {
      return AppPageScaffold(
        title: '操作详情',
        showBack: true,
        body: const AppBanner(
          title: '未找到该操作记录',
          severity: AppBannerSeverity.warning,
        ),
      );
    }

    final current = action;
    // 检查该操作绑定的快照版本是否已上链且根一致（6.2 节 memory.remember 规则）
    SnapshotModel? matchedSnapshot;
    if (memory != null) {
      for (final s in memory.snapshots) {
        if (s.version == current.version &&
            s.root.toLowerCase() == current.root.toLowerCase()) {
          matchedSnapshot = s;
          break;
        }
      }
    }
    final candidateMatches = memory?.candidate != null &&
        memory!.candidate!.root.toLowerCase() == current.root.toLowerCase();

    return AppPageScaffold(
      title: current.tool,
      subtitle: current.summary,
      showBack: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (_error != null) ...<Widget>[
            ErrorPanel(failure: _error!),
            const SizedBox(height: 12),
          ],
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    StatusBadge(
                      status: current.status,
                      isMock: policy?.isMock == true,
                    ),
                    AppChip(
                      label: switch (current.source) {
                        'agent' => '执行来源：后端 Agent',
                        'reported' => '执行来源：外部上报（仅证明摘要签名）',
                        _ => '执行来源：未知',
                      },
                    ),
                    AppChip(label: '绑定版本：v${current.version}'),
                  ],
                ),
                const SizedBox(height: 10),
                Text('时间：${formatLocalTime(current.at)}'),
                const SizedBox(height: 6),
                HashView(label: '操作 ID', value: current.id, expandFull: true),
                HashView(label: '绑定记忆根', value: current.root, expandFull: true),
                HashView(label: '操作摘要', value: current.digest, expandFull: true),
                if (current.txHash != null)
                  HashView(
                    label: '回执交易哈希',
                    value: current.txHash!,
                    expandFull: true,
                  )
                else
                  const Text(
                    '回执交易哈希：尚未上链（local）',
                    style: TextStyle(fontSize: 12),
                  ),
                const SizedBox(height: 12),

                // memory.remember 根变化提醒
                if (current.txHash == null && matchedSnapshot == null) ...<Widget>[
                  AppBanner(
                    title: candidateMatches ? '需先确认匹配快照' : '原候选根已变化，禁止改绑',
                    content: candidateMatches
                        ? '该操作绑定到当前候选快照根（v${current.version}），请先确认快照上链，再锚定本条回执。'
                        : '当前工作区已变更，与本回执绑定的根不一致。旧记录已保留且禁止改绑，如需新证据请重新执行操作。',
                    severity: candidateMatches
                        ? AppBannerSeverity.info
                        : AppBannerSeverity.warning,
                    action: candidateMatches && policy?.canSignSnapshots == true
                        ? AppPrimaryButton(
                            label: '先确认匹配快照',
                            icon: AppIcons.sign(ui),
                            onPressed: () {
                              ref
                                  .read(transactionControllerProvider.notifier)
                                  .prepareSnapshot();
                              context.push('/transaction');
                            },
                          )
                        : null,
                  ),
                  const SizedBox(height: 10),
                ],

                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    if (current.txHash == null &&
                        matchedSnapshot != null &&
                        policy?.canSignSnapshots == true &&
                        policy!.canRunChainDependentAction(memory?.head))
                      AppPrimaryButton(
                        label: '锚定此回执上链',
                        icon: AppIcons.sign(ui),
                        onPressed: () {
                          ref
                              .read(transactionControllerProvider.notifier)
                              .prepareActionAnchor(
                                actionId: current.id,
                                expectedDigest: current.digest,
                              );
                          context.push('/transaction');
                        },
                      ),
                    if (policy?.canVerify == true)
                      AppPrimaryButton(
                        label: '链上复验（/actions/verify）',
                        icon: AppIcons.verify(ui),
                        loading: _busy,
                        onPressed: _verifyOnServer,
                      ),
                    if (policy?.isMock == false)
                      AppSecondaryButton(
                        label: '获取可移植回执',
                        onPressed: _busy ? null : _loadReceipt,
                      ),
                  ],
                ),
              ],
            ),
          ),

          // 独立回执复验卡片（POST /receipts/verify）
          if (_receipt != null) ...<Widget>[
            const SizedBox(height: 16),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    '可移植回执与独立复验（POST /receipts/verify）',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  HashView(label: 'inputHash', value: _receipt!.inputHash),
                  HashView(label: 'outputHash', value: _receipt!.outputHash),
                  HashView(label: 'salt', value: _receipt!.salt),
                  const SizedBox(height: 10),
                  AppTextField(
                    controller: _inputJsonController,
                    label: '原始 input JSON（可选，例如 {"q":"出行"} 或 {"text":"..."}）',
                    placeholder: '留空则仅核验回执本身签名，不声称已核对原文',
                    maxLines: 3,
                  ),
                  const SizedBox(height: 8),
                  AppTextField(
                    controller: _outputJsonController,
                    label: '原始 output JSON（可选，例如 recall 原对象或 {"changes":[...]}）',
                    placeholder: '留空则仅核验回执本身签名',
                    maxLines: 4,
                  ),
                  const SizedBox(height: 10),
                  AppPrimaryButton(
                    label: '独立复验回执',
                    icon: AppIcons.verify(ui),
                    loading: _busy,
                    onPressed: _verifyPortableReceipt,
                  ),
                  if (_portableVerifyResult != null) ...<Widget>[
                    const SizedBox(height: 10),
                    AppBanner(
                      title: '独立复验结果：${_portableVerifyResult!.status}',
                      content: _portableIncludedRawPayload
                          ? '已同时核验链上回执签名与提供的原始 input/output 摘要。'
                          : '仅核验了回执本身与链上签名摘要；因未提供原始输入输出，无法证明具体原文内容。',
                      severity: _portableVerifyResult!.status == 'verified'
                          ? AppBannerSeverity.success
                          : AppBannerSeverity.error,
                    ),
                  ],
                ],
              ),
            ),
          ],

          // ME-DA 批次与高度回读（仅 ME Hub 测试网已确认回执开放）
          if (policy?.canQueryDa == true && current.txHash != null) ...<Widget>[
            const SizedBox(height: 16),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    'ME-DA 批次与区块回读（GET /actions/da）',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'ME-DA 为独立网络，不从 Hub 交易推断 DA 已发布。客户端仅查询与回读，不发起发布交易。',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  AppTextField(
                    controller: _daHeightController,
                    label: '指定 ME-DA 区块高度（留空仅生成最多 4 个连续版本的批次）',
                    placeholder: '例如：2436221',
                    keyboardType: TextInputType.number,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      AppSecondaryButton(
                        label: '仅准备批次（不传高度）',
                        onPressed: _busy ? null : () => _queryDa(withHeight: false),
                      ),
                      AppPrimaryButton(
                        label: '按高度回读核验',
                        icon: AppIcons.search(ui),
                        loading: _busy,
                        onPressed: () => _queryDa(withHeight: true),
                      ),
                    ],
                  ),
                  if (_daEvidence != null) ...<Widget>[
                    const AppDivider(height: 20),
                    _DaEvidenceView(evidence: _daEvidence!),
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

class _DaEvidenceView extends StatelessWidget {
  const _DaEvidenceView({required this.evidence});

  final DaEvidenceModel evidence;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            switch (evidence) {
              DaEvidencePrepared() =>
                const StatusBadge(status: 'prepared', customLabel: '已准备（未查询高度）'),
              DaEvidenceNotFound(:final height) => StatusBadge(
                  status: 'not_found',
                  customLabel: '高度 $height 未找到',
                ),
              DaEvidenceVerified(:final height) => StatusBadge(
                  status: 'verified',
                  customLabel: '高度 $height 已核验发布',
                ),
            },
            AppChip(
              label: '版本区间：v${evidence.fromVersion} ~ v${evidence.toVersion}',
            ),
            AppChip(label: '大小：${evidence.packet.size} B'),
          ],
        ),
        const SizedBox(height: 8),
        HashView(label: 'Commitment', value: evidence.packet.commitment),
        HashView(label: 'Namespace', value: evidence.packet.namespace),
        HashView(label: 'SHA-256', value: evidence.packet.sha256),
        if (evidence case DaEvidenceVerified(:final publication)) ...<Widget>[
          const AppDivider(height: 16),
          Text(
            '真实 DA 发布证明（区块 #${publication.height} · 索引 ${publication.index} · Gas ${publication.gasUsed}）',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          HashView(label: '付款人 (signer)', value: publication.signer),
          HashView(label: '区块哈希', value: publication.blockHash),
          // 严格分开展示无 0x 原格式的 signedTxHash 与 blobTxHash
          HashView(
            label: 'signedTxHash（内部付款）',
            value: publication.signedTxHash,
            expandFull: true,
          ),
          HashView(
            label: 'blobTxHash（完整交易）',
            value: publication.blobTxHash,
            expandFull: true,
          ),
          Text('数据来源：${publication.source}', style: const TextStyle(fontSize: 12)),
        ],
      ],
    );
  }
}
