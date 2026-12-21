import 'dart:convert';

import '../i18n/app_locale.dart';

/// 严格对齐 apps/api/src/input.ts 的客户端输入校验器。
class InputValidator {
  static const int maxShortLength = 120;
  static const int maxBodyLength = 32000;
  static const int maxPasswordLength = 1024;
  static const int maxRequestBytes = 32 * 1024 * 1024; // 32 MiB

  static final RegExp _evmAddressRegExp = RegExp(r'^0x[0-9a-fA-F]{40}$');
  static final RegExp _meAddressRegExp = RegExp(r'^me1[0-9a-z]{20,90}$');
  static final RegExp _hex32RegExp = RegExp(r'^0x[0-9a-fA-F]{64}$');
  static final RegExp _sig65RegExp = RegExp(r'^0x[0-9a-fA-F]{130}$');

  static bool isValidEvmAddress(String value) =>
      _evmAddressRegExp.hasMatch(value.trim());

  static bool isValidWalletAddress(String value) {
    final trimmed = value.trim();
    return _evmAddressRegExp.hasMatch(trimmed) ||
        _meAddressRegExp.hasMatch(trimmed);
  }

  static bool isValidHash32(String value) =>
      _hex32RegExp.hasMatch(value.trim());

  static bool isValidSignature65(String value) =>
      _sig65RegExp.hasMatch(value.trim());

  static String? validateBaseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return tr('Please enter the backend API URL.', '请输入后端服务地址。');
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return tr('Please enter a valid http:// or https:// URL.', '请输入有效的 http:// 或 https:// 地址。');
    }
    return null;
  }

  static String? validateAgentId(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > maxShortLength) {
      return tr(
        'Agent ID must be 1 to $maxShortLength characters.',
        'Agent ID 长度需为 1 至 $maxShortLength 个字符。',
      );
    }
    if (trimmed.contains('\n') || trimmed.contains('\r')) {
      return tr('Agent ID cannot contain line breaks.', 'Agent ID 不能包含换行符。');
    }
    return null;
  }

  static String? validateTitle(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > maxShortLength) {
      return tr(
        'Title must be 1 to $maxShortLength characters.',
        '标题长度需为 1 至 $maxShortLength 个字符。',
      );
    }
    return null;
  }

  static String? validateBody(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > maxBodyLength) {
      return tr(
        'Body must be 1 to $maxBodyLength characters.',
        '正文长度需为 1 至 $maxBodyLength 个字符。',
      );
    }
    return null;
  }

  static String? validateTagOrLink(String raw, {String? label}) {
    final trimmed = raw.trim();
    final field = label ?? tr('Tag', '标签');
    if (trimmed.isEmpty || trimmed.length > maxShortLength) {
      return tr(
        '$field must be 1 to $maxShortLength characters.',
        '$field长度需为 1 至 $maxShortLength 个字符。',
      );
    }
    return null;
  }

  /// 自然语言记住原话：保留原文不 trim，但不能全为空白且 1..32000 字符。
  static String? validateRememberText(String raw) {
    if (raw.isEmpty || raw.trim().isEmpty) {
      return tr(
        'Please enter something for the agent to remember (cannot be blank).',
        '请输入想让 Agent 记住的内容（不能全为空白）。',
      );
    }
    if (raw.length > maxBodyLength) {
      return tr(
        'Input cannot exceed $maxBodyLength characters.',
        '输入原话不能超过 $maxBodyLength 个字符。',
      );
    }
    return null;
  }

  static String? validateQuery(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > maxBodyLength) {
      return tr(
        'Query must be 1 to $maxBodyLength characters.',
        '检索问题长度需为 1 至 $maxBodyLength 个字符。',
      );
    }
    return null;
  }

  static String? validatePassword(String raw) {
    if (raw.isEmpty || raw.length > maxPasswordLength) {
      return tr(
        'Backup passphrase must be 1 to $maxPasswordLength characters.',
        '备份口令长度需为 1 至 $maxPasswordLength 个字符。',
      );
    }
    return null;
  }

  static String? validatePositiveIntString(
    String raw, {
    String? label,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final parsed = int.tryParse(trimmed);
    final field = label ?? tr('Value', '数值');
    if (parsed == null || parsed <= 0) {
      return tr('$field must be a positive integer.', '$field必须为正整数。');
    }
    return null;
  }

  static String? validatePayloadSize(String jsonText) {
    final bytes = utf8.encode(jsonText).length;
    if (bytes > maxRequestBytes) {
      return tr(
        'Payload exceeds the 32 MiB server limit. Please reduce file size.',
        '请求体积超过服务端 32 MiB 限制，请缩减文件内容。',
      );
    }
    return null;
  }

  /// Markdown 导出文件名安全校验，防止路径越界。
  static bool isSafeExportFileId(String id) {
    if (id.isEmpty || id.length > maxShortLength) return false;
    if (id.contains('..') ||
        id.contains('/') ||
        id.contains('\\') ||
        id.contains(':')) {
      return false;
    }
    return RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(id);
  }
}
