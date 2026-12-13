import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repositories/audit_repository.dart';
import '../data/repositories/auth_repository.dart';
import '../data/repositories/backup_repository.dart';
import '../data/repositories/memory_repository.dart';
import '../data/repositories/recall_repository.dart';
import '../data/repositories/system_repository.dart';
import '../data/repositories/transaction_repository.dart';
import 'network/api_client.dart';
import 'session/kv_store.dart';
import 'session/session_controller.dart';
import 'wallet/wallet_adapter.dart';

/// 默认 API 基址：Android 模拟器指向 10.0.2.2，桌面端指向 127.0.0.1。
String resolveDefaultBaseUrl() {
  if (!kIsWeb && Platform.isAndroid) {
    return 'http://10.0.2.2:8787';
  }
  return 'http://127.0.0.1:8787';
}

final secureKvStoreProvider = Provider<SecureKvStore>((ref) {
  return PlatformSecureKvStore();
});

final prefsStoreProvider = Provider<PrefsStore>((ref) {
  throw UnimplementedError('prefsStoreProvider 必须在 bootstrap() 中覆写。');
});

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(baseUrl: resolveDefaultBaseUrl());
});

final systemRepositoryProvider = Provider<SystemRepository>((ref) {
  return SystemRepository(ref.watch(apiClientProvider));
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(ref.watch(apiClientProvider));
});

final memoryRepositoryProvider = Provider<MemoryRepository>((ref) {
  return MemoryRepository(ref.watch(apiClientProvider));
});

final recallRepositoryProvider = Provider<RecallRepository>((ref) {
  return RecallRepository(ref.watch(apiClientProvider));
});

final transactionRepositoryProvider = Provider<TransactionRepository>((ref) {
  return TransactionRepository(ref.watch(apiClientProvider));
});

final auditRepositoryProvider = Provider<AuditRepository>((ref) {
  return AuditRepository(ref.watch(apiClientProvider));
});

final backupRepositoryProvider = Provider<BackupRepository>((ref) {
  return BackupRepository(ref.watch(apiClientProvider));
});

final sessionControllerProvider =
    NotifierProvider<SessionController, SessionState>(() {
  // 通过 ref 依赖注入，需在 build 前读取由 Provider 提供的实例。
  return _WiredSessionController();
});

class _WiredSessionController extends SessionController {
  _WiredSessionController()
      : super(
          apiClient: ApiClient(),
          systemRepository: SystemRepository(ApiClient()),
          secureKvStore: MemorySecureKvStore(),
          prefsStore: MemoryPrefsStore(),
          defaultBaseUrl: resolveDefaultBaseUrl(),
        );

  late ApiClient _client;
  late SystemRepository _sysRepo;
  late SecureKvStore _secure;
  late PrefsStore _prefs;

  @override
  ApiClient get apiClient => _client;

  @override
  SystemRepository get systemRepository => _sysRepo;

  @override
  SecureKvStore get secureKvStore => _secure;

  @override
  PrefsStore get prefsStore => _prefs;

  @override
  SessionState build() {
    _client = ref.watch(apiClientProvider);
    _sysRepo = ref.watch(systemRepositoryProvider);
    _secure = ref.watch(secureKvStoreProvider);
    _prefs = ref.watch(prefsStoreProvider);
    return super.build();
  }
}

/// 根据当前 CapabilityPolicy 解析对应的钱包适配器（绝不隐式切换）。
final walletAdapterProvider = Provider<WalletAdapter>((ref) {
  final session = ref.watch(sessionControllerProvider);
  final policy = session.policy;
  if (policy != null && policy.canUseDevSend) {
    return LocalDevWalletAdapter(
      repository: ref.watch(transactionRepositoryProvider),
      canUseDevSend: true,
    );
  }
  return ExternalWalletAdapter();
});
