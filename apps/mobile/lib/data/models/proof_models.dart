import 'common_models.dart';

/// 单条笔记 Merkle 包含证明
class NoteProofModel {
  const NoteProofModel({
    required this.root,
    required this.operationId,
    required this.txHash,
    required this.salt,
    required this.leafIndex,
    required this.siblings,
    required this.rawJson,
  });

  factory NoteProofModel.fromJson(Map<String, dynamic> json) {
    final copied = deepCopyMap(json);
    return NoteProofModel(
      root: copied['root'] as String? ?? '',
      operationId: copied['operationId'] as String? ?? '',
      txHash: copied['txHash'] as String? ?? '',
      salt: copied['salt'] as String? ?? '',
      leafIndex: (copied['leafIndex'] as num?)?.toInt() ?? 0,
      siblings: (copied['siblings'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic e) => e.toString())
          .toList(growable: false),
      rawJson: copied,
    );
  }

  final String root;
  final String operationId;
  final String txHash;
  final String salt;
  final int leafIndex;
  final List<String> siblings;
  final Map<String, dynamic> rawJson;

  Map<String, dynamic> toVerificationJson() => deepCopyMap(rawJson);
}

/// 笔记级变更项（用于 Diff、Remembered、Verify mismatch）
class NoteChangeModel {
  const NoteChangeModel({
    required this.id,
    required this.kind,
    required this.fields,
    required this.rawJson,
    this.before,
    this.after,
  });

  factory NoteChangeModel.fromJson(Map<String, dynamic> json) {
    final copied = deepCopyMap(json);
    return NoteChangeModel(
      id: copied['id'] as String? ?? '',
      kind: copied['kind'] as String? ?? 'updated',
      before: copied['before'] is Map<String, dynamic>
          ? NoteModel.fromJson(copied['before'] as Map<String, dynamic>)
          : null,
      after: copied['after'] is Map<String, dynamic>
          ? NoteModel.fromJson(copied['after'] as Map<String, dynamic>)
          : null,
      fields: (copied['fields'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic e) => e.toString())
          .toList(growable: false),
      rawJson: copied,
    );
  }

  final String id;
  final String kind; // added | updated | removed
  final NoteModel? before;
  final NoteModel? after;
  final List<String> fields;
  final Map<String, dynamic> rawJson;
}

/// 版本对比端点元数据
class RevisionModel {
  const RevisionModel({
    required this.version,
    required this.root,
    required this.status,
    required this.restoredFrom,
  });

  factory RevisionModel.fromJson(Map<String, dynamic> json) {
    return RevisionModel(
      version: (json['version'] as num?)?.toInt(),
      root: json['root'] as String?,
      status: json['status'] as String? ?? 'unavailable',
      restoredFrom: (json['restoredFrom'] as num?)?.toInt(),
    );
  }

  final int? version; // null 表示草稿，0 表示空集
  final String? root;
  final String status; // current | historical | mismatch | unavailable | empty | draft
  final int? restoredFrom;
}

/// 版本差异响应（GET /memory/diff）
class MemoryDiffModel {
  const MemoryDiffModel({
    required this.from,
    required this.to,
    required this.changes,
  });

  factory MemoryDiffModel.fromJson(Map<String, dynamic> json) {
    return MemoryDiffModel(
      from: RevisionModel.fromJson(json['from'] as Map<String, dynamic>),
      to: RevisionModel.fromJson(json['to'] as Map<String, dynamic>),
      changes: (json['changes'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic e) => NoteChangeModel.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
    );
  }

  final RevisionModel from;
  final RevisionModel to;
  final List<NoteChangeModel> changes;
}

/// 完整性核验响应（POST /verify）
class VerificationModel {
  const VerificationModel({
    required this.status,
    required this.version,
    required this.root,
    required this.computedRoot,
    required this.head,
    this.changes,
  });

  factory VerificationModel.fromJson(Map<String, dynamic> json) {
    return VerificationModel(
      status: json['status'] as String? ?? 'unavailable',
      version: (json['version'] as num?)?.toInt() ?? 0,
      root: json['root'] as String? ?? '',
      computedRoot: json['computedRoot'] as String? ?? '',
      head: (json['head'] as num?)?.toInt(),
      changes: json['changes'] is List<dynamic>
          ? (json['changes'] as List<dynamic>)
              .map((dynamic e) => NoteChangeModel.fromJson(e as Map<String, dynamic>))
              .toList(growable: false)
          : null,
    );
  }

  final String status; // current | historical | mismatch | unavailable
  final int version;
  final String root;
  final String computedRoot;
  final int? head;
  final List<NoteChangeModel>? changes;
}

/// 单条检索命中
class RecallHitModel {
  const RecallHitModel({
    required this.note,
    required this.version,
    required this.reason,
    this.proof,
  });

  factory RecallHitModel.fromJson(Map<String, dynamic> json) {
    return RecallHitModel(
      note: NoteModel.fromJson(json['note'] as Map<String, dynamic>),
      version: (json['version'] as num?)?.toInt(),
      reason: json['reason'] as String? ?? '',
      proof: json['proof'] is Map<String, dynamic>
          ? NoteProofModel.fromJson(json['proof'] as Map<String, dynamic>)
          : null,
    );
  }

  final NoteModel note;
  final int? version; // null 表示命中草稿
  final String reason;
  final NoteProofModel? proof;
}

/// 检索响应（保留 rawJson 以便回执独立复验）
class RecallModel {
  const RecallModel({
    required this.mode,
    required this.hits,
    required this.rawJson,
  });

  factory RecallModel.fromJson(Map<String, dynamic> json) {
    final copied = deepCopyMap(json);
    return RecallModel(
      mode: copied['mode'] as String? ?? 'text',
      hits: (copied['hits'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic e) => RecallHitModel.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      rawJson: copied,
    );
  }

  final String mode; // text | model
  final List<RecallHitModel> hits;
  final Map<String, dynamic> rawJson;
}

/// POST /agent/run 响应
class AgentRunResult {
  const AgentRunResult({
    required this.recall,
    required this.action,
  });

  factory AgentRunResult.fromJson(Map<String, dynamic> json) {
    return AgentRunResult(
      recall: RecallModel.fromJson(json['recall'] as Map<String, dynamic>),
      action: ActionModel.fromJson(json['action'] as Map<String, dynamic>),
    );
  }

  final RecallModel recall;
  final ActionModel action;
}

/// POST /agent/remember 联合响应
sealed class RememberedResult {
  const RememberedResult();

  factory RememberedResult.fromJson(Map<String, dynamic> json) {
    final outcome = json['outcome'] as String? ?? 'unchanged';
    if (outcome == 'saved') {
      final rawChanges = (json['changes'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic e) => deepCopyMap(e as Map<String, dynamic>))
          .toList(growable: false);
      return RememberedSaved(
        changes: rawChanges.map(NoteChangeModel.fromJson).toList(growable: false),
        rawChanges: rawChanges,
        action: ActionModel.fromJson(json['action'] as Map<String, dynamic>),
        candidate: CandidateModel.fromJson(json['candidate'] as Map<String, dynamic>),
      );
    }
    return const RememberedUnchanged();
  }
}

class RememberedSaved extends RememberedResult {
  const RememberedSaved({
    required this.changes,
    required this.rawChanges,
    required this.action,
    required this.candidate,
  });

  final List<NoteChangeModel> changes;
  final List<Map<String, dynamic>> rawChanges;
  final ActionModel action;
  final CandidateModel candidate;
}

class RememberedUnchanged extends RememberedResult {
  const RememberedUnchanged();
}
