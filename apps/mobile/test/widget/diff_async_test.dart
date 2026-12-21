import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;
import 'package:memo_anchor/app/ui_family.dart';
import 'package:memo_anchor/core/network/api_client.dart';
import 'package:memo_anchor/core/network/api_failure.dart';
import 'package:memo_anchor/core/providers.dart';
import 'package:memo_anchor/core/session/kv_store.dart';
import 'package:memo_anchor/core/session/session_controller.dart';
import 'package:memo_anchor/core/session/workspace_scope.dart';
import 'package:memo_anchor/data/models/proof_models.dart';
import 'package:memo_anchor/data/repositories/memory_repository.dart';
import 'package:memo_anchor/data/repositories/system_repository.dart';
import 'package:memo_anchor/features/history/diff_page.dart';
import 'package:memo_anchor/shared/ui/adaptive_icons.dart';
import 'package:memo_anchor/shared/widgets/diff_view.dart';
import 'package:memo_anchor/shared/widgets/error_panel.dart';

class _Session extends SessionController {
  _Session()
      : super(
          apiClient: ApiClient(),
          systemRepository: SystemRepository(ApiClient()),
          secureKvStore: MemorySecureKvStore(),
          prefsStore: MemoryPrefsStore(),
          defaultBaseUrl: 'http://localhost',
        );

  @override
  SessionState build() => const SessionState(
        baseUrl: 'http://localhost',
        workspaceEpoch: 1,
        scope: WorkspaceScope(owner: 'owner', agentId: 'personal'),
        workspaceKey: 'test',
      );
}

class _Repository extends MemoryRepository {
  _Repository() : super(ApiClient());

  final requests = <Completer<MemoryDiffModel>>[];

  @override
  Future<MemoryDiffModel> diff({
    required WorkspaceScope scope,
    required String workspaceKey,
    int? from,
    int? to,
  }) {
    final request = Completer<MemoryDiffModel>();
    requests.add(request);
    return request.future;
  }
}

MemoryDiffModel _diff(int version) => MemoryDiffModel.fromJson({
      'from': {'version': 0, 'status': 'empty'},
      'to': {'version': version, 'status': 'current'},
      'changes': <Map<String, dynamic>>[],
    });

const _failure = ApiFailure(
  code: 'DIFF_FAILED',
  message: 'Diff failed',
  userMessage: '对比失败',
);

Future<_Repository> _open(WidgetTester tester) async {
  final repository = _Repository();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        uiFamilyProvider.overrideWithValue(AppUiFamily.materialYou),
        prefsStoreProvider.overrideWithValue(MemoryPrefsStore()),
        sessionControllerProvider.overrideWith(_Session.new),
        memoryRepositoryProvider.overrideWithValue(repository),
      ],
      child: const MaterialApp(home: DiffPage()),
    ),
  );
  await tester.pump();
  expect(repository.requests, hasLength(1));
  return repository;
}

Future<void> _refresh(WidgetTester tester) async {
  await tester.tap(find.byIcon(AppIcons.refresh(AppUiFamily.materialYou)));
  await tester.pump();
}

void main() {
  for (final lateFailure in [false, true]) {
    testWidgets('旧请求晚到的${lateFailure ? '失败' : '成功'}不会覆盖最新对比结果', (tester) async {
      final repo = await _open(tester);
      await _refresh(tester);
      expect(repo.requests, hasLength(2));
      repo.requests[1].complete(_diff(2));
      await tester.pumpAndSettle();
      expect(find.text('Target Version (to): v2'), findsOneWidget);

      if (lateFailure) {
        repo.requests[0].completeError(_failure);
      } else {
        repo.requests[0].complete(_diff(1));
      }
      await tester.pumpAndSettle();
      expect(find.text('Target Version (to): v2'), findsOneWidget);
      expect(find.byType(ErrorPanel), findsNothing);
    });
  }

  testWidgets('刷新失败清空上次结果，旧请求晚到的成功也不能恢复差异', (tester) async {
    final repo = await _open(tester);
    repo.requests.first.complete(_diff(1));
    await tester.pumpAndSettle();
    expect(find.byType(DiffView), findsOneWidget);

    await _refresh(tester);
    await _refresh(tester);
    expect(repo.requests, hasLength(3));
    repo.requests[2].completeError(_failure);
    await tester.pumpAndSettle();
    expect(find.byType(ErrorPanel), findsOneWidget);
    expect(find.byType(DiffView), findsNothing);
    expect(find.text('Target Version (to): v1'), findsNothing);

    repo.requests[1].complete(_diff(2));
    await tester.pumpAndSettle();
    expect(find.byType(ErrorPanel), findsOneWidget);
    expect(find.byType(DiffView), findsNothing);
    expect(find.text('Target Version (to): v2'), findsNothing);
  });
}
