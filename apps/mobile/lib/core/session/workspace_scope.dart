/// 工作区范围（owner + agentId）。
class WorkspaceScope {
  const WorkspaceScope({
    required this.owner,
    required this.agentId,
  });

  final String owner;
  final String agentId;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'owner': owner,
        'agentId': agentId,
      };

  @override
  bool operator ==(Object other) {
    return other is WorkspaceScope &&
        other.owner.toLowerCase() == owner.toLowerCase() &&
        other.agentId == agentId;
  }

  @override
  int get hashCode => Object.hash(owner.toLowerCase(), agentId);
}

/// 工作区隔离键：baseUrl + chainId + registry + owner + agentId。
String buildWorkspaceKey({
  required String baseUrl,
  required int chainId,
  required String registry,
  required String owner,
  required String agentId,
}) {
  final cleanUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), '').toLowerCase();
  return '$cleanUrl|$chainId|${registry.toLowerCase()}|${owner.toLowerCase()}|$agentId';
}

/// 交易恢复阶段（严格防止断线重发）。
enum PendingTxPhase {
  prepared,
  sending,
  confirming,
  unknownResult,
}

/// 待确认交易恢复记录（按 workspaceKey 隔离持久化）。
class PendingOperationRecord {
  const PendingOperationRecord({
    required this.workspaceKey,
    required this.kind,
    required this.operationId,
    required this.version,
    required this.root,
    required this.phase,
    required this.updatedAt,
    this.txHash,
    this.digest,
    this.actionId,
  });

  factory PendingOperationRecord.fromJson(Map<String, dynamic> json) {
    final phaseName = json['phase'] as String? ?? PendingTxPhase.unknownResult.name;
    final phase = PendingTxPhase.values.firstWhere(
      (e) => e.name == phaseName,
      orElse: () => PendingTxPhase.unknownResult,
    );
    return PendingOperationRecord(
      workspaceKey: json['workspaceKey'] as String? ?? '',
      kind: json['kind'] as String? ?? 'snapshot',
      operationId: json['operationId'] as String? ?? '',
      version: (json['version'] as num?)?.toInt() ?? 0,
      root: json['root'] as String? ?? '',
      phase: phase,
      updatedAt: json['updatedAt'] as String? ?? '',
      txHash: json['txHash'] as String?,
      digest: json['digest'] as String?,
      actionId: json['actionId'] as String?,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'workspaceKey': workspaceKey,
        'kind': kind,
        'operationId': operationId,
        'version': version,
        'root': root,
        'phase': phase.name,
        'updatedAt': updatedAt,
        if (txHash != null) 'txHash': txHash,
        if (digest != null) 'digest': digest,
        if (actionId != null) 'actionId': actionId,
      };

  PendingOperationRecord copyWith({
    PendingTxPhase? phase,
    String? txHash,
    String? updatedAt,
  }) {
    return PendingOperationRecord(
      workspaceKey: workspaceKey,
      kind: kind,
      operationId: operationId,
      version: version,
      root: root,
      phase: phase ?? this.phase,
      updatedAt: updatedAt ?? this.updatedAt,
      txHash: txHash ?? this.txHash,
      digest: digest,
      actionId: actionId,
    );
  }

  final String workspaceKey;
  final String kind; // snapshot | action
  final String operationId;
  final int version;
  final String root;
  final PendingTxPhase phase;
  final String updatedAt;
  final String? txHash;
  final String? digest;
  final String? actionId;
}
