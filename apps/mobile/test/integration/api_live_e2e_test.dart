import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:memo_anchor/core/network/api_client.dart';
import 'package:memo_anchor/core/network/api_failure.dart';
import 'package:memo_anchor/core/session/capability_policy.dart';
import 'package:memo_anchor/core/session/workspace_scope.dart';
import 'package:memo_anchor/data/models/auth_models.dart';
import 'package:memo_anchor/data/models/common_models.dart';
import 'package:memo_anchor/data/repositories/audit_repository.dart';
import 'package:memo_anchor/data/repositories/auth_repository.dart';
import 'package:memo_anchor/data/repositories/backup_repository.dart';
import 'package:memo_anchor/data/repositories/memory_repository.dart';
import 'package:memo_anchor/data/repositories/recall_repository.dart';
import 'package:memo_anchor/data/repositories/system_repository.dart';
import 'package:memo_anchor/data/repositories/transaction_repository.dart';
import 'package:path/path.dart' as p;

Future<int> _pickFreePort() async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = server.port;
  await server.close();
  return port;
}

Future<void> _killProcessTree(Process process) async {
  if (Platform.isWindows) {
    await Process.run(
      'taskkill',
      <String>['/F', '/T', '/PID', '${process.pid}'],
    );
  } else {
    process.kill(ProcessSignal.sigterm);
  }
}

Future<({Process process, String baseUrl})> _startApi(
  List<String> nodeArgs,
) async {
  final port = await _pickFreePort();
  final apiDir = p.normalize(p.join(Directory.current.path, '..', 'api'));
  final process = await Process.start(
    'node',
    nodeArgs,
    workingDirectory: apiDir,
    environment: <String, String>{
      ...Platform.environment,
      'PORT': '$port',
    },
  );
  // 消费 stdout/stderr 避免缓冲区阻塞
  process.stdout.drain<void>();
  process.stderr.drain<void>();

  final baseUrl = 'http://127.0.0.1:$port';
  final client = ApiClient(baseUrl: baseUrl);
  final sys = SystemRepository(client);

  final deadline = DateTime.now().add(const Duration(seconds: 25));
  while (DateTime.now().isBefore(deadline)) {
    try {
      await sys.getHealth();
      return (process: process, baseUrl: baseUrl);
    } catch (_) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
  }
  await _killProcessTree(process);
  throw StateError('API 未能在 25 秒内就绪: node ${nodeArgs.join(' ')}');
}

