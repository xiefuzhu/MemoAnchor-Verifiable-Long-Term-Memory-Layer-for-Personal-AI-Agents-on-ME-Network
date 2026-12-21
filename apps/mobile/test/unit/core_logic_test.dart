import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memo_anchor/core/network/api_client.dart';
import 'package:memo_anchor/core/network/api_failure.dart';
import 'package:memo_anchor/core/providers.dart';
import 'package:memo_anchor/core/session/capability_policy.dart';
import 'package:memo_anchor/core/session/kv_store.dart';
import 'package:memo_anchor/core/session/workspace_scope.dart';
import 'package:memo_anchor/core/validation/input_validator.dart';
import 'package:memo_anchor/core/wallet/wallet_adapter.dart';
import 'package:memo_anchor/data/models/auth_models.dart';
import 'package:memo_anchor/data/models/common_models.dart';
import 'package:memo_anchor/data/models/operation_models.dart';
import 'package:memo_anchor/data/models/proof_models.dart';
import 'package:memo_anchor/data/repositories/transaction_repository.dart';
import 'package:memo_anchor/features/transaction/transaction_controller.dart';

class _DelayedAdapter implements HttpClientAdapter {
  _DelayedAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return handler(options);
  }
}

class _FakeTransactionRepository extends TransactionRepository {
  _FakeTransactionRepository({
    required this.onGetOperation,
    this.onPrepareSnapshot,
  }) : super(ApiClient());

  final Future<OperationResult> Function(String operationId) onGetOperation;
  final Future<PreparedModel> Function()? onPrepareSnapshot;

  @override
  Future<PreparedModel> prepareSnapshot({
    required WorkspaceScope scope,
    required String workspaceKey,
  }) async {
    return onPrepareSnapshot!();
  }

  @override
  Future<OperationResult> getOperation({
    required WorkspaceScope scope,
    required String workspaceKey,
    required String operationId,
  }) {
    return onGetOperation(operationId);
  }
}

class _MockWalletAdapter implements WalletAdapter {
  _MockWalletAdapter(this.onSend);

  final Future<WalletSendOutcome> Function(PreparedModel prepared) onSend;
  int sendCount = 0;

  @override
  String get adapterName => 'MockWallet';

  @override
  bool get isLocalDev => true;

  @override
  Future<String> signMessage(LoginChallengeModel challenge) async =>
      '0x${'1' * 130}';

  @override
  Future<WalletSendOutcome> sendTransaction({
    required WorkspaceScope scope,
    required String workspaceKey,
    required PreparedModel prepared,
  }) {
    sendCount++;
    return onSend(prepared);
  }
}

