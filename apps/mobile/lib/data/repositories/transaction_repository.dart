import '../../core/network/api_client.dart';
import '../../core/session/workspace_scope.dart';
import '../models/operation_models.dart';

/// 交易准备、发送、查询与确认接口（/snapshots, /actions/anchor, /operation, /dev/send, /confirm）
class TransactionRepository {
  TransactionRepository(this._client);

  final ApiClient _client;

  Future<PreparedModel> prepareSnapshot({
    required WorkspaceScope scope,
    required String workspaceKey,
  }) async {
    final data = await _client.postJson(
      '/snapshots',
      body: scope.toMap(),
      workspaceKey: workspaceKey,
    );
    return PreparedModel.fromJson(data);
  }

  Future<PreparedModel> prepareActionAnchor({
    required WorkspaceScope scope,
    required String workspaceKey,
    required String actionId,
  }) async {
    final data = await _client.postJson(
      '/actions/anchor',
      body: <String, dynamic>{
        ...scope.toMap(),
        'id': actionId,
      },
      workspaceKey: workspaceKey,
    );
    return PreparedModel.fromJson(data);
  }

  Future<OperationResult> getOperation({
    required WorkspaceScope scope,
    required String workspaceKey,
    required String operationId,
  }) async {
    final data = await _client.getJson(
      '/operation',
      queryParameters: <String, dynamic>{
        'owner': scope.owner,
        'agentId': scope.agentId,
        'operationId': operationId,
      },
      workspaceKey: workspaceKey,
    );
    return OperationResult.fromJson(data);
  }

  Future<String> devSend({
    required WorkspaceScope scope,
    required String workspaceKey,
    required String operationId,
  }) async {
    final data = await _client.postJson(
      '/dev/send',
      body: <String, dynamic>{
        ...scope.toMap(),
        'operationId': operationId,
      },
      workspaceKey: workspaceKey,
    );
    return data['txHash'] as String? ?? '';
  }

  Future<ConfirmationModel> confirm({
    required WorkspaceScope scope,
    required String workspaceKey,
    required String operationId,
    required String txHash,
  }) async {
    final data = await _client.postJson(
      '/confirm',
      body: <String, dynamic>{
        ...scope.toMap(),
        'operationId': operationId,
        'txHash': txHash,
      },
      workspaceKey: workspaceKey,
    );
    return ConfirmationModel.fromJson(data);
  }
}
