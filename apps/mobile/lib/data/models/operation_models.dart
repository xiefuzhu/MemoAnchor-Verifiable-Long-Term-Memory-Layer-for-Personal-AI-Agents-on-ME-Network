import 'common_models.dart';

/// 待签名交易准备结果（POST /snapshots、POST /actions/anchor）
class PreparedModel {
  const PreparedModel({
    required this.chainId,
    required this.registry,
    required this.kind,
    required this.operationId,
    required this.version,
    required this.root,
    required this.tx,
    this.digest,
  });

  factory PreparedModel.fromJson(Map<String, dynamic> json) {
    return PreparedModel(
      chainId: (json['chainId'] as num?)?.toInt() ?? 0,
      registry: json['registry'] as String? ?? '',
      kind: json['kind'] as String? ?? 'snapshot',
      operationId: json['operationId'] as String? ?? '',
      version: (json['version'] as num?)?.toInt() ?? 0,
      root: json['root'] as String? ?? '',
      digest: json['digest'] as String?,
      tx: TxData.fromJson(json['tx'] as Map<String, dynamic>),
    );
  }

  final int chainId;
  final String registry;
  final String kind; // snapshot | action
  final String operationId;
  final int version;
  final String root;
  final String? digest;
  final TxData tx;
}

/// 交易确认结果（POST /confirm）
class ConfirmationModel {
  const ConfirmationModel({
    required this.status,
    required this.operationId,
    required this.txHash,
  });

  factory ConfirmationModel.fromJson(Map<String, dynamic> json) {
    return ConfirmationModel(
      status: json['status'] as String? ?? 'pending',
      operationId: json['operationId'] as String? ?? '',
      txHash: json['txHash'] as String? ?? '',
    );
  }

  bool get isConfirmed => status == 'confirmed';

  final String status; // pending | confirmed
  final String operationId;
  final String txHash;
}

/// GET /operation 联合返回：Prepared 或 Confirmation
sealed class OperationResult {
  const OperationResult();

  factory OperationResult.fromJson(Map<String, dynamic> json) {
    if (json.containsKey('txHash') && json.containsKey('status')) {
      return OperationConfirmation(ConfirmationModel.fromJson(json));
    }
    return OperationPrepared(PreparedModel.fromJson(json));
  }
}

class OperationPrepared extends OperationResult {
  const OperationPrepared(this.prepared);

  final PreparedModel prepared;
}

class OperationConfirmation extends OperationResult {
  const OperationConfirmation(this.confirmation);

  final ConfirmationModel confirmation;
}

/// 可移植工具回执（GET /actions/receipt）
class ToolReceiptModel {
  const ToolReceiptModel({
    required this.owner,
    required this.agentId,
    required this.id,
    required this.tool,
    required this.summary,
    required this.source,
    required this.at,
    required this.version,
    required this.root,
    required this.inputHash,
    required this.outputHash,
    required this.salt,
    required this.digest,
    required this.rawJson,
    this.txHash,
  });

  factory ToolReceiptModel.fromJson(Map<String, dynamic> json) {
    final copied = deepCopyMap(json);
    return ToolReceiptModel(
      owner: copied['owner'] as String? ?? '',
      agentId: copied['agentId'] as String? ?? '',
      id: copied['id'] as String? ?? '',
      tool: copied['tool'] as String? ?? '',
      summary: copied['summary'] as String? ?? '',
      source: copied['source'] as String? ?? 'agent',
      at: copied['at'] as String? ?? '',
      version: (copied['version'] as num?)?.toInt() ?? 0,
      root: copied['root'] as String? ?? '',
      inputHash: copied['inputHash'] as String? ?? '',
      outputHash: copied['outputHash'] as String? ?? '',
      salt: copied['salt'] as String? ?? '',
      digest: copied['digest'] as String? ?? '',
      txHash: copied['txHash'] as String?,
      rawJson: copied,
    );
  }

  Map<String, dynamic> toVerificationJson() => deepCopyMap(rawJson);

  final String owner;
  final String agentId;
  final String id;
  final String tool;
  final String summary;
  final String source; // agent | reported
  final String at;
  final int version;
  final String root;
  final String inputHash;
  final String outputHash;
  final String salt;
  final String digest;
  final String? txHash;
  final Map<String, dynamic> rawJson;
}

