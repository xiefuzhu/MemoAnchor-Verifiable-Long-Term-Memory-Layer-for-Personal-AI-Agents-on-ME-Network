import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/auth_models.dart';
import '../../data/models/common_models.dart';
import '../../data/repositories/system_repository.dart';
import '../i18n/app_locale.dart';
import '../network/api_client.dart';
import '../network/api_failure.dart';
import 'capability_policy.dart';
import 'kv_store.dart';
import 'workspace_scope.dart';

const String _kPrefBaseUrl = 'memoanchor.base_url';
const String _kPrefPendingOpsPrefix = 'memoanchor.pending_op.';
const String _kSecureSessionPrefix = 'memoanchor.session.';

/// 连接与会话全局状态
class SessionState {
  const SessionState({
    required this.baseUrl,
    required this.workspaceEpoch,
    this.isConnecting = false,
    this.health,
    this.policy,
    this.scope,
    this.workspaceKey,
    this.session,
    this.pendingOperation,
    this.lastError,
  });

  final String baseUrl;
  final int workspaceEpoch;
  final bool isConnecting;
  final HealthModel? health;
  final CapabilityPolicy? policy;
  final WorkspaceScope? scope;
  final String? workspaceKey;
  final LoginModel? session;
  final PendingOperationRecord? pendingOperation;
  final ApiFailure? lastError;

  bool get isConnected => health != null && policy != null;
  bool get isAuthenticated =>
      session != null && !session!.isExpiredAt(DateTime.now().toUtc());
  bool get needsLogin =>
      isConnected &&
      policy != null &&
      !policy!.isConfigInvalid &&
      policy!.requiresAuth &&
      !isAuthenticated;
  bool get isWorkspaceReady =>
      isConnected &&
      policy != null &&
      !policy!.isConfigInvalid &&
      scope != null &&
      workspaceKey != null &&
      (!policy!.requiresAuth || isAuthenticated);

