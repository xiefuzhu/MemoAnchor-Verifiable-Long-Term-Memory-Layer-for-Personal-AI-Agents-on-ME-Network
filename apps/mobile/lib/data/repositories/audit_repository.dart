import '../../core/network/api_client.dart';
import '../../core/session/workspace_scope.dart';
import '../models/common_models.dart';
import '../models/operation_models.dart';

/// 操作审计、独立回执复验与 ME-DA 查询接口
class AuditRepository {
  AuditRepository(this._client);

  final ApiClient _client;

  Future<ActionModel> verifyAction({
    required WorkspaceScope scope,
    required String workspaceKey,
    required String actionId,
  }) async {
    final data = await _client.postJson(
      '/actions/verify',
      body: <String, dynamic>{
        ...scope.toMap(),
        'id': actionId,
      },
      workspaceKey: workspaceKey,
    );
    return ActionModel.fromJson(data);
  }

  Future<ToolReceiptModel> getReceipt({
    required WorkspaceScope scope,
    required String workspaceKey,
    required String actionId,
  }) async {
    final data = await _client.getJson(
      '/actions/receipt',
      queryParameters: <String, dynamic>{
        'owner': scope.owner,
        'agentId': scope.agentId,
        'id': actionId,
      },
      workspaceKey: workspaceKey,
    );
    return ToolReceiptModel.fromJson(data);
  }

  /// 独立复验可移植回执（无需登录；可选附带原始 input/output）。
  Future<ActionModel> verifyReceipt({
    required WorkspaceScope scope,
    required String workspaceKey,
    required ToolReceiptModel receipt,
    dynamic input,
    dynamic output,
  }) async {
    final body = <String, dynamic>{
      ...scope.toMap(),
      'receipt': receipt.toVerificationJson(),
      'input': ?input,
      'output': ?output,
    };
    final data = await _client.postJson(
      '/receipts/verify',
      body: body,
      workspaceKey: workspaceKey,
      attachAuth: false,
    );
    return ActionModel.fromJson(data);
  }

  /// 查询 ME-DA 批次与指定高度回读。
  Future<DaEvidenceModel> loadDaEvidence({
    required WorkspaceScope scope,
    required String workspaceKey,
    required String actionId,
    int? height,
  }) async {
    final query = <String, dynamic>{
      'owner': scope.owner,
      'agentId': scope.agentId,
      'id': actionId,
      'height': ?height,
    };
    final data = await _client.getJson(
      '/actions/da',
      queryParameters: query,
      workspaceKey: workspaceKey,
      receiveTimeout: const Duration(seconds: 40),
    );
    return DaEvidenceModel.fromJson(data);
  }
}
