/// 深拷贝 JSON 值，确保核验与复验材料不被外部修改污染。
dynamic deepCopyJson(dynamic value) {
  if (value is Map) {
    return value.map<String, dynamic>(
      (dynamic k, dynamic v) => MapEntry<String, dynamic>(k.toString(), deepCopyJson(v)),
    );
  }
  if (value is List) {
    return value.map<dynamic>(deepCopyJson).toList();
  }
  return value;
}

Map<String, dynamic> deepCopyMap(Map<String, dynamic> map) {
  return deepCopyJson(map) as Map<String, dynamic>;
}

/// 服务健康与能力响应（GET /health）
class HealthModel {
  const HealthModel({
    required this.mode,
    required this.chainId,
    required this.registry,
    required this.agentId,
    required this.recall,
    this.demoOwner,
    this.readOnly,
    this.mePass,
  });

  factory HealthModel.fromJson(Map<String, dynamic> json) {
    return HealthModel(
      mode: json['mode'] as String? ?? '',
      chainId: (json['chainId'] as num?)?.toInt() ?? -1,
      registry: json['registry'] as String? ?? '',
      agentId: json['agentId'] as String? ?? '',
      recall: json['recall'] as String? ?? 'text',
      demoOwner: json['demoOwner'] as String?,
      readOnly: json['readOnly'] as bool?,
      mePass: json['mePass'] as String?,
    );
  }

  final String mode; // mock | local | me
  final int chainId;
  final String registry;
  final String agentId;
  final String recall; // text | model
  final String? demoOwner;
  final bool? readOnly;
  final String? mePass; // off | sandbox | configured
}

/// 公开 ME ID 关联查询结果（GET /identity）
class IdentityModel {
  const IdentityModel({
    required this.address,
    required this.meAddress,
    required this.status,
    this.via,
  });

  factory IdentityModel.fromJson(Map<String, dynamic> json) {
    return IdentityModel(
      address: json['address'] as String? ?? '',
      meAddress: json['meAddress'] as String? ?? '',
      status: json['status'] as String? ?? 'unavailable',
      via: json['via'] as String?,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'address': address,
        'meAddress': meAddress,
        'status': status,
        if (via != null) 'via': via,
      };

  final String address;
  final String meAddress;
  final String status; // linked | unlinked | unavailable
  final String? via; // main | sub
}

/// 原始待签名交易载荷
class TxData {
  const TxData({
    required this.from,
    required this.to,
    required this.data,
    required this.value,
    required this.rawJson,
  });

  factory TxData.fromJson(Map<String, dynamic> json) {
    return TxData(
      from: json['from'] as String? ?? '',
      to: json['to'] as String? ?? '',
      data: json['data'] as String? ?? '',
      value: json['value'] as String? ?? '',
      rawJson: deepCopyMap(json),
    );
  }

  final String from;
  final String to;
  final String data;
  final String value;
  final Map<String, dynamic> rawJson;
}

/// 记忆笔记模型（完整保留原始 JSON，避免核验时篡改字段缺省状态）
class NoteModel {
  const NoteModel({
    required this.id,
    required this.title,
    required this.body,
    required this.tags,
    required this.links,
    required this.updatedAt,
    required this.rawJson,
    this.origin,
  });

  factory NoteModel.fromJson(Map<String, dynamic> json) {
    final copied = deepCopyMap(json);
    return NoteModel(
      id: copied['id'] as String? ?? '',
      title: copied['title'] as String? ?? '',
      body: copied['body'] as String? ?? '',
      tags: (copied['tags'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic e) => e.toString())
          .toList(growable: false),
      links: (copied['links'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic e) => e.toString())
          .toList(growable: false),
      updatedAt: copied['updatedAt'] as String? ?? '',
      origin: copied['origin'] as String?,
      rawJson: copied,
    );
  }

  final String id;
  final String title;
  final String body;
  final List<String> tags;
  final List<String> links;
  final String updatedAt;
  final String? origin; // 'agent' 或缺省(null)
  final Map<String, dynamic> rawJson;

  bool get isAgentOrigin => origin == 'agent';

  /// 用于 POST /verify 的原件 JSON（绝不补 origin: null，保留原始顺序和空白）
  Map<String, dynamic> toVerificationJson() => deepCopyMap(rawJson);

  /// 深复制并生成篡改演练副本（绝不改动原件）
  NoteModel tamperedCopyWith({
    String? title,
    String? body,
    List<String>? tags,
    List<String>? links,
  }) {
    final mutated = deepCopyMap(rawJson);
    if (title != null) mutated['title'] = title;
    if (body != null) mutated['body'] = body;
    if (tags != null) mutated['tags'] = List<String>.from(tags);
    if (links != null) mutated['links'] = List<String>.from(links);
    return NoteModel.fromJson(mutated);
  }
}

/// 手工保存笔记入参（区分省略 tags/links 与显式传空数组 []）
class NoteInput {
  const NoteInput({
    required this.title,
    required this.body,
    this.id,
    this.tags,
    this.links,
  });