  SessionState copyWith({
    String? baseUrl,
    int? workspaceEpoch,
    bool? isConnecting,
    HealthModel? health,
    bool clearHealth = false,
    CapabilityPolicy? policy,
    bool clearPolicy = false,
    WorkspaceScope? scope,
    bool clearScope = false,
    String? workspaceKey,
    bool clearWorkspaceKey = false,
    LoginModel? session,
    bool clearSession = false,
    PendingOperationRecord? pendingOperation,
    bool clearPendingOperation = false,
    ApiFailure? lastError,
    bool clearError = false,
  }) {
    return SessionState(
      baseUrl: baseUrl ?? this.baseUrl,
      workspaceEpoch: workspaceEpoch ?? this.workspaceEpoch,
      isConnecting: isConnecting ?? this.isConnecting,
      health: clearHealth ? null : (health ?? this.health),
      policy: clearPolicy ? null : (policy ?? this.policy),
      scope: clearScope ? null : (scope ?? this.scope),
      workspaceKey:
          clearWorkspaceKey ? null : (workspaceKey ?? this.workspaceKey),
      session: clearSession ? null : (session ?? this.session),
      pendingOperation: clearPendingOperation
          ? null
          : (pendingOperation ?? this.pendingOperation),
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

/// 管理服务连接、健康检查、会话持久化、工作区隔离与待确认交易恢复记录。
class SessionController extends Notifier<SessionState> {
  SessionController({
    required this.apiClient,
    required this.systemRepository,
    required this.secureKvStore,
    required this.prefsStore,
    required this.defaultBaseUrl,
  });

  final ApiClient apiClient;
  final SystemRepository systemRepository;
  final SecureKvStore secureKvStore;
  final PrefsStore prefsStore;
  final String defaultBaseUrl;

  @override
  SessionState build() {
    final savedUrl = prefsStore.getString(_kPrefBaseUrl);
    final initialUrl = (savedUrl != null && savedUrl.trim().isNotEmpty)
        ? savedUrl
        : defaultBaseUrl;
    apiClient.updateBaseUrl(initialUrl);
    apiClient.onUnauthorized = handleUnauthorized;
    return SessionState(
      baseUrl: apiClient.baseUrl,
      workspaceEpoch: apiClient.epoch,
    );
  }

  /// 连接指定后端服务：取消旧请求、清空旧工作区状态、读取 /health、恢复匹配会话与待确认记录。
  Future<bool> connect(String rawBaseUrl, {String? customOwner, String? customAgentId}) async {
    final normalized = ApiClient.normalizeBaseUrl(rawBaseUrl);
    apiClient.updateBaseUrl(normalized);
    apiClient.setAuthBinding(null);

    state = SessionState(
      baseUrl: normalized,
      workspaceEpoch: apiClient.epoch,
      isConnecting: true,
    );

    try {
      await prefsStore.setString(_kPrefBaseUrl, normalized);
      final health = await systemRepository.getHealth();
      final owner = (customOwner != null && customOwner.trim().isNotEmpty)
          ? customOwner.trim()
          : (health.demoOwner ?? '');
      final agentId = (customAgentId != null && customAgentId.trim().isNotEmpty)
          ? customAgentId.trim()
          : health.agentId;

      WorkspaceScope? scope;
      String? workspaceKey;
      LoginModel? restoredSession;
      PendingOperationRecord? pendingOp;

      if (owner.isNotEmpty && agentId.isNotEmpty) {
        scope = WorkspaceScope(owner: owner, agentId: agentId);
        workspaceKey = buildWorkspaceKey(
          baseUrl: normalized,
          chainId: health.chainId,
          registry: health.registry,
          owner: scope.owner,
          agentId: scope.agentId,
        );
        restoredSession = await _restoreSession(workspaceKey);
        if (restoredSession != null) {
          apiClient.setAuthBinding(
            AuthBinding(
              baseUrl: normalized,
              workspaceKey: workspaceKey,
              token: restoredSession.token,
            ),
          );
        }
        pendingOp = _loadPendingOperation(workspaceKey);
      }

      final policy = CapabilityPolicy.fromHealth(
        health,
        isAuthenticated: restoredSession != null,
        activeOwner: scope?.owner,
      );

      state = SessionState(
        baseUrl: normalized,
        workspaceEpoch: apiClient.epoch,
        isConnecting: false,
        health: health,
        policy: policy,
        scope: scope,
        workspaceKey: workspaceKey,
        session: restoredSession,
        pendingOperation: pendingOp,
      );
      return true;
    } on ApiFailure catch (e) {
      state = state.copyWith(
        isConnecting: false,
        lastError: e,
        clearHealth: true,
        clearPolicy: true,
        clearScope: true,
        clearWorkspaceKey: true,
        clearSession: true,
        clearPendingOperation: true,
      );
      return false;
    } catch (_) {
      state = state.copyWith(
        isConnecting: false,
        lastError: ApiFailure(
          code: 'NETWORK_UNAVAILABLE',
          message: 'Unexpected connection error.',
          userMessage: tr('Failed to connect to the server. Check the URL and retry.', '连接服务失败，请检查地址后重试。'),
        ),
      );
      return false;
    }
  }

  /// 登录成功后应用规范化工作区与会话令牌。
  Future<void> applyLogin(LoginModel login) async {
    final health = state.health;
    if (health == null) return;

    apiClient.invalidateInFlight('Login succeeded');
    final scope = WorkspaceScope(owner: login.owner, agentId: login.agentId);
    final workspaceKey = buildWorkspaceKey(
      baseUrl: state.baseUrl,
      chainId: health.chainId,
      registry: health.registry,
      owner: scope.owner,
      agentId: scope.agentId,
    );

    await _saveSession(workspaceKey, login);
    apiClient.setAuthBinding(
      AuthBinding(
        baseUrl: state.baseUrl,
        workspaceKey: workspaceKey,
        token: login.token,
      ),
    );

    final pendingOp = _loadPendingOperation(workspaceKey);
    final policy = CapabilityPolicy.fromHealth(
      health,
      isAuthenticated: true,
      activeOwner: scope.owner,
    );

    state = state.copyWith(
      workspaceEpoch: apiClient.epoch,
      scope: scope,
      workspaceKey: workspaceKey,
      session: login,
      policy: policy,
      pendingOperation: pendingOp,
      clearPendingOperation: pendingOp == null,
      clearError: true,
    );
  }

  /// 收到 401 AUTH_REQUIRED 时清理失效会话，但保留路由和表单上下文等待重新授权。
  void handleUnauthorized() {
    final health = state.health;
    final key = state.workspaceKey;
    if (key != null) {
      secureKvStore.delete('$_kSecureSessionPrefix$key');
    }
    apiClient.setAuthBinding(null);
    if (health == null) return;
    final policy = CapabilityPolicy.fromHealth(
      health,
      isAuthenticated: false,
      activeOwner: state.scope?.owner,
    );
    state = state.copyWith(
      policy: policy,
      clearSession: true,
      lastError: ApiFailure(
        code: 'AUTH_REQUIRED',
        message: 'Session expired.',
        userMessage: tr('Session expired. Please sign in again.', '当前会话已过期，请重新登录。'),
      ),
    );
  }

  /// 退出登录：取消所有在途请求，清理当前工作区会话与可见状态。
  Future<void> logout() async {
    final key = state.workspaceKey;
    if (key != null) {
      await secureKvStore.delete('$_kSecureSessionPrefix$key');
    }
    apiClient.setAuthBinding(null);
    apiClient.invalidateInFlight('Logout');

    final health = state.health;
    if (health == null) {
      state = state.copyWith(
        workspaceEpoch: apiClient.epoch,
        clearSession: true,
        clearPendingOperation: true,
      );
      return;
    }

    final policy = CapabilityPolicy.fromHealth(
      health,
      isAuthenticated: false,
      activeOwner: state.scope?.owner,
    );
    state = state.copyWith(
      workspaceEpoch: apiClient.epoch,
      policy: policy,
      clearSession: true,
      clearPendingOperation: true,
      clearError: true,
    );
  }

  /// 保存或更新当前工作区的待确认交易恢复记录。
  Future<void> savePendingOperation(PendingOperationRecord record) async {
    await prefsStore.setString(
      '$_kPrefPendingOpsPrefix${record.workspaceKey}',
      jsonEncode(record.toJson()),
    );
    if (state.workspaceKey == record.workspaceKey) {
      state = state.copyWith(pendingOperation: record);
    }
  }

  /// 清除当前工作区的待确认交易恢复记录。
  Future<void> clearPendingOperation([String? workspaceKey]) async {
    final key = workspaceKey ?? state.workspaceKey;
    if (key == null) return;
    await prefsStore.remove('$_kPrefPendingOpsPrefix$key');
    if (state.workspaceKey == key) {
      state = state.copyWith(clearPendingOperation: true);
    }
  }

  Future<LoginModel?> _restoreSession(String workspaceKey) async {
    final raw = await secureKvStore.read('$_kSecureSessionPrefix$workspaceKey');
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final login = LoginModel.fromJson(decoded);
      if (login.isExpiredAt(DateTime.now().toUtc())) {
        await secureKvStore.delete('$_kSecureSessionPrefix$workspaceKey');
        return null;
      }
      return login;
    } catch (_) {
      await secureKvStore.delete('$_kSecureSessionPrefix$workspaceKey');
      return null;
    }
  }

  Future<void> _saveSession(String workspaceKey, LoginModel login) async {
    await secureKvStore.write(
      '$_kSecureSessionPrefix$workspaceKey',
      jsonEncode(login.toJson()),
    );
  }

  PendingOperationRecord? _loadPendingOperation(String workspaceKey) {
    final raw = prefsStore.getString('$_kPrefPendingOpsPrefix$workspaceKey');
    if (raw == null || raw.isEmpty) return null;
    try {
      return PendingOperationRecord.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }
}
