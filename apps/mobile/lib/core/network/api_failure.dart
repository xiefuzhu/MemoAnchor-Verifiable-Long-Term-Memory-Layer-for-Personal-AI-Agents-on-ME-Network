import 'package:dio/dio.dart';

import '../i18n/app_locale.dart';

/// 标准化客户端错误模型（按后端 error code 驱动业务决策）。
class ApiFailure implements Exception {
  const ApiFailure({
    required this.code,
    required this.message,
    required this.userMessage,
    this.nextStep,
    this.statusCode,
    this.isCancelled = false,
    this.isTimeout = false,
    this.isNetworkError = false,
  });

  factory ApiFailure.fromResponse({
    required int? statusCode,
    required dynamic data,
  }) {
    String code = 'UNKNOWN_ERROR';
    String serverMessage = tr('Request failed. Please try again later.', '请求失败，请稍后重试。');
    if (data is Map) {
      final rawCode = data['code'];
      final rawMsg = data['message'];
      if (rawCode is String && rawCode.isNotEmpty) {
        code = rawCode;
      }
      if (rawMsg is String && rawMsg.isNotEmpty) {
        serverMessage = rawMsg;
      }
    }
    final mapped = _describeCode(code, serverMessage, statusCode);
    return ApiFailure(
      code: code,
      message: serverMessage,
      userMessage: mapped.$1,
      nextStep: mapped.$2,
      statusCode: statusCode,
    );
  }

