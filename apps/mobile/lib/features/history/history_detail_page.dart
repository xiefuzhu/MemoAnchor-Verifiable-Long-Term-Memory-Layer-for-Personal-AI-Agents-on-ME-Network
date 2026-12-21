import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/ui_family.dart';
import '../../core/i18n/app_locale.dart';
import '../../core/network/api_failure.dart';
import '../../core/providers.dart';
import '../../data/models/common_models.dart';
import '../../data/models/proof_models.dart';
import '../../shared/ui/adaptive_icons.dart';
import '../../shared/ui/adaptive_widgets.dart';
import '../../shared/widgets/diff_view.dart';
import '../../shared/widgets/error_panel.dart';
import '../../shared/widgets/hash_view.dart';
import '../../shared/widgets/status_badge.dart';
import '../memory/memory_controller.dart';

/// `/history/:version` 历史版本只读详情页
/// 独立持有状态，绝不覆盖当前编辑草稿；支持原版核验、篡改副本演练与恢复到工作副本。
class HistoryDetailPage extends ConsumerStatefulWidget {
  const HistoryDetailPage({super.key, required this.version});

  final int version;

  @override
  ConsumerState<HistoryDetailPage> createState() => _HistoryDetailPageState();
}

class _HistoryDetailPageState extends ConsumerState<HistoryDetailPage> {
  MemoryModel? _historicalMemory;
  bool _loading = true;
  bool _verifying = false;
  bool _restoring = false;
  ApiFailure? _error;
  VerificationModel? _archiveVerification;
  VerificationModel? _tamperVerification;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_load);
  }

  Future<void> _load() async {
    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    if (scope == null || key == null) return;

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ref.read(memoryRepositoryProvider).loadMemory(
            scope: scope,
            workspaceKey: key,
            version: widget.version,
          );
      if (!mounted) return;
      setState(() {
        _historicalMemory = data;
        _loading = false;
      });
    } on ApiFailure catch (e) {
      if (!mounted || e.isCancelled) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _verifyArchive() async {
    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    if (scope == null || key == null) return;

    setState(() {
      _verifying = true;
      _error = null;
    });
    try {
      final res = await ref.read(memoryRepositoryProvider).verify(
            scope: scope,
            workspaceKey: key,
            version: widget.version,
          );
      if (!mounted) return;
      setState(() {
        _archiveVerification = res;
        _verifying = false;
      });
    } on ApiFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _verifying = false;
      });
    }
  }

  /// 深拷贝副本并仅给第一条笔记正文追加一个空格，演示核验告警（绝不改原件，绝不调编辑接口）。
  Future<void> _verifyTamperedCopy() async {
    final hist = _historicalMemory;
    if (hist == null || hist.notes.isEmpty) return;

    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    if (scope == null || key == null) return;

    final tamperedNotes = List<NoteModel>.from(hist.notes);
    tamperedNotes[0] =
        tamperedNotes[0].tamperedCopyWith(body: '${tamperedNotes[0].body} ');

    setState(() {
      _verifying = true;
      _error = null;
    });
    try {
      final res = await ref.read(memoryRepositoryProvider).verify(
            scope: scope,
            workspaceKey: key,
            version: widget.version,
            notes: tamperedNotes,
          );
      if (!mounted) return;
      setState(() {
        _tamperVerification = res;
        _verifying = false;
      });
    } on ApiFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _verifying = false;
      });
    }
  }

  Future<void> _confirmAndRestore() async {
    final ui = ref.read(uiFamilyProvider);
    final currentMem = ref.read(memoryControllerProvider).memory;
    final draftHint = currentMem?.dirty == true
        ? tr(
            'Your working copy has unsaved edits. Restoring will replace the unsigned draft (all signed on-chain snapshots remain intact).',
            '当前工作副本存在未存证草稿，恢复操作将覆盖当前未签名草稿（已签名历史快照不受影响，仍完整保留）。',
          )
        : tr(
            'This restores v${widget.version} into your local working copy without altering existing on-chain history.',
            '将把版本 v${widget.version} 的内容恢复为当前工作副本（不会修改链上已有历史版本）。',
          );

    final ok = await showAppConfirmDialog(
      context: context,
      ui: ui,
      title: tr('Restore v${widget.version} to Working Copy?', '恢复版本 v${widget.version} 到工作副本？'),
      message: tr(
        '$draftHint\n\nSign a new snapshot afterward to anchor the restored state as a new version.',
        '$draftHint\n\n恢复后需要你再次确认快照签名才会生成新版本。',
      ),
      confirmLabel: tr('Restore to Draft', '确认恢复到草稿'),
      cancelLabel: tr('Cancel', '取消'),
      isDanger: true,
    );
    if (!ok || !mounted) return;

    setState(() => _restoring = true);
    final updated = await ref
        .read(memoryControllerProvider.notifier)
        .rollbackToVersion(widget.version);
    if (!mounted) return;
    setState(() => _restoring = false);

    if (updated != null) {
      showAppToast(
        context,
        ui,
        tr(
          'Restored v${widget.version} into working copy (unanchored). Confirm snapshot on Home to create a new version.',
          '已恢复 v${widget.version} 到工作副本（尚未存证），可前往首页确认快照生成新版本。',
        ),
        severity: AppBannerSeverity.success,
      );
      context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(uiFamilyProvider);
    final l = ref.watch(appLocaleProvider);
    final policy = ref.watch(sessionControllerProvider).policy;
    final currentWorkspace = ref.watch(memoryControllerProvider).memory;
    final hist = _historicalMemory;
    SnapshotModel? snap;
    if (hist != null) {
      for (final s in hist.snapshots) {
        if (s.version == widget.version) {
          snap = s;
          break;
        }
      }
    }

    return AppPageScaffold(
      title: l.tr('Snapshot v${widget.version} (Read-Only)', '历史快照 v${widget.version}（只读）'),
      subtitle: snap != null ? formatLocalTime(snap.createdAt) : null,
      showBack: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (_error != null) ...<Widget>[
            ErrorPanel(failure: _error!, onRetry: _load),
            const SizedBox(height: 12),
          ],
          if (_loading)
            AppProgress(label: l.tr('Loading historical version…', '正在读取历史版本…'))
          else if (hist != null) ...<Widget>[
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Text(
                        l.tr('Snapshot v${widget.version} · ${hist.notes.length} notes', '快照 v${widget.version} · ${hist.notes.length} 条笔记'),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (snap != null)
                        StatusBadge(
                          status: snap.status,
                          isMock: policy?.isMock == true,
                        ),
                      if (snap != null && snap.restoredFrom != null)
                        AppChip(
                          label: l.tr(
                            'Restored from v${snap.restoredFrom}',
                            '恢复自 v${snap.restoredFrom}',
                          ),
                        ),
                    ],
                  ),
                  if (snap != null) ...<Widget>[
                    const SizedBox(height: 8),
                    HashView(label: l.tr('Root', '版本根 (Root)'), value: snap.root, expandFull: true),
                    HashView(label: l.tr('Parent Root', '父根 (Parent)'), value: snap.parentRoot),
                    HashView(label: l.tr('Tx Hash', '交易哈希 (Tx)'), value: snap.txHash, expandFull: true),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      if (policy?.canVerify == true)
                        AppPrimaryButton(
                          label: l.tr('Verify Archive', '核验原版存档'),
                          icon: AppIcons.verify(ui),
                          loading: _verifying,
                          onPressed: _verifyArchive,
                        ),
                      if (policy?.canVerify == true && hist.notes.isNotEmpty)
                        AppDangerButton(
                          label: l.tr('Simulate Tamper (+1 Space)', '篡改副本演练（首条正文加空格）'),
                          icon: AppIcons.warning(ui),
                          onPressed: _verifying ? null : _verifyTamperedCopy,
                        ),
                      if (policy?.canRollback == true &&
                          policy!.canRunChainDependentAction(hist.head))
                        AppSecondaryButton(
                          label: l.tr('Restore to Working Copy', '恢复此版本到工作副本'),
                          icon: AppIcons.restore(ui),
                          onPressed: _restoring ? null : _confirmAndRestore,
                        ),
                    ],
                  ),
                ],
              ),
            ),

            if (_archiveVerification != null) ...<Widget>[
              const SizedBox(height: 12),
              AppBanner(
                title: l.tr(
                  'Archive Verification: ${_archiveVerification!.status}',
                  '原版存档核验结果：${_archiveVerification!.status}',
                ),
                content: _archiveVerification!.status == 'current'
                    ? (currentWorkspace?.dirty == true
                        ? l.tr(
                            'Signed version matches on-chain root. Note: local unanchored draft is not verified.',
                            '当前签名版内容匹配。注意：本机另有未存证草稿，草稿本身未核验。',
                          )
                        : l.tr(
                            'Signed version matches the on-chain Merkle root exactly.',
                            '当前签名版内容与链上版本根完全匹配。',
                          ))
                    : _archiveVerification!.status == 'historical'
                        ? l.tr(
                            'Historical archive is intact and untampered (newer head=v${_archiveVerification!.head} exists).',
                            '该历史版本完整无篡改，当前链上已存在更新版本（head=v${_archiveVerification!.head}）。',
                          )
                        : _archiveVerification!.status == 'mismatch'
                            ? l.tr(
                                'Archive content does not match the on-chain root.',
                                '存档内容与链上根不符，请检查数据完整性。',
                              )
                            : l.tr(
                                'Unable to reach on-chain RPC right now. Local data preserved; retry later.',
                                '当前暂无法连接链上核验，已保留本地数据，请稍后重试。',
                              ),
                severity: switch (_archiveVerification!.status) {
                  'current' || 'historical' => AppBannerSeverity.success,
                  'mismatch' => AppBannerSeverity.error,
                  _ => AppBannerSeverity.warning,
                },
              ),
            ],

            if (_tamperVerification != null) ...<Widget>[
              const SizedBox(height: 12),
              AppBanner(
                title: l.tr(
                  'Tampered Copy Alert: ${_tamperVerification!.status}',
                  '篡改副本核验告警：${_tamperVerification!.status}',
                ),
                content: _tamperVerification!.status == 'mismatch'
                    ? l.tr(
                        'Appending a single space to the first note copy broke root verification. Original archive untouched.',
                        '仅对深拷贝副本中第一条笔记正文追加了一个空格，计算根与链上根不符，原件未受影响。',
                      )
                    : l.tr('Status: ${_tamperVerification!.status}', '返回状态：${_tamperVerification!.status}'),
                severity: _tamperVerification!.status == 'mismatch'
                    ? AppBannerSeverity.error
                    : AppBannerSeverity.warning,
              ),
              if (_tamperVerification!.changes != null &&
                  _tamperVerification!.changes!.isNotEmpty) ...<Widget>[
                const SizedBox(height: 10),
                DiffView(changes: _tamperVerification!.changes!),
              ],
            ],

            const SizedBox(height: 16),
            Text(
              l.tr(
                'Notes in This Version (${hist.notes.length}, Read-Only)',
                '该版本包含的笔记（${hist.notes.length} 条，只读）',
              ),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            ...hist.notes.map(
              (note) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  onTap: () => context.push(
                    '/memory/${note.id}',
                    extra: <String, dynamic>{
                      'note': note,
                      'siblings': hist.notes,
                      'version': widget.version,
                    },
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        note.title,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        note.body,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