void main() {
  group('数据模型与原始 JSON 保真测试', () {
    test('NoteModel 缺失 origin 时不补 null，tamperedCopyWith 不污染原件', () {
      final originalJson = <String, dynamic>{
        'id': 'n1',
        'title': '旅行偏好',
        'body': '优先直达高铁',
        'tags': <String>['出行', '交通'],
        'links': <String>[],
        'updatedAt': '2026-12-12T02:00:00.000Z',
      };
      final note = NoteModel.fromJson(originalJson);
      final verifiedJson = note.toVerificationJson();

      expect(verifiedJson.containsKey('origin'), isFalse);
      expect(verifiedJson['body'], '优先直达高铁');
      expect(verifiedJson['updatedAt'], '2026-12-12T02:00:00.000Z');

      final tampered = note.tamperedCopyWith(body: '${note.body} ');
      expect(tampered.body, '优先直达高铁 ');
      expect(note.body, '优先直达高铁');
      expect(note.toVerificationJson()['body'], '优先直达高铁');
      expect(tampered.toVerificationJson().containsKey('origin'), isFalse);
    });

    test('联合类型反序列化：OperationResult / PassPollResult / DaEvidenceModel', () {
      final preparedRes = OperationResult.fromJson(<String, dynamic>{
        'chainId': 31337,
        'registry': '0x1111111111111111111111111111111111111111',
        'kind': 'snapshot',
        'operationId': '0x${'a' * 64}',
        'version': 3,
        'root': '0x${'b' * 64}',
        'tx': <String, dynamic>{
          'from': '0x2222222222222222222222222222222222222222',
          'to': '0x1111111111111111111111111111111111111111',
          'data': '0x1234',
          'value': '0x0',
        },
      });
      expect(preparedRes, isA<OperationPrepared>());

      final confirmRes = OperationResult.fromJson(<String, dynamic>{
        'status': 'confirmed',
        'operationId': '0x${'a' * 64}',
        'txHash': '0x${'c' * 64}',
      });
      expect(confirmRes, isA<OperationConfirmation>());
      expect((confirmRes as OperationConfirmation).confirmation.isConfirmed,
          isTrue);

      final daVerified = DaEvidenceModel.fromJson(<String, dynamic>{
        'status': 'verified',
        'fromVersion': 1,
        'toVersion': 3,
        'height': 2436221,
        'packet': <String, dynamic>{
          'networkId': 'me-da',
          'namespace': 'ns',
          'shareVersion': 0,
          'size': 349,
          'commitment': 'Cc1fT1bmW1uXh1RwAWFA6SYTC5e0iSa4AuwC4xj/mmQ=',
          'sha256': 'abcd',
          'data': 'AAAA',
        },
        'publication': <String, dynamic>{
          'networkId': 'me-da',
          'height': 2436221,
          'index': 0,
          'blockHash': 'BLK',
          'signer': 'me1abc',
          'signedTxHash': 'AABBCC',
          'blobTxHash': 'DDEEFF',
          'gasUsed': '10000',
          'source': 'rpc',
        },
      });
      expect(daVerified, isA<DaEvidenceVerified>());
      final pub = (daVerified as DaEvidenceVerified).publication;
      expect(pub.signedTxHash, 'AABBCC');
      expect(pub.blobTxHash, 'DDEEFF');

      final unchanged = RememberedResult.fromJson(
        const <String, dynamic>{'outcome': 'unchanged', 'changes': <dynamic>[], 'action': null},
      );
      expect(unchanged, isA<RememberedUnchanged>());
    });
  });

  group('CapabilityPolicy 全模式策略矩阵测试', () {
    const validAddr = '0x1111111111111111111111111111111111111111';
    const validReg = '0x2222222222222222222222222222222222222222';

    test('mode=mock 优先级最高，即使没有 readOnly 也仅允许四个 GET', () {
      const h = HealthModel(
        mode: 'mock',
        chainId: 0,
        registry: '0x0000000000000000000000000000000000000000',
        agentId: 'personal',
        recall: 'text',
        demoOwner: validAddr,
      );
      final p = CapabilityPolicy.fromHealth(h);
      expect(p.isMock, isTrue);
      expect(p.isReadOnly, isTrue);
      expect(p.canEdit, isFalse);
      expect(p.canVerify, isFalse);
      expect(p.canSignSnapshots, isFalse);
    });

    test('dev:me 公开只读样例允许 verify / diff / da，禁用编辑、登录和回滚', () {
      const h = HealthModel(
        mode: 'me',
        chainId: 400,
        registry: validReg,
        agentId: 'personal',
        recall: 'text',
        demoOwner: validAddr,
        readOnly: true,
      );
      final p = CapabilityPolicy.fromHealth(h);
      expect(p.isReadOnly, isTrue);
      expect(p.requiresAuth, isFalse);
      expect(p.canVerify, isTrue);
      expect(p.canDiff, isTrue);
      expect(p.canQueryDa, isTrue);
      expect(p.canEdit, isFalse);
      expect(p.canRollback, isFalse);
      expect(p.canSignSnapshots, isFalse);
    });

    test('local + mePass=sandbox 未登录前禁止写入，登录后开启编辑与 devSend', () {
      const h = HealthModel(
        mode: 'local',
        chainId: 31337,
        registry: validReg,
        agentId: 'personal',
        recall: 'model',
        demoOwner: validAddr,
        mePass: 'sandbox',
      );
      final before = CapabilityPolicy.fromHealth(h, isAuthenticated: false);
      expect(before.requiresAuth, isTrue);
      expect(before.canUseSandboxPass, isTrue);
      expect(before.canEdit, isFalse);
      expect(before.canRememberWithModel, isFalse);

      final after = CapabilityPolicy.fromHealth(h, isAuthenticated: true);
      expect(after.canEdit, isTrue);
      expect(after.canRememberWithModel, isTrue);
      expect(after.canUseDevSend, isTrue);
    });

    test('未知模式或缺失合约地址判定为配置异常并禁止签名', () {
      const bad = HealthModel(
        mode: 'unknown',
        chainId: 1,
        registry: 'not-an-address',
        agentId: 'personal',
        recall: 'text',
      );
      final p = CapabilityPolicy.fromHealth(bad);
      expect(p.isConfigInvalid, isTrue);
      expect(p.canSignSnapshots, isFalse);
      expect(p.canRunChainDependentAction(null), isFalse);
    });
  });

  group('输入校验与错误映射测试', () {
    test('InputValidator 校验边界与防路径越界', () {
      expect(InputValidator.validateAgentId('personal'), isNull);
      expect(InputValidator.validateAgentId('bad\nid'), isNotNull);
      expect(InputValidator.validateRememberText('   '), isNotNull);
      expect(InputValidator.validateRememberText('  keep spaces  '), isNull);
      expect(InputValidator.isSafeExportFileId('note-1_a'), isTrue);
      expect(InputValidator.isSafeExportFileId('../evil'), isFalse);
      expect(InputValidator.isSafeExportFileId('a/b'), isFalse);
    });

    test('ApiFailure 按后端 code 映射默认英文提示', () {
      final conflict = ApiFailure.fromResponse(
        statusCode: 409,
        data: const <String, dynamic>{
          'code': 'UNSAVED_CHANGES',
          'message': 'Conflict',
        },
      );
      expect(conflict.isUnsavedConflict, isTrue);
      expect(conflict.userMessage, contains('conflict'));

      final authErr = ApiFailure.fromResponse(
        statusCode: 401,
        data: const <String, dynamic>{
          'code': 'AUTH_REQUIRED',
          'message': 'Unauthorized',
        },
      );
      expect(authErr.isAuthRequired, isTrue);
    });
  });

  group('ApiClient 工作区切换与防晚到响应测试 (T02)', () {
    test('切换服务后晚到的旧响应被丢弃', () async {
      final completer = Completer<ResponseBody>();
      final dio = Dio();
      dio.httpClientAdapter = _DelayedAdapter((_) => completer.future);
      final client = ApiClient(baseUrl: 'http://127.0.0.1:8787', dio: dio);

      final future = client.getJson('/health', attachAuth: false);
      client.updateBaseUrl('http://127.0.0.1:9999');
      completer.complete(
        ResponseBody.fromString(
          '{"mode":"local"}',
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>['application/json'],
          },
        ),
      );

      await expectLater(
        future,
        throwsA(
          isA<ApiFailure>().having((e) => e.isCancelled, 'isCancelled', isTrue),
        ),
      );
    });
  });

  group('交易状态机预检与断线恢复测试 (T10/T11)', () {
    const owner = '0x1111111111111111111111111111111111111111';
    const registry = '0x2222222222222222222222222222222222222222';
    const opId = '0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    const txHashA = '0xbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    const txHashB = '0xcccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc';

    test('PreparedTxValidator 拦截非 0x0 金额与合约不一致', () {
      final badPrepared = PreparedModel.fromJson(<String, dynamic>{
        'chainId': 31337,
        'registry': registry,
        'kind': 'snapshot',
        'operationId': opId,
        'version': 3,
        'root': '0x${'1' * 64}',
        'tx': <String, dynamic>{
          'from': owner,
          'to': registry,
          'data': '0x1234',
          'value': '0x1',
        },
      });
      final err = PreparedTxValidator.validate(
        prepared: badPrepared,
        expectedKind: 'snapshot',
        expectedChainId: 31337,
        expectedRegistry: registry,
        expectedOwner: owner,
      );
      expect(err, isNotNull);
      expect(err, contains('0x0'));
    });

    test('断线恢复：已发起发送但无哈希时严禁自动重发，哈希冲突时中止', () async {
      final prefs = MemoryPrefsStore();
      final secure = MemorySecureKvStore();
      final wallet = _MockWalletAdapter(
        (_) async => const WalletSendOutcome(txHash: txHashA),
      );

      final prepared = PreparedModel.fromJson(<String, dynamic>{
        'chainId': 31337,
        'registry': registry,
        'kind': 'snapshot',
        'operationId': opId,
        'version': 3,
        'root': '0x${'1' * 64}',
        'tx': <String, dynamic>{
          'from': owner,
          'to': registry,
          'data': '0x1234',
          'value': '0x0',
        },
      });

      var returnConflict = false;
      final fakeTxRepo = _FakeTransactionRepository(
        onPrepareSnapshot: () async => prepared,
        onGetOperation: (_) async {
          if (returnConflict) {
            return const OperationConfirmation(
              ConfirmationModel(
                status: 'pending',
                operationId: opId,
                txHash: txHashB,
              ),
            );
          }
          return OperationPrepared(prepared);
        },
      );

      final dio = Dio();
      dio.httpClientAdapter = _DelayedAdapter((options) async {
        return ResponseBody.fromString(
          '{"mode":"local","chainId":31337,"registry":"$registry","agentId":"personal","recall":"text","demoOwner":"$owner"}',
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>['application/json'],
          },
        );
      });

      final container = ProviderContainer(
        overrides: <dynamic>[
          prefsStoreProvider.overrideWithValue(prefs),
          secureKvStoreProvider.overrideWithValue(secure),
          apiClientProvider.overrideWithValue(
            ApiClient(baseUrl: 'http://127.0.0.1:8787', dio: dio),
          ),
          transactionRepositoryProvider.overrideWithValue(fakeTxRepo),
          walletAdapterProvider.overrideWithValue(wallet),
        ].cast(),
      );
      addTearDown(container.dispose);

      await container
          .read(sessionControllerProvider.notifier)
          .connect('http://127.0.0.1:8787');
      final key = container.read(sessionControllerProvider).workspaceKey!;

      // 模拟崩溃前处于 phase=sending 且无 txHash
      await container
          .read(sessionControllerProvider.notifier)
          .savePendingOperation(
            PendingOperationRecord(
              workspaceKey: key,
              kind: 'snapshot',
              operationId: opId,
              version: 3,
              root: '0x${'1' * 64}',
              phase: PendingTxPhase.sending,
              updatedAt: '2026-12-12T00:00:00.000Z',
            ),
          );

      await container
          .read(transactionControllerProvider.notifier)
          .resumePendingOperation();

      expect(wallet.sendCount, 0); // 绝对不能自动重发
      expect(
        container.read(transactionControllerProvider).step,
        TxFlowStep.unknownRecovery,
      );

      // 模拟本地已保存 txHashA，但服务端返回 txHashB -> 必须报错中止
      returnConflict = true;
      await container
          .read(sessionControllerProvider.notifier)
          .savePendingOperation(
            PendingOperationRecord(
              workspaceKey: key,
              kind: 'snapshot',
              operationId: opId,
              version: 3,
              root: '0x${'1' * 64}',
              txHash: txHashA,
              phase: PendingTxPhase.confirming,
              updatedAt: '2026-12-12T00:00:00.000Z',
            ),
          );

      await container
          .read(transactionControllerProvider.notifier)
          .resumePendingOperation();

      final afterConflict = container.read(transactionControllerProvider);
      expect(afterConflict.step, TxFlowStep.failed);
      expect(afterConflict.error?.code, 'TX_MISMATCH');
      expect(wallet.sendCount, 0);
    });
  });
}
