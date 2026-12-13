import '../../core/network/api_client.dart';
import '../models/auth_models.dart';

/// 认证接口（ME Pass 授权、本地沙盒决定、钱包挑战与校验）
class AuthRepository {
  AuthRepository(this._client);

  final ApiClient _client;

  Future<PassStartModel> startMePass({
    required String owner,
    required String agentId,
  }) async {
    final data = await _client.postJson(
      '/auth/me-pass/start',
      body: <String, dynamic>{
        'owner': owner.trim(),
        'agentId': agentId.trim(),
      },
      attachAuth: false,
    );
    return PassStartModel.fromJson(data);
  }

  Future<PassPollResult> pollMePass({
    required String authCode,
    required String pollToken,
  }) async {
    final data = await _client.postJson(
      '/auth/me-pass/poll',
      body: <String, dynamic>{
        'authCode': authCode,
        'pollToken': pollToken,
      },
      attachAuth: false,
    );
    return PassPollResult.fromJson(data);
  }

  /// 仅在 local + mePass=sandbox 模式下用于模拟平台决定。
  Future<void> devMePassDecision({
    required String authCode,
    required String decision, // approve | cancel | mismatch
  }) async {
    await _client.postJson(
      '/dev/me-pass',
      body: <String, dynamic>{
        'authCode': authCode,
        'decision': decision,
      },
      attachAuth: false,
    );
  }

  Future<LoginChallengeModel> requestWalletChallenge({
    required String owner,
    required String agentId,
  }) async {
    final data = await _client.postJson(
      '/auth/challenge',
      body: <String, dynamic>{
        'owner': owner.trim(),
        'agentId': agentId.trim(),
      },
      attachAuth: false,
    );
    return LoginChallengeModel.fromJson(data);
  }

  Future<LoginModel> verifyWalletSignature({
    required String owner,
    required String agentId,
    required String nonce,
    required String signature,
  }) async {
    final data = await _client.postJson(
      '/auth/verify',
      body: <String, dynamic>{
        'owner': owner.trim(),
        'agentId': agentId.trim(),
        'nonce': nonce,
        'signature': signature.trim(),
      },
      attachAuth: false,
    );
    return LoginModel.fromJson(data);
  }
}
