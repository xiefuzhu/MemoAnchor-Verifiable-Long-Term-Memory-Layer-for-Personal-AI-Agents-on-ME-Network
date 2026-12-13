import 'common_models.dart';

/// 加密迁移备份封装（保留原始结构）
class BackupEnvelope {
  const BackupEnvelope({
    required this.format,
    required this.rawJson,
  });

  factory BackupEnvelope.fromJson(Map<String, dynamic> json) {
    final copied = deepCopyMap(json);
    return BackupEnvelope(
      format: copied['format'] as String? ?? '',
      rawJson: copied,
    );
  }

  Map<String, dynamic> toJson() => deepCopyMap(rawJson);

  final String format;
  final Map<String, dynamic> rawJson;
}

/// Markdown 导出单页
class MarkdownPage {
  const MarkdownPage({
    required this.id,
    required this.markdown,
  });

  factory MarkdownPage.fromJson(Map<String, dynamic> json) {
    return MarkdownPage(
      id: json['id'] as String? ?? '',
      markdown: json['markdown'] as String? ?? '',
    );
  }

  final String id;
  final String markdown;
}

/// GET /notes/export 响应
class MarkdownExportModel {
  const MarkdownExportModel({
    required this.index,
    required this.pages,
  });

  factory MarkdownExportModel.fromJson(Map<String, dynamic> json) {
    return MarkdownExportModel(
      index: json['index'] as String? ?? '',
      pages: (json['pages'] as List<dynamic>? ?? const <dynamic>[])
          .map((dynamic e) => MarkdownPage.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
    );
  }

  final String index;
  final List<MarkdownPage> pages;
}