/// ME-DA 批次数据摘要
class DaPacketModel {
  const DaPacketModel({
    required this.networkId,
    required this.namespace,
    required this.shareVersion,
    required this.size,
    required this.commitment,
    required this.sha256,
    required this.data,
  });

  factory DaPacketModel.fromJson(Map<String, dynamic> json) {
    return DaPacketModel(
      networkId: json['networkId'] as String? ?? 'me-da',
      namespace: json['namespace'] as String? ?? '',
      shareVersion: (json['shareVersion'] as num?)?.toInt() ?? 0,
      size: (json['size'] as num?)?.toInt() ?? 0,
      commitment: json['commitment'] as String? ?? '',
      sha256: json['sha256'] as String? ?? '',
      data: json['data'] as String? ?? '',
    );
  }

  final String networkId;
  final String namespace;
  final int shareVersion;
  final int size;
  final String commitment;
  final String sha256;
  final String data;
}

/// ME-DA 真实发布证明（signedTxHash 与 blobTxHash 保留无 0x 原格式）
class DaPublicationModel {
  const DaPublicationModel({
    required this.networkId,
    required this.height,
    required this.index,
    required this.blockHash,
    required this.signer,
    required this.signedTxHash,
    required this.blobTxHash,
    required this.gasUsed,
    required this.source,
  });

  factory DaPublicationModel.fromJson(Map<String, dynamic> json) {
    return DaPublicationModel(
      networkId: json['networkId'] as String? ?? 'me-da',
      height: (json['height'] as num?)?.toInt() ?? 0,
      index: (json['index'] as num?)?.toInt() ?? 0,
      blockHash: json['blockHash'] as String? ?? '',
      signer: json['signer'] as String? ?? '',
      signedTxHash: json['signedTxHash'] as String? ?? '',
      blobTxHash: json['blobTxHash'] as String? ?? '',
      gasUsed: json['gasUsed']?.toString() ?? '',
      source: json['source'] as String? ?? '',
    );
  }

  final String networkId;
  final int height;
  final int index;
  final String blockHash;
  final String signer;
  final String signedTxHash;
  final String blobTxHash;
  final String gasUsed;
  final String source;
}

/// GET /actions/da 联合结果
sealed class DaEvidenceModel {
  const DaEvidenceModel({
    required this.fromVersion,
    required this.toVersion,
    required this.packet,
  });

  factory DaEvidenceModel.fromJson(Map<String, dynamic> json) {
    final fromVersion = (json['fromVersion'] as num?)?.toInt() ?? 0;
    final toVersion = (json['toVersion'] as num?)?.toInt() ?? 0;
    final packet = DaPacketModel.fromJson(json['packet'] as Map<String, dynamic>);
    final status = json['status'] as String? ?? 'prepared';
    if (status == 'verified' && json['publication'] is Map<String, dynamic>) {
      return DaEvidenceVerified(
        fromVersion: fromVersion,
        toVersion: toVersion,
        packet: packet,
        height: (json['height'] as num?)?.toInt() ?? 0,
        publication: DaPublicationModel.fromJson(
          json['publication'] as Map<String, dynamic>,
        ),
      );
    }
    if (status == 'not_found') {
      return DaEvidenceNotFound(
        fromVersion: fromVersion,
        toVersion: toVersion,
        packet: packet,
        height: (json['height'] as num?)?.toInt() ?? 0,
      );
    }
    return DaEvidencePrepared(
      fromVersion: fromVersion,
      toVersion: toVersion,
      packet: packet,
    );
  }

  final int fromVersion;
  final int toVersion;
  final DaPacketModel packet;
}

class DaEvidencePrepared extends DaEvidenceModel {
  const DaEvidencePrepared({
    required super.fromVersion,
    required super.toVersion,
    required super.packet,
  });
}

class DaEvidenceNotFound extends DaEvidenceModel {
  const DaEvidenceNotFound({
    required super.fromVersion,
    required super.toVersion,
    required super.packet,
    required this.height,
  });

  final int height;
}

class DaEvidenceVerified extends DaEvidenceModel {
  const DaEvidenceVerified({
    required super.fromVersion,
    required super.toVersion,
    required super.packet,
    required this.height,
    required this.publication,
  });

  final int height;
  final DaPublicationModel publication;
}
