import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/ui_family.dart';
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

/// `/diff` 版本对比页（GET /memory/diff）
class DiffPage extends ConsumerStatefulWidget {
  const DiffPage({
    super.key,
    this.initialFrom,
    this.initialTo,
  });

  final int? initialFrom;
  final int? initialTo;

  @override
  ConsumerState<DiffPage> createState() => _DiffPageState();
}

class _DiffPageState extends ConsumerState<DiffPage> {
  int? _from;
  int? _to;
  bool _loading = true;
  ApiFailure? _error;
  MemoryDiffModel? _diff;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _from = widget.initialFrom;
    _to = widget.initialTo;
    Future<void>.microtask(_load);
  }

  Future<void> _load() async {
    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    if (scope == null || key == null) return;

    final requestId = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
      _diff = null;
    });
    try {
      final res = await ref.read(memoryRepositoryProvider).diff(
            scope: scope,
            workspaceKey: key,
            from: _from,
            to: _to,
          );
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _diff = res;
        _loading = false;
      });
    } on ApiFailure catch (e) {
      if (!mounted || requestId != _requestId || e.isCancelled) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(uiFamilyProvider);
    final memory = ref.watch(memoryControllerProvider).memory;
    final snapshots = memory?.snapshots ?? const <SnapshotModel>[];

    return AppPageScaffold(
      title: '版本差异对比',
      subtitle: '对比两端版本或当前草稿（差异本身不代表可信状态，可信状态单独读取）',
      showBack: true,
      actions: <Widget>[
        AppIconButton(
          icon: AppIcons.refresh(ui),
          tooltip: '重新对比',
          onPressed: _load,
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: AppDropdown<int?>(
                        label: '起始 (from)',
                        value: _from,
                        items: <int?>[
                          null,
                          0,
                          ...snapshots.map((s) => s.version),
                        ],
                        labelBuilder: (v) {
                          if (v == null) return '自动';
                          if (v == 0) return '空集 (v0)';
                          return 'v$v';
                        },
                        onChanged: (v) {
                          setState(() => _from = v);
                          _load();
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AppDropdown<int?>(
                        label: '终点 (to)',
                        value: _to,
                        items: <int?>[
                          null,
                          ...snapshots.map((s) => s.version),
                        ],
                        labelBuilder: (v) => v == null
                            ? (memory?.dirty == true ? '当前草稿' : '自动')
                            : 'v$v',
                        onChanged: (v) {
                          setState(() => _to = v);
                          _load();
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (_error != null) ErrorPanel(failure: _error!, onRetry: _load),
          if (_loading)
            const AppProgress(label: '正在计算版本差异…')
          else if (_diff != null) ...<Widget>[
            _RevisionCard(title: '起始版本 (from)', rev: _diff!.from),
            const SizedBox(height: 10),
            _RevisionCard(title: '目标版本 (to)', rev: _diff!.to),
            const SizedBox(height: 16),
            DiffView(
              changes: _diff!.changes,
              emptyHint: '两端笔记内容完全一致（0 项变化），请注意两端版本号与版本根仍各自独立。',
            ),
          ],
        ],
      ),
    );
  }
}

class _RevisionCard extends StatelessWidget {
  const _RevisionCard({required this.title, required this.rev});

  final String title;
  final RevisionModel rev;

  @override
  Widget build(BuildContext context) {
    final versionLabel = rev.version == null
        ? '未存证草稿'
        : rev.version == 0
            ? '空集 (v0)'
            : 'v${rev.version}';

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                '$title：$versionLabel',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              StatusBadge(status: rev.status),
              if (rev.restoredFrom != null)
                AppChip(label: '恢复自 v${rev.restoredFrom}'),
            ],
          ),
          const SizedBox(height: 6),
          if (rev.root != null && rev.root!.isNotEmpty)
            HashView(label: '根 (Root)', value: rev.root!, expandFull: true)
          else
            const Text('根：暂无（草稿尚未整理候选根或为空集）', style: TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}
