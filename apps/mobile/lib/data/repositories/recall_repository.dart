import '../../core/network/api_client.dart';
import '../../core/session/workspace_scope.dart';
import '../models/proof_models.dart';

/// 检索与记录操作接口（GET /recall、POST /agent/run）
class RecallRepository {
  RecallRepository(this._client);

  final ApiClient _client;

  /// 只读检索：GET 的 includeProof 必须传字符串 'true' 或 'false'。
  Future<RecallModel> search({
    required WorkspaceScope scope,
    required String workspaceKey,
    required String query,
    int? version,
    bool? includeProof,
  }) async {
    final params = <String, dynamic>{
      'owner': scope.owner,
      'agentId': scope.agentId,
      'q': query.trim(),
      'version': ?version,
      if (includeProof != null) 'includeProof': includeProof ? 'true' : 'false',
    };
    final data = await _client.getJson(
      '/recall',
      queryParameters: params,
      workspaceKey: workspaceKey,
      receiveTimeout: const Duration(seconds: 70),
    );
    return RecallModel.fromJson(data);
  }

  /// 记录一次操作：POST 的 includeProof 必须传布尔值。
  Future<AgentRunResult> runAgent({
    required WorkspaceScope scope,
    required String workspaceKey,
    required String query,
    bool? includeProof,
  }) async {
    final body = <String, dynamic>{
      ...scope.toMap(),
      'q': query.trim(),
      'includeProof': ?includeProof,
    };
    final data = await _client.postJson(
      '/agent/run',
      body: body,
      workspaceKey: workspaceKey,
      receiveTimeout: const Duration(seconds: 70),
    );
    return AgentRunResult.fromJson(data);
  }
}
