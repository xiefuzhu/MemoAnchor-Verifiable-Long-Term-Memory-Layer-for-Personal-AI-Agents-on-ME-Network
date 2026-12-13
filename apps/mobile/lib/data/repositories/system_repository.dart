import '../../core/network/api_client.dart';
import '../models/common_models.dart';

/// 系统与公开身份接口（GET /health、GET /identity）
class SystemRepository {
  SystemRepository(this._client);

  final ApiClient _client;

  Future<HealthModel> getHealth() async {
    final data = await _client.getJson('/health', attachAuth: false);
    return HealthModel.fromJson(data);
  }

  Future<IdentityModel> getIdentity(String owner) async {
    final data = await _client.getJson(
      '/identity',
      queryParameters: <String, dynamic>{'owner': owner.trim()},
      attachAuth: false,
    );
    return IdentityModel.fromJson(data);
  }
}
