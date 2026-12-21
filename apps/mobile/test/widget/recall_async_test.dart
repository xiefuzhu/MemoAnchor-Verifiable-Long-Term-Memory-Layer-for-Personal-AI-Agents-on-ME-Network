import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as material;
import 'package:memo_anchor/app/ui_family.dart';
import 'package:memo_anchor/core/network/api_failure.dart';
import 'package:memo_anchor/core/providers.dart';
import 'package:memo_anchor/core/session/capability_policy.dart';
import 'package:memo_anchor/core/session/kv_store.dart';
import 'package:memo_anchor/core/session/session_controller.dart';
import 'package:memo_anchor/core/session/workspace_scope.dart';
import 'package:memo_anchor/data/models/common_models.dart';
import 'package:memo_anchor/data/models/proof_models.dart';
import 'package:memo_anchor/data/repositories/memory_repository.dart';
import 'package:memo_anchor/data/repositories/recall_repository.dart';
import 'package:memo_anchor/features/memory/memory_controller.dart';
import 'package:memo_anchor/features/recall/recall_page.dart';
import 'package:memo_anchor/shared/ui/adaptive_widgets.dart';

const _owner = '0x1111111111111111111111111111111111111111';
const _health = HealthModel(
  mode: 'local',
  chainId: 31337,
  registry: _owner,
  agentId: 'personal',
  recall: 'text',
  demoOwner: _owner,
);

RecallModel _hits(List<int> versions) => RecallModel.fromJson({
  'hits': [
    for (final v in versions)
      {
        'note': {'id': 'same', 'title': '版本$v', 'body': '正文$v'},
        'version': v,
        'proof': {'root': 'root$v', 'txHash': 'tx$v'},
      },
  ],
});

class _Repositories extends Fake implements RecallRepository, MemoryRepository {
  final searches = <Completer<RecallModel>>[];
  final checks = <Completer<VerificationModel>>[];
  final submitted = <(int, String)>[];

  @override
  Future<RecallModel> search({
    required WorkspaceScope scope,
    required String workspaceKey,
    required String query,
    int? version,
    bool? includeProof,
  }) {
    final pending = Completer<RecallModel>();
    searches.add(pending);
    return pending.future;
  }

  @override
  Future<VerificationModel> verify({
    required WorkspaceScope scope,
    required String workspaceKey,
    required int version,
    List<NoteModel>? notes,
    NoteProofModel? proof,
  }) {
    submitted.add((version, notes!.single.body));
    final pending = Completer<VerificationModel>();
    checks.add(pending);
    return pending.future;
  }

  void finish(int index, String status) {
    final version = submitted[index].$1;
    checks[index].complete(
      VerificationModel.fromJson({
        'status': status,
        'version': version,
        'root': 'root$version',
      }),
    );
  }

  @override
  Future<AgentRunResult> runAgent({
    required WorkspaceScope scope,
    required String workspaceKey,
    required String query,
    bool? includeProof,
  }) async => AgentRunResult(
    recall: _hits([]),
    action: ActionModel.fromJson({
      'id': 'receipt',
      'digest': 'digest',
      'tool': 'recall',
      'version': 2,
      'root': '0xAB',
      'status': 'local',
    }),
  );
}

class _Memory extends MemoryController {
  @override
  WorkspaceMemoryState build() => const WorkspaceMemoryState();

  @override
  Future<void> loadWorkspace() async => updateSnapshots([]);

  void failRefresh() {
    state = state.copyWith(
      error: const ApiFailure(
        code: 'REFRESH', message: 'failed', userMessage: '刷新失败',
      ),
    );
  }

  void updateSnapshots(
    List<Map<String, dynamic>> snapshots, {
    List<Map<String, dynamic>> actions = const [],
  }) {
    state = WorkspaceMemoryState(
      memory: MemoryModel.fromJson({
        'head': 3,
        'dirty': true,
        'candidate': {'version': 2, 'root': '0xAB'},
        'snapshots': snapshots,
        'actions': actions,
      }),
    );
  }
}

Future<_Repositories> _pump(WidgetTester tester, _Memory memory) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const material.Size(1100, 2000);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final repo = _Repositories();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        uiFamilyProvider.overrideWithValue(AppUiFamily.materialYou),
        prefsStoreProvider.overrideWithValue(MemoryPrefsStore()),
        sessionControllerProvider.overrideWithBuild(
          (ref, notifier) => SessionState(
            baseUrl: 'http://localhost',
            workspaceEpoch: 1,
            health: _health,
            policy: CapabilityPolicy.fromHealth(_health),
            scope: const WorkspaceScope(owner: _owner, agentId: 'personal'),
            workspaceKey: 'test',
          ),
        ),
        memoryControllerProvider.overrideWith(() => memory),
        memoryRepositoryProvider.overrideWithValue(repo),
        recallRepositoryProvider.overrideWithValue(repo),
      ],
      child: const material.MaterialApp(home: RecallPage()),
    ),
  );
  await tester.enterText(find.byType(material.EditableText), '旅行偏好');
  await tester.pump();
  return repo;
}