  final String? id;
  final String title;
  final String body;
  final List<String>? tags;
  final List<String>? links;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      if (id != null && id!.isNotEmpty) 'id': id,
      'title': title,
      'body': body,
      if (tags != null) 'tags': tags,
      if (links != null) 'links': links,
    };
  }
}

/// 快照版本摘要
class SnapshotModel {
  const SnapshotModel({
    required this.version,
    required this.root,
    required this.parentRoot,
    required this.txHash,
    required this.createdAt,
    required this.noteCount,
    required this.status,
    this.restoredFrom,
  });

  factory SnapshotModel.fromJson(Map<String, dynamic> json) {
    return SnapshotModel(
      version: (json['version'] as num?)?.toInt() ?? 0,
      root: json['root'] as String? ?? '',
      parentRoot: json['parentRoot'] as String? ?? '',
      txHash: json['txHash'] as String? ?? '',
      createdAt: json['createdAt'] as String? ?? '',
      noteCount: (json['noteCount'] as num?)?.toInt() ?? 0,
      restoredFrom: (json['restoredFrom'] as num?)?.toInt(),
      status: json['status'] as String? ?? 'unavailable',
    );
  }

  final int version;
  final String root;
  final String parentRoot;
  final String txHash;
  final String createdAt;
  final int noteCount;
  final int? restoredFrom;
  final String status; // current | historical | mismatch | unavailable
}

/// 操作回执摘要
class ActionModel {
  const ActionModel({
    required this.id,
    required this.tool,
    required this.summary,
    required this.at,
    required this.version,
    required this.root,
    required this.digest,
    required this.status,
    this.source,
    this.txHash,
  });

  factory ActionModel.fromJson(Map<String, dynamic> json) {
    return ActionModel(
      id: json['id'] as String? ?? '',
      tool: json['tool'] as String? ?? '',
      summary: json['summary'] as String? ?? '',
      at: json['at'] as String? ?? '',
      version: (json['version'] as num?)?.toInt() ?? 0,
      root: json['root'] as String? ?? '',
      source: json['source'] as String?,
      digest: json['digest'] as String? ?? '',
      txHash: json['txHash'] as String?,
      status: json['status'] as String? ?? 'local',
    );
  }

  final String id;
  final String tool;
  final String summary;
  final String at;
  final int version;
  final String root;
  final String? source; // agent | reported | null(来源未知)
  final String digest;
  final String? txHash;
  final String status; // local | verified | mismatch | unavailable
}

/// 候选快照信息（无 txHash，未上链）
class CandidateModel {
  const CandidateModel({
    required this.version,
    required this.root,
    required this.createdAt,
  });

  factory CandidateModel.fromJson(Map<String, dynamic> json) {
    return CandidateModel(
      version: (json['version'] as num?)?.toInt() ?? 0,
      root: json['root'] as String? ?? '',
      createdAt: json['createdAt'] as String? ?? '',
    );
  }

  final int version;
  final String root;
  final String createdAt;
}

/// 工作区记忆视图（GET /memory）
class MemoryModel {
  const MemoryModel({
    required this.owner,
    required this.agentId,
    required this.head,
    required this.version,
    required this.dirty,
    required this.restoredFrom,
    required this.notes,
    required this.snapshots,
    required this.actions,
    this.candidate,
  });

  factory MemoryModel.fromJson(Map<String, dynamic> json) {
    return MemoryModel(
      owner: json['owner'] as String? ?? '',
      agentId: json['agentId'] as String? ?? '',
      head: (json['head'] as num?)?.toInt(),
      version: (json['version'] as num?)?.toInt() ?? 0,
      dirty: json['dirty'] as bool? ?? false,
      restoredFrom: (json['restoredFrom'] as num?)?.toInt(),
      notes: (json['notes'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic e) => NoteModel.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      snapshots: (json['snapshots'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic e) => SnapshotModel.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      actions: (json['actions'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic e) => ActionModel.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      candidate: json['candidate'] is Map<String, dynamic>
          ? CandidateModel.fromJson(json['candidate'] as Map<String, dynamic>)
          : null,
    );
  }

  final String owner;
  final String agentId;
  final int? head;
  final int version;
  final bool dirty;
  final int? restoredFrom;
  final List<NoteModel> notes;
  final List<SnapshotModel> snapshots;
  final List<ActionModel> actions;
  final CandidateModel? candidate;
}
