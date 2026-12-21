import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as material;
import 'package:memo_anchor/app/ui_family.dart';
import 'package:memo_anchor/core/network/api_client.dart';
import 'package:memo_anchor/core/network/api_failure.dart';
import 'package:memo_anchor/core/providers.dart';
import 'package:memo_anchor/core/session/capability_policy.dart';
import 'package:memo_anchor/core/session/kv_store.dart';
import 'package:memo_anchor/core/session/session_controller.dart';
import 'package:memo_anchor/data/models/common_models.dart';
import 'package:memo_anchor/data/models/proof_models.dart';
import 'package:memo_anchor/data/repositories/system_repository.dart';
import 'package:memo_anchor/features/memory/memory_controller.dart';
import 'package:memo_anchor/features/memory/note_edit_page.dart';
import 'package:memo_anchor/features/memory/remember_page.dart';
import 'package:memo_anchor/shared/ui/adaptive_widgets.dart';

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
  SessionState build() => SessionState(
    baseUrl: defaultBaseUrl,
    workspaceEpoch: 1,
    policy: CapabilityPolicy.fromHealth(
      const HealthModel(
        mode: 'me',
        chainId: 400,
        registry: '0x1111111111111111111111111111111111111111',
        agentId: 'personal',
        recall: 'model',
      ),
      isAuthenticated: true,
    ),
  );
}

// 模拟控制器已经解除 isSaving，但刷新工作区的 Future 尚未完成。
class _Memory extends MemoryController {
  final notes = <NoteInput>[];
  final saves = <Completer<MemoryModel?>>[];
  final texts = <String>[];
  final requests = <Completer<RememberedResult?>>[];
  final refreshes = <Completer<bool>>[];
  bool delayRefresh = false;

  @override
  Future<void> loadWorkspace() async {
    state = state.copyWith(isLoading: true, clearError: true);
    refreshes.add(Completer<bool>());
    final success = await refreshes.last.future;
    state = state.copyWith(
      isLoading: false,
      error: success
          ? null
          : const ApiFailure(
              code: 'REFRESH_FAILED',
              message: 'refresh failed',
              userMessage: '刷新失败',
            ),
    );
  }

  @override
  WorkspaceMemoryState build() => WorkspaceMemoryState(
    memory: MemoryModel.fromJson({
      'notes': [
        {'id': 'n1', 'title': '旅行', 'body': '高铁'},
      ],
    }),
  );

  @override
  Future<MemoryModel?> saveNote(NoteInput input) {
    notes.add(input);
    saves.add(Completer<MemoryModel?>());
    return saves.last.future;
  }

  @override
  Future<RememberedResult?> remember(String text) async {
    state = state.copyWith(clearError: true);
    texts.add(text);
    requests.add(Completer<RememberedResult?>());
    final result = await requests.last.future;
    if (result is RememberedSaved && delayRefresh) {
      await loadWorkspace();
    }
    if (result == null) {
      state = state.copyWith(
        error: const ApiFailure(
          code: 'FAILED',
          message: 'failed',
          userMessage: '写入失败',
        ),
      );
    }
    return result;
  }
}

Future<_Memory> _open(WidgetTester tester, Widget page) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1000, 1600);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final memory = _Memory();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        uiFamilyProvider.overrideWithValue(AppUiFamily.materialYou),
        prefsStoreProvider.overrideWithValue(MemoryPrefsStore()),
        sessionControllerProvider.overrideWith(_Session.new),
        memoryControllerProvider.overrideWith(() => memory),
      ],
      child: material.MaterialApp(home: page),
    ),
  );
  return memory;
}

RememberedResult _saved() => RememberedResult.fromJson({
  'outcome': 'saved',
  'action': {'id': 'receipt'},
  'candidate': {'root': 'root', 'version': 2},
});

void _expectNoResult() {
  expect(find.textContaining('Saved to local draft'), findsNothing);
  expect(find.text('Confirm Snapshot & Sign'), findsNothing);
  expect(find.text('View Receipt Details'), findsNothing);
  expect(find.text('View Version Diff'), findsNothing);
}

