import '../../core/network/api_client.dart';
import '../../core/session/workspace_scope.dart';
import '../models/backup_models.dart';
import '../models/common_models.dart';

/// 加密备份导出与导入接口（/backup、/import）
class BackupRepository {
  BackupRepository(this._client);

  final ApiClient _client;

  Future<BackupEnvelope> createBackup({
    required WorkspaceScope scope,
    required String workspaceKey,
    required String password,
  }) async {
    final data = await _client.postJson(
      '/backup',
      body: <String, dynamic>{
        ...scope.toMap(),
        'password': password,
      },
      workspaceKey: workspaceKey,
    );
    return BackupEnvelope.fromJson(data);
  }

  /// 导入备份：首次调用省略 onConflict，遇 409 UNSAVED_CHANGES 后由用户显式指定 'local' 或 'backup'。
  Future<MemoryModel> importBackup({
    required WorkspaceScope scope,
    required String workspaceKey,
    required String password,
    required BackupEnvelope backup,
    String? onConflict,
  }) async {
    final data = await _client.postJson(
      '/import',
      body: <String, dynamic>{
        ...scope.toMap(),
        'password': password,
        'backup': backup.toJson(),
        'onConflict': ?onConflict,
      },
      workspaceKey: workspaceKey,
    );
    return MemoryModel.fromJson(data);
  }
}
