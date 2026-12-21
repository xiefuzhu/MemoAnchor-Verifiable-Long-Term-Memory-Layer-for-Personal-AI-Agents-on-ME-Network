import 'package:dio/dio.dart';

import '../i18n/app_locale.dart';
import 'api_failure.dart';

/// 认证上下文快照，用于定向注入 Authorization Header。
class AuthBinding {
  const AuthBinding({
    required this.baseUrl,
    required this.workspaceKey,
    required this.token,
  });

  final String baseUrl;
  final String workspaceKey;
  final String token;
}

/// 统一 HTTP 客户端：
/// - 支持按工作区 epoch 取消所有在途请求，防止晚到响应污染新工作区；
/// - 仅在 baseUrl 与 workspaceKey 完全匹配时附加 Bearer Token；
/// - 严禁打印完整 URL、查询串、认证头、请求体或敏感参数。
class ApiClient {
  ApiClient({
    String baseUrl = 'http://127.0.0.1:8787',
    Dio? dio,
    Duration connectTimeout = const Duration(seconds: 10),
    Duration receiveTimeout = const Duration(seconds: 30),
  })  : _baseUrl = normalizeBaseUrl(baseUrl),
        _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: connectTimeout,
                receiveTimeout: receiveTimeout,
                sendTimeout: const Duration(seconds: 20),
                headers: const <String, dynamic>{
                  'Accept': 'application/json',
                },
              ),
            );

  final Dio _dio;
  String _baseUrl;
  int _epoch = 0;
  AuthBinding? _authBinding;
  final Set<CancelToken> _activeTokens = <CancelToken>{};

  void Function()? onUnauthorized;

  String get baseUrl => _baseUrl;
  int get epoch => _epoch;

  static String normalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    return trimmed.replaceAll(RegExp(r'/+$'), '');
  }

  /// 更新服务基址并递增 epoch，取消此前所有在途请求。
  void updateBaseUrl(String newBaseUrl) {
    final normalized = normalizeBaseUrl(newBaseUrl);
    if (normalized != _baseUrl) {
      _baseUrl = normalized;
      _authBinding = null;
    }
    invalidateInFlight();
  }

  /// 绑定当前已授权会话（仅对匹配的 baseUrl 与 workspaceKey 生效）。
  void setAuthBinding(AuthBinding? binding) {
    _authBinding = binding;
  }

  /// 取消所有在途请求并递增代际序号。
  void invalidateInFlight([String reason = 'Workspace switched']) {
    _epoch++;
    final tokens = List<CancelToken>.from(_activeTokens);
    _activeTokens.clear();
    for (final token in tokens) {
      if (!token.isCancelled) {
        token.cancel(reason);
      }
    }
  }

  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, dynamic>? queryParameters,
    String? workspaceKey,
    bool attachAuth = true,
    CancelToken? cancelToken,
    Duration? receiveTimeout,
  }) async {
    return _requestJson(
      method: 'GET',
      path: path,
      queryParameters: queryParameters,
      workspaceKey: workspaceKey,
      attachAuth: attachAuth,
      cancelToken: cancelToken,
      receiveTimeout: receiveTimeout,
    );
  }

  Future<Map<String, dynamic>> postJson(
    String path, {
    Map<String, dynamic>? body,
    String? workspaceKey,
    bool attachAuth = true,
    CancelToken? cancelToken,
    Duration? receiveTimeout,
  }) async {
    return _requestJson(
      method: 'POST',
      path: path,
      body: body,
      workspaceKey: workspaceKey,
      attachAuth: attachAuth,
      cancelToken: cancelToken,
      receiveTimeout: receiveTimeout,
    );
  }

  Future<Map<String, dynamic>> _requestJson({
    required String method,
    required String path,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? body,
    String? workspaceKey,
    required bool attachAuth,
    CancelToken? cancelToken,
    Duration? receiveTimeout,
  }) async {
    if (_baseUrl.isEmpty) {
      throw ApiFailure(
        code: 'INVALID_REQUEST',
        message: 'Empty API base URL.',
        userMessage: tr('Please enter a valid backend API URL first.', '请先填写有效的后端服务地址。'),
      );
    }

    final token = cancelToken ?? CancelToken();
    final requestEpoch = _epoch;
    _activeTokens.add(token);

    final headers = <String, dynamic>{
      if (method == 'POST') 'Content-Type': 'application/json',
    };

    final binding = _authBinding;
    if (attachAuth &&
        binding != null &&
        binding.baseUrl == _baseUrl &&
        workspaceKey != null &&
        binding.workspaceKey == workspaceKey) {
      headers['Authorization'] = 'Bearer ${binding.token}';
    }

    try {
      final response = await _dio.request<dynamic>(
        '$_baseUrl$path',
        data: body,
        queryParameters: queryParameters,
        cancelToken: token,
        options: Options(
          method: method,
          headers: headers,
          receiveTimeout: receiveTimeout,
          responseType: ResponseType.json,
        ),
      );

      if (requestEpoch != _epoch) {
        throw ApiFailure(
          code: 'CANCELLED',
          message: 'Stale response discarded.',
          userMessage: tr('Discarded response from stale workspace.', '已忽略过期工作区的返回数据。'),
          isCancelled: true,
        );
      }

      final data = response.data;
      if (data is Map<String, dynamic>) {
        return data;
      }
      if (data is Map) {
        return data.map<String, dynamic>(
          (dynamic k, dynamic v) => MapEntry<String, dynamic>(k.toString(), v),
        );
      }
      throw ApiFailure(
        code: 'INVALID_RESPONSE',
        message: 'Unexpected response payload.',
        userMessage: tr('Server returned an unexpected response format.', '服务端返回了非预期的响应格式。'),
      );
    } on DioException catch (e) {
      final failure = ApiFailure.fromDioException(e);
      if (failure.isAuthRequired && requestEpoch == _epoch) {
        // 401 时立即清理内存绑定并通知上层，避免自动重试。
        _authBinding = null;
        onUnauthorized?.call();
      }
      throw failure;
    } finally {
      _activeTokens.remove(token);
    }
  }
}