  factory ApiFailure.fromDioException(DioException error) {
    if (error.type == DioExceptionType.cancel) {
      return ApiFailure(
        code: 'CANCELLED',
        message: 'Request cancelled.',
        userMessage: tr('Request cancelled.', '请求已取消。'),
        isCancelled: true,
      );
    }
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout) {
      return ApiFailure(
        code: 'HTTP_TIMEOUT',
        message: 'Request timed out.',
        userMessage: tr(
          'Request timed out. Check if the backend is running and reachable.',
          '请求超时，请检查服务是否运行或网络状态。',
        ),
        nextStep: tr(
          'Read requests can be retried directly. For writes or transactions, refresh the workspace or check operation status first to avoid duplicates.',
          '读取操作可直接重试；若是写入或交易操作，请先刷新工作区或查询操作状态，避免重复提交。',
        ),
        isTimeout: true,
      );
    }
    if (error.response != null) {
      return ApiFailure.fromResponse(
        statusCode: error.response?.statusCode,
        data: error.response?.data,
      );
    }
    return ApiFailure(
      code: 'NETWORK_UNAVAILABLE',
      message: 'Cannot reach API server.',
      userMessage: tr('Cannot connect to the backend service.', '无法连接到后端服务。'),
      nextStep: tr(
        'Ensure the backend is running and the URL is correct (127.0.0.1:8787 on desktop, 10.0.2.2:8787 on Android emulator).',
        '请确认服务已启动且地址正确（电脑用 127.0.0.1:8787，Android 模拟器用 10.0.2.2:8787）。',
      ),
      isNetworkError: true,
    );
  }

  final String code;
  final String message;
  final String userMessage;
  final String? nextStep;
  final int? statusCode;
  final bool isCancelled;
  final bool isTimeout;
  final bool isNetworkError;

  bool get isAuthRequired => code == 'AUTH_REQUIRED' || statusCode == 401;
  bool get isUnsavedConflict => code == 'UNSAVED_CHANGES' && statusCode == 409;

  @override
  String toString() => 'ApiFailure($code, status=$statusCode): $userMessage';

  static (String, String?) _describeCode(
    String code,
    String serverMessage,
    int? statusCode,
  ) {
    switch (code) {
      case 'INVALID_INPUT':
      case 'INVALID_OWNER':
      case 'INVALID_REQUEST':
        return (
          tr('Invalid input parameters or file format.', '输入参数或文件格式不合法。'),
          tr('Check form fields, address format, or payload size (max 32 MiB) and retry.', '请检查表单字段、地址格式或文件体积（最大 32 MiB）后重试。'),
        );
      case 'AUTH_REQUIRED':
        return (
          tr('Session expired or unauthorized.', '当前会话已失效或尚未授权。'),
          tr('Sign in to the workspace again to continue. Unsaved edits have been preserved.', '请重新登录原工作区后再继续操作，表单内容已保留。'),
        );
      case 'READ_ONLY':
      case 'SAMPLE_ONLY':
      case 'DEMO_ONLY':
        return (
          tr('Current environment is read-only or restricted to the demo owner.', '当前环境为只读或仅限演示账户。'),
          tr('Refresh capabilities or switch to a local writable mode before editing.', '请刷新服务能力，或切换至本地可写模式后再执行写操作。'),
        );
      case 'UNKNOWN_VERSION':
      case 'UNKNOWN_ACTION':
      case 'UNKNOWN_OPERATION':
        return (
          tr('Version, action, or operation not found on the server.', '服务端未找到对应版本、操作或交易记录。'),
          tr('Verify the connected server/workspace and check whether the local chain restarted. Do not resend transactions automatically.', '请核对当前服务与工作区，确认临时链是否已重启，切勿自动重发交易。'),
        );
      case 'UNCHANGED':
        return (
          tr('No new changes to anchor.', '当前没有需要存证的新变化。'),
          tr('Refresh draft status before editing further.', '请刷新草稿状态后再决定是否继续编辑。'),
        );
      case 'EMPTY_MEMORY':
        return (
          tr('Workspace is empty with no notes saved yet.', '当前工作区为空，尚未保存任何笔记。'),
          tr('Create at least one note before running this action.', '请先新增至少一条笔记后再执行此操作。'),
        );
      case 'MODEL_REQUIRED':
        return (
          tr('No LLM recall gateway is enabled on this backend.', '当前服务未启用模型网关。'),
          tr('Save notes manually or restart the backend with a model gateway enabled.', '可改用手工编辑保存笔记，或在后端启动支持模型的模式。'),
        );
      case 'MODEL_UNAVAILABLE':
      case 'INVALID_MEMORY_PLAN':
        return (
          tr('Model service unavailable or output violated safety invariants.', '模型服务暂不可用或提取结果未通过约束校验。'),
          tr('Your input was preserved and nothing was written. Retry or edit manually.', '原话已保留且未写入草稿，可重试或改用手工编辑。'),
        );
      case 'SNAPSHOT_REQUIRED':
        return (
          tr('This action requires a matching signed snapshot.', '操作需要对应的已签名快照。'),
          tr('Confirm a snapshot matching the current root first, or pick a signed historical version.', '请先确认匹配当前根的快照，或选择已签名的历史版本。'),
        );
      case 'STALE_VERSION':
        return (
          tr('Local snapshot history is stale.', '本地历史版本已过期。'),
          tr('Sync or import the latest signed history before retrying.', '请同步或导入最新已签名历史后再重新执行操作。'),
        );
      case 'PROOF_MISMATCH':
      case 'TX_MISMATCH':
      case 'BINDING_MISMATCH':
        return (
          tr('Proof, transaction hash, or ME ID binding mismatch. Operation stopped.', '证明、交易哈希或 ME ID 绑定不匹配，已停止操作。'),
          tr('Check the original proof, target account, and transaction record. Original data is intact.', '请核对原始证明、目标账户和交易记录，原数据已保留。'),
        );
      case 'WORKSPACE_CHANGED':
        return (
          tr('Workspace data has changed.', '工作区数据已发生变化。'),
          tr('Refresh the workspace and review the latest diff before submitting.', '请先刷新工作区查看最新差异，再决定是否提交。'),
        );
      case 'UNSAVED_CHANGES':
        return (
          tr('Unsaved local draft or import conflict detected.', '检测到未保存的本地草稿或导入冲突。'),
          tr('Review conflicts and explicitly choose to keep local edits or apply the backup.', '请查看冲突项并明确选择保留本机修改或采用备份内容。'),
        );
      case 'DECRYPT_FAILED':
        return (
          tr('Failed to decrypt encrypted backup.', '加密备份解密失败。'),
          tr('Verify the backup JSON file integrity and passphrase.', '请核对备份文件是否完整以及口令是否正确。'),
        );
      case 'SCOPE_MISMATCH':
        return (
          tr('Backup account, agent, or network does not match this workspace.', '备份所属的账户、Agent 或网络与当前工作区不一致。'),
          tr('Switch to the matching workspace before importing.', '请切换到对应工作区后再导入。'),
        );
      case 'ME_PASS_UNCONFIGURED':
        return (
          tr('ME Pass partner credentials are not configured on the backend.', '当前后端未配置 ME Pass 平台参数。'),
          tr('Use EIP-191 wallet challenge login if supported.', '如支持钱包签名，可切换到钱包挑战登录。'),
        );
      case 'ME_PASS_UNAVAILABLE':
        return (
          tr('ME Pass authorization platform is temporarily unavailable.', 'ME Pass 授权平台暂时不可用。'),
          tr('Retry later or switch to wallet signature login.', '请稍后重试，或切换至钱包签名登录。'),
        );
      case 'UNKNOWN_CODE':
        return (
          tr('Authorization code is invalid or expired.', '授权码已失效或不存在。'),
          tr('Request a new authorization code.', '请重新发起一次授权申请。'),
        );
      case 'CHAIN_UNAVAILABLE':
        return (
          tr('Cannot reach the on-chain contract RPC.', '暂无法连接链上合约服务。'),
          tr('This does not indicate tampering. Local drafts are preserved; retry once network recovers.', '此状态不代表内容被篡改，草稿已保留，请待网络恢复后重试。'),
        );
      case 'IDENTITY_UNAVAILABLE':
        return (
          tr('ME ID association lookup service is temporarily unavailable.', 'ME ID 关联查询服务暂时不可用。'),
          tr('This does not mean the account is unlinked. Please retry later.', '此状态不代表账户未绑定，请稍后重试。'),
        );
      case 'ME_TESTNET_REQUIRED':
      case 'RECEIPT_REQUIRED':
        return (
          tr('ME-DA queries require a confirmed receipt on ME Hub Testnet.', '查询 ME-DA 批次需要 ME Hub 测试网上已确认的操作回执。'),
          tr('Confirm the receipt transaction on ME Testnet first.', '请先在 ME 测试网确认回执交易后再查询。'),
        );
      case 'DA_PAYMENT_REJECTED':
        return (
          tr('Matching DA transaction found, but payment execution failed.', '找到匹配的 DA 交易，但付款执行未成功。'),
          tr('Cannot mark as published. Existing ME Hub evidence is preserved.', '不可标记为已发布，已保留原有 Hub 存证状态。'),
        );
      case 'DA_UNAVAILABLE':
        return (
          tr('Unable to retrieve verified block/payment evidence from ME-DA.', '暂时无法从 ME-DA 获取可信区块与付款证据。'),
          tr('Existing ME Hub evidence is preserved. Please retry later.', '已保留原有 Hub 存证状态，请稍后重试。'),
        );
      case 'OPERATION_USED':
        return (
          tr('A signed receipt already exists for this operation.', '该操作已存在已签名的回执。'),
          tr('No need to anchor again; you can verify it directly.', '无需重复锚定，可直接前往核验。'),
        );
      default:
        return (
          statusCode != null
              ? tr('Request failed (HTTP $statusCode).', '请求失败（HTTP $statusCode）。')
              : tr('Request could not be completed.', '请求未能完成。'),
          serverMessage,
        );
    }
  }
}