void main() {
  testWidgets('保存期间锁定正文、标签和关联，连点只提交一次，失败后保留编辑', (tester) async {
    final memory = await _open(tester, const NoteEditPage());
    final fields = find.byType(AppTextField);
    await tester.enterText(fields.at(0), '偏好');
    await tester.enterText(fields.at(1), '直达');
    await tester.enterText(fields.at(2), '出行');
    await tester.tap(find.text('Add'));
    await tester.pump();
    await tester.tap(find.text('旅行 (n1)'));
    await tester.pump();
    final save = find.text('Save to Working Copy');
    await tester.tap(save);
    await tester.tap(save);
    await tester.pump();
    expect(memory.notes, hasLength(1));
    expect(
      tester.widgetList<AppTextField>(fields).map((f) => f.enabled),
      everyElement(isFalse),
    );
    final chips = tester.widgetList<AppChip>(find.byType(AppChip));
    expect(chips.singleWhere((c) => c.label == '#出行').onDeleted, isNull);
    expect(chips.singleWhere((c) => c.label == '旅行 (n1)').onTap, isNull);
    for (final label in ['Add', 'Clear All Tags', 'Cancel']) {
      expect(
        tester
            .widget<AppSecondaryButton>(
              find.widgetWithText(AppSecondaryButton, label),
            )
            .onPressed,
        isNull,
      );
    }
    await tester.tap(save);
    expect(memory.notes, hasLength(1));
    memory.saves.single.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('直达'), findsOneWidget);
    expect(find.text('#出行'), findsOneWidget);
    await tester.enterText(fields.at(1), '直达高铁');
    await tester.tap(find.text('Clear All Tags'));
    await tester.pump();
    await tester.tap(find.text('旅行 (n1)'));
    await tester.pump();
    await tester.tap(save);
    expect(memory.notes.first.body, '直达');
    expect(memory.notes.first.tags, ['出行']);
    expect(memory.notes.first.links, ['n1']);
    expect(memory.notes.last.body, '直达高铁');
    expect(memory.notes.last.tags, isEmpty);
    expect(memory.notes.last.links, isEmpty);
    memory.saves.last.complete(null);
    await tester.pumpAndSettle();
  });

  testWidgets('同一原话再次提交立即撤下成功和签名操作，失败后可重试', (tester) async {
    final memory = await _open(tester, const RememberPage());
    await tester.enterText(find.byType(AppTextField), ' 原话 ');
    final submit = find.text('Extract & Save to Draft');
    await tester.tap(submit);
    await tester.tap(submit);
    expect(memory.texts, [' 原话 ']);
    memory.requests.single.complete(_saved());
    await tester.pumpAndSettle();
    expect(find.text('Confirm Snapshot & Sign'), findsOneWidget);
    await tester.tap(submit);
    await tester.pump();
    _expectNoResult();
    memory.requests.last.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('Action Not Completed'), findsOneWidget);
    _expectNoResult();
    await tester.tap(find.text('Retry'));
    memory.requests.last.complete(const RememberedUnchanged());
    await tester.pumpAndSettle();
    expect(find.text('No memory update needed (unchanged)'), findsOneWidget);
    _expectNoResult();
  });

  testWidgets('写入后刷新失败保留回执，重试只刷新，刷新成功后才允许签名', (tester) async {
    final memory = await _open(tester, const RememberPage());
    memory.delayRefresh = true;
    await tester.enterText(find.byType(AppTextField), '偏好');
    final submit = find.text('Extract & Save to Draft');
    await tester.tap(submit);
    memory.requests.single.complete(_saved());
    await tester.pump();
    memory.refreshes.single.complete(false);
    await tester.pumpAndSettle();

    final retry = find.text('Retry Refresh');
    for (final succeeds in [false, true]) {
      expect(
        find.text('Saved to local draft — workspace refresh failed'),
        findsOneWidget,
      );
      expect(find.text('View Receipt Details'), findsOneWidget);
      expect(find.text('Confirm Snapshot & Sign'), findsNothing);
      expect(find.text('Retry'), findsNothing);
      await tester.tap(submit);
      await tester.tap(retry);
      await tester.tap(retry);
      await tester.pump();
      expect(memory.texts, ['偏好']);
      expect(memory.refreshes, hasLength(succeeds ? 3 : 2));
      expect(find.text('Confirm Snapshot & Sign'), findsNothing);
      expect(find.text('View Receipt Details'), findsOneWidget);
      memory.refreshes.last.complete(succeeds);
      await tester.pumpAndSettle();
    }
    expect(retry, findsNothing);
    expect(find.text('Confirm Snapshot & Sign'), findsOneWidget);
    expect(memory.requests, hasLength(1));
  });

  testWidgets('输入变化清除成功结果，改回原文也不接受旧请求的签名操作', (tester) async {
    final memory = await _open(tester, const RememberPage());
    final field = find.byType(AppTextField);
    final submit = find.text('Extract & Save to Draft');
    await tester.enterText(field, '原文');
    await tester.tap(submit);
    memory.requests.single.complete(_saved());
    await tester.pumpAndSettle();
    expect(find.text('Confirm Snapshot & Sign'), findsOneWidget);
    await tester.enterText(field, ' ');
    await tester.pump();
    _expectNoResult();
    await tester.tap(submit);
    await tester.pump();
    expect(memory.requests, hasLength(1));
    expect(find.textContaining('cannot be blank'), findsOneWidget);
    await tester.enterText(field, '新原话');
    await tester.pump();
    await tester.tap(submit);
    await tester.pump();
    await tester.enterText(field, '编辑中');
    await tester.enterText(field, '新原话');
    memory.requests.last.complete(_saved());
    await tester.pumpAndSettle();
    _expectNoResult();
    expect(find.text('新原话'), findsOneWidget);
    expect(memory.texts, ['原文', '新原话']);
  });
}