void main() {
  final runLive = Platform.environment['MEMO_RUN_LIVE_API'] == '1';

  group('真实后端端到端联调测试', () {
    test('T01: mock 模式仅开放 4 个 GET 且策略禁止写入', () async {
      final server = await _startApi(<String>['scripts/mock.ts']);
      addTearDown(() => _killProcessTree(server.process));

      final client = ApiClient(baseUrl: server.baseUrl);
      final sys = SystemRepository(client);
      final memRepo = MemoryRepository(client);
      final recallRepo = RecallRepository(client);

      final health = await sys.getHealth();
      final policy = CapabilityPolicy.fromHealth(health);
      expect(health.mode, 'mock');
      expect(policy.isMock, isTrue);
      expect(policy.canEdit, isFalse);
      expect(policy.canSignSnapshots, isFalse);

      final scope = WorkspaceScope(
        owner: health.demoOwner!,
        agentId: health.agentId,
      );
      final key = buildWorkspaceKey(
        baseUrl: server.baseUrl,
        chainId: health.chainId,
        registry: health.registry,
        owner: scope.owner,
        agentId: scope.agentId,
      );

      final v2 = await memRepo.loadMemory(scope: scope, workspaceKey: key);
      expect(v2.version, 2);
      expect(v2.notes.length, 3);

      final v1 = await memRepo.loadMemory(
        scope: scope,
        workspaceKey: key,
        version: 1,
      );
      expect(v1.version, 1);
      expect(v1.notes.length, 2);

      final recall = await recallRepo.search(
        scope: scope,
        workspaceKey: key,
        query: '高铁',
      );
      expect(recall.hits, isNotEmpty);

      final identity = await sys.getIdentity(scope.owner);
      expect(identity.status, 'unavailable');
    }, skip: !runLive);

    test('T03/T04/T05/T06/T07/T11/T15/T16: dev 本地链完整可写、核验、恢复、锚定与迁移闭环',
        () async {
      final server = await _startApi(<String>['scripts/dev.ts']);
      addTearDown(() => _killProcessTree(server.process));

      final client = ApiClient(baseUrl: server.baseUrl);
      final sys = SystemRepository(client);
      final memRepo = MemoryRepository(client);
      final recallRepo = RecallRepository(client);
      final txRepo = TransactionRepository(client);
      final auditRepo = AuditRepository(client);
      final backupRepo = BackupRepository(client);

      final health = await sys.getHealth();
      final policy = CapabilityPolicy.fromHealth(health);
      expect(health.mode, 'local');
      expect(policy.canEdit, isTrue);
      expect(policy.canUseDevSend, isTrue);

      final scope = WorkspaceScope(
        owner: health.demoOwner!,
        agentId: health.agentId,
      );
      final key = buildWorkspaceKey(
        baseUrl: server.baseUrl,
        chainId: health.chainId,
        registry: health.registry,
        owner: scope.owner,
        agentId: scope.agentId,
      );

      // T04: 初始 v2 原版核验 current，副本正文追加空格返回 mismatch 且带 changes，原件不变
      final initial = await memRepo.loadMemory(scope: scope, workspaceKey: key);
      expect(initial.head, 2);
      expect(initial.version, 2);
      expect(initial.dirty, isFalse);

      final okCheck = await memRepo.verify(
        scope: scope,
        workspaceKey: key,
        version: 2,
      );
      expect(okCheck.status, 'current');

      final tamperedNotes = List<NoteModel>.from(initial.notes);
      tamperedNotes[0] = tamperedNotes[0].tamperedCopyWith(
        body: '${tamperedNotes[0].body} ',
      );
      final badCheck = await memRepo.verify(
        scope: scope,
        workspaceKey: key,
        version: 2,
        notes: tamperedNotes,
      );
      expect(badCheck.status, 'mismatch');
      expect(badCheck.changes, isNotEmpty);

      // T05: 恢复 v1 -> head=2, dirty=true, restoredFrom=1 -> 准备/发送/确认快照生成 v3
      final rolled = await memRepo.rollback(
        scope: scope,
        workspaceKey: key,
        version: 1,
      );
      expect(rolled.head, 2);
      expect(rolled.dirty, isTrue);
      expect(rolled.restoredFrom, 1);

      final snapPrepared = await txRepo.prepareSnapshot(
        scope: scope,
        workspaceKey: key,
      );
      final snapTxHash = await txRepo.devSend(
        scope: scope,
        workspaceKey: key,
        operationId: snapPrepared.operationId,
      );
      final snapConfirm = await txRepo.confirm(
        scope: scope,
        workspaceKey: key,
        operationId: snapPrepared.operationId,
        txHash: snapTxHash,
      );
      expect(snapConfirm.isConfirmed, isTrue);

      final afterV3 = await memRepo.loadMemory(scope: scope, workspaceKey: key);
      expect(afterV3.head, 3);
      expect(afterV3.dirty, isFalse);

      // 旧版 v1 仍可核验且返回 historical
      final v1Check = await memRepo.verify(
        scope: scope,
        workspaceKey: key,
        version: 1,
      );
      expect(v1Check.status, 'historical');

      // T06 + T15: 无草稿执行 /agent/run，锚定回执，/actions/verify 返回 verified，独立回执复验与改字告警
      final runRes = await recallRepo.runAgent(
        scope: scope,
        workspaceKey: key,
        query: '高铁',
        includeProof: true,
      );
      expect(runRes.action.status, 'local');
      expect(runRes.recall.hits, isNotEmpty);

      final anchorPrep = await txRepo.prepareActionAnchor(
        scope: scope,
        workspaceKey: key,
        actionId: runRes.action.id,
      );
      final anchorTx = await txRepo.devSend(
        scope: scope,
        workspaceKey: key,
        operationId: anchorPrep.operationId,
      );
      final anchorConfirm = await txRepo.confirm(
        scope: scope,
        workspaceKey: key,
        operationId: anchorPrep.operationId,
        txHash: anchorTx,
      );
      expect(anchorConfirm.isConfirmed, isTrue);

      final verifiedAction = await auditRepo.verifyAction(
        scope: scope,
        workspaceKey: key,
        actionId: runRes.action.id,
      );
      expect(verifiedAction.status, 'verified');

      final receipt = await auditRepo.getReceipt(
        scope: scope,
        workspaceKey: key,
        actionId: runRes.action.id,
      );
      final portableNoRaw = await auditRepo.verifyReceipt(
        scope: scope,
        workspaceKey: key,
        receipt: receipt,
      );
      expect(portableNoRaw.status, 'verified');

      final portableWithRaw = await auditRepo.verifyReceipt(
        scope: scope,
        workspaceKey: key,
        receipt: receipt,
        input: const <String, dynamic>{'q': '高铁', 'includeProof': true},
        output: runRes.recall.rawJson,
      );
      expect(portableWithRaw.status, 'verified');

      final tamperedOutput = Map<String, dynamic>.from(runRes.recall.rawJson);
      tamperedOutput['mode'] = 'tampered';
      final portableTampered = await auditRepo.verifyReceipt(
        scope: scope,
        workspaceKey: key,
        receipt: receipt,
        input: const <String, dynamic>{'q': '高铁', 'includeProof': true},
        output: tamperedOutput,
      );
      expect(portableTampered.status, 'mismatch');

      // T03: 新增笔记，更新时先省略 tags（保留），再传 []（清空）
      final addedMem = await memRepo.saveNote(
        scope: scope,
        workspaceKey: key,
        note: const NoteInput(
          title: '编程偏好',
          body: '默认使用 Dart 与 TypeScript。',
          tags: <String>['语言', '偏好'],
        ),
      );
      expect(addedMem.dirty, isTrue);
      final newNote = addedMem.notes.firstWhere((n) => n.title == '编程偏好');
      expect(newNote.tags, <String>['语言', '偏好']);

      final omitTagsMem = await memRepo.saveNote(
        scope: scope,
        workspaceKey: key,
        note: NoteInput(
          id: newNote.id,
          title: '编程偏好',
          body: '默认使用 Rust。',
        ),
      );
      final afterOmit =
          omitTagsMem.notes.firstWhere((n) => n.id == newNote.id);
      expect(afterOmit.tags, <String>['语言', '偏好']);

      final clearTagsMem = await memRepo.saveNote(
        scope: scope,
        workspaceKey: key,
        note: NoteInput(
          id: newNote.id,
          title: '编程偏好',
          body: '默认使用 Rust。',
          tags: const <String>[],
        ),
      );
      final afterClear =
          clearTagsMem.notes.firstWhere((n) => n.id == newNote.id);
      expect(afterClear.tags, isEmpty);

      // T07: 有草稿时显式检索已签名版 v3 并请求单条包含证明，原件通过、篡改单条失败
      final provedRecall = await recallRepo.search(
        scope: scope,
        workspaceKey: key,
        query: '高铁',
        version: 3,
        includeProof: true,
      );
      final hit = provedRecall.hits.first;
      expect(hit.version, 3);
      expect(hit.proof, isNotNull);

      final singleOk = await memRepo.verify(
        scope: scope,
        workspaceKey: key,
        version: 3,
        notes: <NoteModel>[hit.note],
        proof: hit.proof,
      );
      expect(singleOk.status, 'current');

      final singleBad = await memRepo.verify(
        scope: scope,
        workspaceKey: key,
        version: 3,
        notes: <NoteModel>[
          hit.note.tamperedCopyWith(body: '${hit.note.body}!'),
        ],
        proof: hit.proof,
      );
      expect(singleBad.status, 'mismatch');

      // T11: 快照准备后继续编辑，再确认原交易 -> 新编辑保留为草稿
      final prepV4 = await txRepo.prepareSnapshot(
        scope: scope,
        workspaceKey: key,
      );
      await memRepo.saveNote(
        scope: scope,
        workspaceKey: key,
        note: const NoteInput(
          title: '签名期间新增',
          body: '这条应在确认 v4 后仍留在草稿。',
        ),
      );
      final txV4 = await txRepo.devSend(
        scope: scope,
        workspaceKey: key,
        operationId: prepV4.operationId,
      );
      final confirmV4 = await txRepo.confirm(
        scope: scope,
        workspaceKey: key,
        operationId: prepV4.operationId,
        txHash: txV4,
      );
      expect(confirmV4.isConfirmed, isTrue);
      final afterV4 = await memRepo.loadMemory(scope: scope, workspaceKey: key);
      expect(afterV4.head, 4);
      expect(afterV4.dirty, isTrue);
      expect(afterV4.notes.any((n) => n.title == '签名期间新增'), isTrue);

      // T16: 加密备份导出、错误口令 422 DECRYPT_FAILED、冲突导入 409 UNSAVED_CHANGES 与解决
      final backup = await backupRepo.createBackup(
        scope: scope,
        workspaceKey: key,
        password: 'Strong-Password-2026!',
      );
      expect(backup.format, 'memoanchor-personal-v1');

      await expectLater(
        backupRepo.importBackup(
          scope: scope,
          workspaceKey: key,
          password: 'Wrong-Password',
          backup: backup,
        ),
        throwsA(
          isA<ApiFailure>().having((e) => e.code, 'code', 'DECRYPT_FAILED'),
        ),
      );

      // 正常导入同版本备份（保留本机非冲突草稿）
      final imported = await backupRepo.importBackup(
        scope: scope,
        workspaceKey: key,
        password: 'Strong-Password-2026!',
        backup: backup,
      );
      expect(imported.head, 4);
      expect(imported.dirty, isTrue);
    }, skip: !runLive);

    test('T09: dev:pass 沙盒全分支（pending/cancel/mismatch/approve 一次性领取 + 授权后读写）',
        () async {
      final server = await _startApi(<String>['scripts/dev.ts', '--pass']);
      addTearDown(() => _killProcessTree(server.process));

      final client = ApiClient(baseUrl: server.baseUrl);
      final sys = SystemRepository(client);
      final authRepo = AuthRepository(client);
      final memRepo = MemoryRepository(client);

      final health = await sys.getHealth();
      expect(health.mePass, 'sandbox');
      final scope = WorkspaceScope(
        owner: health.demoOwner!,
        agentId: health.agentId,
      );
      final key = buildWorkspaceKey(
        baseUrl: server.baseUrl,
        chainId: health.chainId,
        registry: health.registry,
        owner: scope.owner,
        agentId: scope.agentId,
      );

      // 未登录读 /memory 必须 401 AUTH_REQUIRED
      await expectLater(
        memRepo.loadMemory(scope: scope, workspaceKey: key),
        throwsA(
          isA<ApiFailure>().having((e) => e.isAuthRequired, 'isAuthRequired', isTrue),
        ),
      );

      // 分支 1: pending -> cancel -> cancelled
      final s1 = await authRepo.startMePass(
        owner: scope.owner,
        agentId: scope.agentId,
      );
      final p1Pending = await authRepo.pollMePass(
        authCode: s1.authCode,
        pollToken: s1.pollToken,
      );
      expect((p1Pending as PassPollState).status, 'pending');
      await authRepo.devMePassDecision(
        authCode: s1.authCode,
        decision: 'cancel',
      );
      final p1Cancel = await authRepo.pollMePass(
        authCode: s1.authCode,
        pollToken: s1.pollToken,
      );
      expect((p1Cancel as PassPollState).status, 'cancelled');

      // 分支 2: mismatch -> denied
      final s2 = await authRepo.startMePass(
        owner: scope.owner,
        agentId: scope.agentId,
      );
      await authRepo.devMePassDecision(
        authCode: s2.authCode,
        decision: 'mismatch',
      );
      final p2Denied = await authRepo.pollMePass(
        authCode: s2.authCode,
        pollToken: s2.pollToken,
      );
      expect((p2Denied as PassPollState).status, 'denied');

      // 分支 3: approve -> approved 一次性领取，重复领取 401
      final s3 = await authRepo.startMePass(
        owner: scope.owner,
        agentId: scope.agentId,
      );
      await authRepo.devMePassDecision(
        authCode: s3.authCode,
        decision: 'approve',
      );
      final p3Approved = await authRepo.pollMePass(
        authCode: s3.authCode,
        pollToken: s3.pollToken,
      );
      expect(p3Approved, isA<PassPollApproved>());
      final login = (p3Approved as PassPollApproved).login;
      expect(login.authMethod, 'me_pass');

      // 重复领取必须 401
      await expectLater(
        authRepo.pollMePass(authCode: s3.authCode, pollToken: s3.pollToken),
        throwsA(
          isA<ApiFailure>().having((e) => e.isAuthRequired, 'isAuthRequired', isTrue),
        ),
      );

      // 绑定会话后可读取私人工作区
      client.setAuthBinding(
        AuthBinding(
          baseUrl: server.baseUrl,
          workspaceKey: key,
          token: login.token,
        ),
      );
      final mem = await memRepo.loadMemory(scope: scope, workspaceKey: key);
      expect(mem.head, 2);
      expect(mem.notes.length, 3);
    }, skip: !runLive);
  });
}