Future<_Repositories> _search(WidgetTester tester, List<int> versions) async {
  final repo = await _pump(tester, _Memory());
  await tester.tap(find.byType(material.Switch).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Read-Only Search'));
  repo.searches.single.complete(_hits(versions));
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets('同一 noteId 的两个版本独立核验，逆序返回互不覆盖', (tester) async {
    final repo = await _search(tester, [1, 2]);
    final verify = find.text('Verify Note Independently');
    await tester.tap(verify.first);
    await tester.tap(verify.last);
    expect(repo.submitted, [(1, '正文1'), (2, '正文2')]);
    repo.finish(1, 'current');
    await tester.pumpAndSettle();
    expect(find.text('Verified Current'), findsOneWidget);
    repo.finish(0, 'historical');
    await tester.pumpAndSettle();
    expect(find.text('Historical Intact (Newer Exists)'), findsOneWidget);
    expect(find.text('Verified Current'), findsOneWidget);
  });

  testWidgets('篡改核验只显示最新响应，原件独立返回', (tester) async {
    final repo = await _search(tester, [1]);
    final tamper = find.text('Simulate Tamper (+1 Space)');
    await tester.tap(tamper);
    await tester.tap(tamper);
    await tester.tap(find.text('Verify Note Independently'));
    expect(repo.submitted, [(1, '正文1 '), (1, '正文1 '), (1, '正文1')]);
    repo.finish(1, 'mismatch');
    repo.finish(2, 'current');
    await tester.pumpAndSettle();
    repo.finish(0, 'unavailable');
    await tester.pumpAndSettle();
    expect(find.text('Tampered Copy Check: mismatch'), findsOneWidget);
    expect(find.text('Verified Current'), findsOneWidget);
  });

  testWidgets('新搜索立即移除旧结果，旧按钮、成功和错误回调均失效', (tester) async {
    final repo = await _search(tester, [1]);
    final verify = find.text('Verify Note Independently');
    final oldButton = tester.widget<AppPrimaryButton>(
      find.widgetWithText(AppPrimaryButton, 'Verify Note Independently'),
    );
    await tester.tap(verify);
    await tester.tap(find.text('Simulate Tamper (+1 Space)'));
    await tester.tap(find.text('Read-Only Search'));
    oldButton.onPressed!();
    await tester.pump();
    expect(verify, findsNothing);
    expect(repo.checks, hasLength(2));
    repo.searches.last.complete(_hits([2]));
    await tester.pumpAndSettle();
    expect(find.text('版本2'), findsOneWidget);
    repo.finish(0, 'historical');
    repo.checks[1].completeError(
      const ApiFailure(code: 'OLD', message: 'old', userMessage: '过期错误'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Original Note Check: '), findsNothing);
    expect(find.text('过期错误'), findsNothing);
  });

  testWidgets('草稿候选、错版、错根及未签名快照均不能锚定，匹配后保留入口', (tester) async {
    final memory = _Memory();
    await _pump(tester, memory);
    await tester.tap(find.byType(material.Switch).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Run & Record Action'));
    await tester.pumpAndSettle();
    final anchor = find.text('Anchor Receipt');
    expect(find.text('View Receipt Details'), findsOneWidget);
    expect(anchor, findsNothing);
    const signed = {
      'version': 2,
      'root': '0xab',
      'status': 'historical',
      'txHash': 'tx',
    };
    for (final invalid in [
      {...signed, 'version': 1},
      {...signed, 'root': '0xcd'},
      {...signed, 'txHash': ''},
      {...signed, 'status': 'mismatch'},
    ]) {
      memory.updateSnapshots([invalid]);
      await tester.pumpAndSettle();
      expect(anchor, findsNothing);
      expect(find.text('View Receipt Details'), findsOneWidget);
    }
    const local = {
      'id': 'receipt',
      'digest': 'digest',
      'tool': 'recall',
      'version': 2,
      'root': '0xAB',
      'status': 'local',
    };
    memory.updateSnapshots([signed]);
    await tester.pumpAndSettle();
    expect(anchor, findsOneWidget);
    memory.updateSnapshots(
      [signed],
      actions: [
        {...local, 'id': 'other', 'status': 'verified', 'txHash': 'other-tx'},
        local,
      ],
    );
    await tester.pumpAndSettle();
    expect(anchor, findsOneWidget);
    final staleButton = tester.widget<AppPrimaryButton>(
      find.widgetWithText(AppPrimaryButton, 'Anchor Receipt'),
    );
    memory.failRefresh();
    staleButton.onPressed!();
    await tester.pumpAndSettle();
    expect(anchor, findsNothing);
    expect(find.text('View Receipt Details'), findsOneWidget);
    memory.updateSnapshots([signed], actions: [local]);
    await tester.pumpAndSettle();
    expect(anchor, findsOneWidget);
    final oldButton = tester.widget<AppPrimaryButton>(
      find.widgetWithText(AppPrimaryButton, 'Anchor Receipt'),
    );
    expect(oldButton.onPressed, isNotNull);

    // 工作区已更新但页面还没重建，此时旧回调也不能发起交易。
    memory.updateSnapshots(
      [signed],
      actions: [
        {...local, 'id': 'other'},
        {...local, 'status': 'verified', 'txHash': 'anchor-tx'},
      ],
    );
    oldButton.onPressed!();
    await tester.pumpAndSettle();
    expect(anchor, findsNothing);
    expect(find.text('View Receipt Details'), findsOneWidget);
    expect(find.textContaining('stored locally (local)'), findsNothing);
    oldButton.onPressed!();
    expect(tester.takeException(), isNull);
  });
}
