import '../../core/network/api_client.dart';
import '../../core/session/workspace_scope.dart';
import '../models/backup_models.dart';
import '../models/common_models.dart';
import '../models/proof_models.dart';

/// 记忆与版本接口（/memory, /memory/diff, /notes, /agent/remember, /verify, /rollback, /notes/export）
class MemoryRepository {
  MemoryRepository(this._client);

  final ApiClient _client;

  Future<MemoryModel> loadMemory({
    required WorkspaceScope scope,
    required String workspaceKey,
    int? version,
  }) async {
    final query = <String, dynamic>{
      'owner': scope.owner,
      'agentId': scope.agentId,
      'version': ?version,
    };
    final data = await _client.getJson(
      '/memory',
      queryParameters: query,
      workspaceKey: workspaceKey,
    );
    return MemoryModel.fromJson(data);
  }

  Future<MemoryDiffModel> diff({
    required WorkspaceScope scope,
    required String workspaceKey,
    int? from,
    int? to,
  }) async {
    final query = <String, dynamic>{
      'owner': scope.owner,
      'agentId': scope.agentId,
      'from': ?from,
      'to': ?to,
    };
    final data = await _client.getJson(
      '/memory/diff',
      queryParameters: query,
      workspaceKey: workspaceKey,
    );
    return MemoryDiffModel.fromJson(data);
  }

  Future<MemoryModel> saveNote({
    required WorkspaceScope scope,
    required String workspaceKey,
    required NoteInput note,
  }) async {
    final data = await _client.postJson(
      '/notes',
      body: <String, dynamic>{
        ...scope.toMap(),
        'note': note.toJson(),
      },
      workspaceKey: workspaceKey,
    );
    return MemoryModel.fromJson(data);
  }

  /// 自然语言写入：保留原文不 trim，超时适当放宽给模型调用。
  Future<RememberedResult> remember({
    required WorkspaceScope scope,
    required String workspaceKey,
    required String text,
  }) async {
    final data = await _client.postJson(
      '/agent/remember',
      body: <String, dynamic>{
        ...scope.toMap(),
        'text': text,
      },
      workspaceKey: workspaceKey,
      receiveTimeout: const Duration(seconds: 70),
    );
    return RememberedResult.fromJson(data);
  }

  /// 完整性核验：
  /// - 仅传 version：核对后端存档；
  /// - 传 notes：核对整份副本（严格保留原件 rawJson）；
  /// - 传单条 notes + proof：独立核验单条包含证明（可无需登录）。
  Future<VerificationModel> verify({
    required WorkspaceScope scope,
    required String workspaceKey,
    required int version,
    List<NoteModel>? notes,
    NoteProofModel? proof,
  }) async {
    final body = <String, dynamic>{
      ...scope.toMap(),
      'version': version,
      if (notes != null)
        'notes': notes.map((n) => n.toVerificationJson()).toList(growable: false),
      if (proof != null) 'proof': proof.toVerificationJson(),
    };
    final data = await _client.postJson(
      '/verify',
      body: body,
      workspaceKey: workspaceKey,
      attachAuth: proof == null,
    );
    return VerificationModel.fromJson(data);
  }

  Future<MemoryModel> rollback({
    required WorkspaceScope scope,
    required String workspaceKey,
    required int version,
  }) async {
    final data = await _client.postJson(
      '/rollback',
      body: <String, dynamic>{
        ...scope.toMap(),
        'version': version,
      },
      workspaceKey: workspaceKey,
    );
    return MemoryModel.fromJson(data);
  }

  Future<MarkdownExportModel> exportNotes({
    required WorkspaceScope scope,
    required String workspaceKey,
  }) async {
    final data = await _client.getJson(
      '/notes/export',
      queryParameters: scope.toMap(),
      workspaceKey: workspaceKey,
    );
    return MarkdownExportModel.fromJson(data);
  }
}
