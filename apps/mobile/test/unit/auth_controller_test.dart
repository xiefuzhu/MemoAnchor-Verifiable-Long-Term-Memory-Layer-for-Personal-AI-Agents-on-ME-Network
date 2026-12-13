import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memo_anchor/core/network/api_client.dart';
import 'package:memo_anchor/core/providers.dart';
import 'package:memo_anchor/core/session/kv_store.dart';
import 'package:memo_anchor/data/models/auth_models.dart';
import 'package:memo_anchor/data/repositories/auth_repository.dart';
import 'package:memo_anchor/features/auth/auth_controller.dart';

class _FakeAuthRepository extends AuthRepository {
  _FakeAuthRepository({
    required this.onStart,
    required this.onPoll,
    this.onDecision,
  }) : super(ApiClient());

  final Future<PassStartModel> Function() onStart;
  final Future<PassPollResult> Function(String authCode, String pollToken)
      onPoll;
  final Future<void> Function(String authCode, String decision)? onDecision;

  int pollCount = 0;

  @override
  Future<PassStartModel> startMePass({
    required String owner,
    required String agentId,
  }) =>
      onStart();

  @override
  Future<PassPollResult> pollMePass({
    required String authCode,
    required String pollToken,
  }) {
    pollCount++;
    return onPoll(authCode, pollToken);
  }

  @override
  Future<void> devMePassDecision({
    required String authCode,
    required String decision,
  }) async {
    await onDecision?.call(authCode, decision);
  }
}

class _SandboxHealthAdapter implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode(<String, dynamic>{
        'mode': 'local',
        'chainId': 31337,
        'registry': '0x2222222222222222222222222222222222222222',
        'agentId': 'personal',
        'recall': 'text',
        'demoOwner': '0x1111111111111111111111111111111111111111',
        'mePass': 'sandbox',
      }),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }
}

void main() {
  const owner = '0x1111111111111111111111111111111111111111';
  const pollToken =
      '0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

  Future<ProviderContainer> createContainer(_FakeAuthRepository repo) async {
    final dio = Dio()..httpClientAdapter = _SandboxHealthAdapter();
    final container = ProviderContainer(
      overrides: <dynamic>[
        prefsStoreProvider.overrideWithValue(MemoryPrefsStore()),
        secureKvStoreProvider.overrideWithValue(MemorySecureKvStore()),
        apiClientProvider.overrideWithValue(
          ApiClient(baseUrl: 'http://127.0.0.1:8787', dio: dio),
        ),
        authRepositoryProvider.overrideWithValue(repo),
      ].cast(),
    );
    await container
        .read(sessionControllerProvider.notifier)
        .connect('http://127.0.0.1:8787');
    return container;
  }

  PassStartModel makeStart({DateTime? expiresAt}) {
    final exp = (expiresAt ?? DateTime.now().toUtc().add(const Duration(minutes: 5)))
        .toIso8601String();
    return PassStartModel(
      owner: owner,
      agentId: 'personal',
      appCode: 'memoanchor-sandbox',
      authCode: 'auth-code-1',
      pollToken: pollToken,
      expiresAt: exp,
    );
  }

  group('ME Pass 沙盒状态机测试 (T09)', () {
    test('pending -> approve 后仅领取一次 login 并停止轮询', () async {
      var decision = 'pending';
      final repo = _FakeAuthRepository(
        onStart: () async => makeStart(),
        onDecision: (_, d) async => decision = d,
        onPoll: (_, _) async {
          if (decision == 'approve') {
            return PassPollApproved(
              LoginModel.fromJson(<String, dynamic>{
                'owner': owner,
                'agentId': 'personal',
                'token': '0x${'9' * 64}',
                'expiresAt': DateTime.now()
                    .toUtc()
                    .add(const Duration(hours: 8))
                    .toIso8601String(),
                'identity': <String, dynamic>{
                  'address': owner,
                  'meAddress': 'me1demo',
                  'status': 'linked',
                  'via': 'main',
                },
                'authMethod': 'me_pass',
              }),
            );
          }
          return const PassPollState('pending');
        },
      );

      final container = await createContainer(repo);
      addTearDown(container.dispose);

      final ctrl = container.read(authControllerProvider.notifier);
      await ctrl.startMePass(
        owner: owner,
        agentId: 'personal',
        pollInterval: const Duration(hours: 1),
      );
      expect(container.read(authControllerProvider).passStatus,
          PassFlowStatus.pending);
      expect(container.read(sessionControllerProvider).isAuthenticated, isFalse);

      await ctrl.submitSandboxDecision('approve');
      expect(container.read(authControllerProvider).passStatus,
          PassFlowStatus.approved);
      expect(container.read(sessionControllerProvider).isAuthenticated, isTrue);

      final countAfterApprove = repo.pollCount;
      await ctrl.pollOnce(); // 已领取后不得再次请求 poll
      expect(repo.pollCount, countAfterApprove);
    });

    test('cancel / mismatch / expired 均终止等待且不建立会话', () async {
      for (final branch in <String>['cancelled', 'denied', 'expired']) {
        final repo = _FakeAuthRepository(
          onStart: () async => makeStart(),
          onPoll: (_, _) async => PassPollState(branch),
        );
        final container = await createContainer(repo);
        addTearDown(container.dispose);

        final ctrl = container.read(authControllerProvider.notifier);
        await ctrl.startMePass(
          owner: owner,
          agentId: 'personal',
          pollInterval: const Duration(hours: 1),
        );
        await ctrl.pollOnce();

        final expected = switch (branch) {
          'cancelled' => PassFlowStatus.cancelled,
          'denied' => PassFlowStatus.denied,
          _ => PassFlowStatus.expired,
        };
        expect(container.read(authControllerProvider).passStatus, expected);
        expect(
            container.read(sessionControllerProvider).isAuthenticated, isFalse);
      }
    });

    test('本地检测到 expiresAt 已过期时直接标记 expired 不发网络请求', () async {
      final repo = _FakeAuthRepository(
        onStart: () async => makeStart(
          expiresAt: DateTime.now().toUtc().subtract(const Duration(seconds: 5)),
        ),
        onPoll: (_, _) async => const PassPollState('pending'),
      );
      final container = await createContainer(repo);
      addTearDown(container.dispose);

      final ctrl = container.read(authControllerProvider.notifier);
      await ctrl.startMePass(
        owner: owner,
        agentId: 'personal',
        pollInterval: const Duration(hours: 1),
      );
      await ctrl.pollOnce();

      expect(repo.pollCount, 0);
      expect(container.read(authControllerProvider).passStatus,
          PassFlowStatus.expired);
    });
  });
}
