import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_failure.dart';
import '../../core/providers.dart';
import '../../data/models/common_models.dart';
import '../../data/models/proof_models.dart';

/// 当前工作副本记忆状态（与历史只读视图严格隔离，避免历史查看覆盖编辑副本）。
class WorkspaceMemoryState {
  const WorkspaceMemoryState({
    this.memory,
    this.draftDiff,
    this.isLoading = false,
    this.isSaving = false,
    this.error,
    this.workspaceKey,
  });

  final MemoryModel? memory;
  final MemoryDiffModel? draftDiff;
  final bool isLoading;
  final bool isSaving;
  final ApiFailure? error;
  final String? workspaceKey;

  WorkspaceMemoryState copyWith({
    MemoryModel? memory,
    bool clearMemory = false,
    MemoryDiffModel? draftDiff,
    bool clearDraftDiff = false,
    bool? isLoading,
    bool? isSaving,
    ApiFailure? error,
    bool clearError = false,
    String? workspaceKey,
  }) {
    return WorkspaceMemoryState(
      memory: clearMemory ? null : (memory ?? this.memory),
      draftDiff: clearDraftDiff ? null : (draftDiff ?? this.draftDiff),
      isLoading: isLoading ?? this.isLoading,
      isSaving: isSaving ?? this.isSaving,
      error: clearError ? null : (error ?? this.error),
      workspaceKey: workspaceKey ?? this.workspaceKey,
    );
  }
}

class MemoryController extends Notifier<WorkspaceMemoryState> {
  @override
  WorkspaceMemoryState build() {
    // 切换服务、工作区或退出登录时立刻清空可见笔记与差异，防止跨工作区串数据。
    ref.listen(
      sessionControllerProvider.select((s) => (s.workspaceEpoch, s.workspaceKey, s.isWorkspaceReady)),
      (prev, next) {
        if (prev?.$1 != next.$1 || prev?.$2 != next.$2 || !next.$3) {
          state = WorkspaceMemoryState(workspaceKey: next.$2);
          if (next.$3) {
            Future<void>.microtask(loadWorkspace);
          }
        }
      },
    );
    return const WorkspaceMemoryState();
  }

  /// 读取当前工作副本，若存在未存证草稿且服务支持 diff，则一并加载差异以精确统计变更条数。
  Future<void> loadWorkspace() async {
    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    final policy = session.policy;
    if (!session.isWorkspaceReady || scope == null || key == null || policy == null) {
      state = const WorkspaceMemoryState();
      return;
    }

    final expectedEpoch = session.workspaceEpoch;
    state = state.copyWith(isLoading: true, clearError: true, workspaceKey: key);

    try {
      final repo = ref.read(memoryRepositoryProvider);
      final memory = await repo.loadMemory(scope: scope, workspaceKey: key);

      if (ref.read(sessionControllerProvider).workspaceEpoch != expectedEpoch) {
        return;
      }

      MemoryDiffModel? diff;
      if (memory.dirty && policy.canDiff) {
        try {
          diff = await repo.diff(scope: scope, workspaceKey: key);
        } catch (_) {
          // 差异不可取时不影响主视图，仅展示“有未存证修改”
        }
      }

      if (ref.read(sessionControllerProvider).workspaceEpoch != expectedEpoch) {
        return;
      }

      state = WorkspaceMemoryState(
        memory: memory,
        draftDiff: diff,
        isLoading: false,
        workspaceKey: key,
      );
    } on ApiFailure catch (e) {
      if (e.isCancelled) return;
      if (ref.read(sessionControllerProvider).workspaceEpoch != expectedEpoch) {
        return;
      }
      state = state.copyWith(isLoading: false, error: e);
    }
  }

  /// 直接应用写入/恢复/导入返回的新 Memory，并按需刷新草稿差异。
  Future<void> applyMemory(MemoryModel memory) async {
    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    final policy = session.policy;

    state = state.copyWith(
      memory: memory,
      clearDraftDiff: true,
      clearError: true,
      isSaving: false,
    );

    if (memory.dirty &&
        policy != null &&
        policy.canDiff &&
        scope != null &&
        key != null) {
      try {
        final diff = await ref.read(memoryRepositoryProvider).diff(
              scope: scope,
              workspaceKey: key,
            );
        if (ref.read(sessionControllerProvider).workspaceKey == key) {
          state = state.copyWith(draftDiff: diff);
        }
      } catch (_) {}
    }
  }

  /// 手工保存笔记（防连点）。
  Future<MemoryModel?> saveNote(NoteInput input) async {
    if (state.isSaving) return null;
    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    if (scope == null || key == null) return null;

    state = state.copyWith(isSaving: true, clearError: true);
    try {
      final memory = await ref.read(memoryRepositoryProvider).saveNote(
            scope: scope,
            workspaceKey: key,
            note: input,
          );
      await applyMemory(memory);
      return memory;
    } on ApiFailure catch (e) {
      state = state.copyWith(isSaving: false, error: e);
      return null;
    }
  }

  /// 自然语言记住（POST /agent/remember），成功保存后刷新工作区。
  Future<RememberedResult?> remember(String text) async {
    if (state.isSaving) return null;
    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    if (scope == null || key == null) return null;

    state = state.copyWith(isSaving: true, clearError: true);
    try {
      final result = await ref.read(memoryRepositoryProvider).remember(
            scope: scope,
            workspaceKey: key,
            text: text,
          );
      state = state.copyWith(isSaving: false);
      if (result is RememberedSaved) {
        await loadWorkspace();
      }
      return result;
    } on ApiFailure catch (e) {
      state = state.copyWith(isSaving: false, error: e);
      return null;
    }
  }

  /// 恢复历史版本到工作副本（POST /rollback）。
  Future<MemoryModel?> rollbackToVersion(int version) async {
    if (state.isSaving) return null;
    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    if (scope == null || key == null) return null;

    state = state.copyWith(isSaving: true, clearError: true);
    try {
      final memory = await ref.read(memoryRepositoryProvider).rollback(
            scope: scope,
            workspaceKey: key,
            version: version,
          );
      await applyMemory(memory);
      return memory;
    } on ApiFailure catch (e) {
      state = state.copyWith(isSaving: false, error: e);
      return null;
    }
  }
}

final memoryControllerProvider =
    NotifierProvider<MemoryController, WorkspaceMemoryState>(
  MemoryController.new,
);
