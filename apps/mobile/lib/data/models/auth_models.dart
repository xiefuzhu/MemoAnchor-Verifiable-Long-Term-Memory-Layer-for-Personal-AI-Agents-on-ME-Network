import 'common_models.dart';

/// 钱包登录挑战（POST /auth/challenge）
class LoginChallengeModel {
  const LoginChallengeModel({
    required this.owner,
    required this.agentId,
    required this.chainId,
    required this.registry,
    required this.nonce,
    required this.message,
    required this.expiresAt,
    required this.meAddress,
    required this.requestMethod,
    required this.requestParams,
    required this.rawRequest,
  });

  factory LoginChallengeModel.fromJson(Map<String, dynamic> json) {
    final req = json['request'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    final params = (req['params'] as List<dynamic>? ?? const <dynamic>[])
        .map((dynamic e) => e.toString())
        .toList(growable: false);
    return LoginChallengeModel(
      owner: json['owner'] as String? ?? '',
      agentId: json['agentId'] as String? ?? '',
      chainId: (json['chainId'] as num?)?.toInt() ?? 0,
      registry: json['registry'] as String? ?? '',
      nonce: json['nonce'] as String? ?? '',
      message: json['message'] as String? ?? '',
      expiresAt: json['expiresAt'] as String? ?? '',
      meAddress: json['meAddress'] as String? ?? '',
      requestMethod: req['method'] as String? ?? 'personal_sign',
      requestParams: params,
      rawRequest: deepCopyMap(req),
    );
  }

  final String owner;
  final String agentId;
  final int chainId;
  final String registry;
  final String nonce;
  final String message;
  final String expiresAt;
  final String meAddress;
  final String requestMethod;
  final List<String> requestParams;
  final Map<String, dynamic> rawRequest;
}

/// 登录会话模型（POST /auth/verify 或 /auth/me-pass/poll approved）
class LoginModel {
  const LoginModel({
    required this.owner,
    required this.agentId,
    required this.token,
    required this.expiresAt,
    required this.identity,
    required this.authMethod,
  });

  factory LoginModel.fromJson(Map<String, dynamic> json) {
    return LoginModel(
      owner: json['owner'] as String? ?? '',
      agentId: json['agentId'] as String? ?? '',
      token: json['token'] as String? ?? '',
      expiresAt: json['expiresAt'] as String? ?? '',
      identity: IdentityModel.fromJson(json['identity'] as Map<String, dynamic>),
      authMethod: json['authMethod'] as String? ?? 'personal_sign',
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'owner': owner,
        'agentId': agentId,
        'token': token,
        'expiresAt': expiresAt,
        'identity': identity.toJson(),
        'authMethod': authMethod,
      };

  DateTime? get expiresAtDateTime => DateTime.tryParse(expiresAt);

  bool isExpiredAt(DateTime now) {
    final exp = expiresAtDateTime;
    if (exp == null) return true;
    return !exp.isAfter(now);
  }

  final String owner;
  final String agentId;
  final String token;
  final String expiresAt;
  final IdentityModel identity;
  final String authMethod; // personal_sign | me_pass
}

/// ME Pass 发起授权响应（POST /auth/me-pass/start）
/// pollToken 仅保存在发起设备的内存中，严禁持久化或输出到日志/二维码。
class PassStartModel {
  const PassStartModel({
    required this.owner,
    required this.agentId,
    required this.appCode,
    required this.authCode,
    required this.pollToken,
    required this.expiresAt,
  });

  factory PassStartModel.fromJson(Map<String, dynamic> json) {
    return PassStartModel(
      owner: json['owner'] as String? ?? '',
      agentId: json['agentId'] as String? ?? '',
      appCode: json['appCode'] as String? ?? '',
      authCode: json['authCode'] as String? ?? '',
      pollToken: json['pollToken'] as String? ?? '',
      expiresAt: json['expiresAt'] as String? ?? '',
    );
  }

  DateTime? get expiresAtDateTime => DateTime.tryParse(expiresAt);

  final String owner;
  final String agentId;
  final String appCode;
  final String authCode;
  final String pollToken;
  final String expiresAt;
}

/// ME Pass 轮询联合结果（POST /auth/me-pass/poll）
sealed class PassPollResult {
  const PassPollResult();

  factory PassPollResult.fromJson(Map<String, dynamic> json) {
    final status = json['status'] as String? ?? 'expired';
    if (status == 'approved' && json['login'] is Map<String, dynamic>) {
      return PassPollApproved(
        LoginModel.fromJson(json['login'] as Map<String, dynamic>),
      );
    }
    return PassPollState(status);
  }
}

class PassPollState extends PassPollResult {
  const PassPollState(this.status);

  final String status; // pending | cancelled | expired | denied
}

class PassPollApproved extends PassPollResult {
  const PassPollApproved(this.login);

  final LoginModel login;
}
