import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../app/ui_family.dart';
import '../../core/network/api_failure.dart';
import '../../core/providers.dart';
import '../../core/validation/input_validator.dart';
import '../../data/models/backup_models.dart';
import '../../shared/ui/adaptive_icons.dart';
import '../../shared/ui/adaptive_widgets.dart';
import '../../shared/widgets/error_panel.dart';
import '../memory/memory_controller.dart';

/// `/backup` 导出与加密迁移页
/// 严格分离“明文 Markdown 导出”与“加密备份导出/导入”，导入冲突不预选覆盖方案。
class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key});

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends ConsumerState<BackupPage> {
  final TextEditingController _exportPasswordController = TextEditingController();
  final TextEditingController _importPasswordController = TextEditingController();
  final TextEditingController _importJsonController = TextEditingController();

  bool _busy = false;
  ApiFailure? _error;
  String? _markdownSavedDir;
  MarkdownExportModel? _markdownExport;
  String? _backupJsonText;

  @override
  void dispose() {
    _exportPasswordController.dispose();
    _importPasswordController.dispose();
    _importJsonController.dispose();
    super.dispose();
  }

  /// 明文 Markdown 导出（防路径越界与防静默覆盖已有文件）
  Future<void> _exportMarkdown() async {
    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    if (scope == null || key == null) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final exported = await ref.read(memoryRepositoryProvider).exportNotes(
            scope: scope,
            workspaceKey: key,
          );
      final docsDir = await getApplicationDocumentsDirectory();
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .replaceAll('.', '-');
      final exportRoot =
          Directory(p.join(docsDir.path, 'MemoAnchorExports', 'md-$stamp'));
      final notesDir = Directory(p.join(exportRoot.path, 'notes'));
      await notesDir.create(recursive: true);

      final indexFile = File(p.join(exportRoot.path, 'MEMORY.md'));
      await indexFile.writeAsString(exported.index);

      final canonicalNotesDir = p.canonicalize(notesDir.path);
      for (final page in exported.pages) {
        if (!InputValidator.isSafeExportFileId(page.id)) {
          throw ApiFailure(
            code: 'INVALID_INPUT',
            message: 'Unsafe note ID for filename.',
            userMessage: '检测到不安全的笔记文件名 ID（${page.id}），已中止写入以防路径越界。',
          );
        }
        final targetPath = p.canonicalize(p.join(notesDir.path, '${page.id}.md'));
        if (!p.isWithin(canonicalNotesDir, targetPath)) {
          throw const ApiFailure(
            code: 'INVALID_INPUT',
            message: 'Path traversal blocked.',
            userMessage: '导出文件路径越界，已中止写入。',
          );
        }
        await File(targetPath).writeAsString(page.markdown);
      }

      if (!mounted) return;
      setState(() {
        _markdownExport = exported;
        _markdownSavedDir = exportRoot.path;
        _busy = false;
      });
    } on ApiFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = ApiFailure(
          code: 'EXPORT_IO_ERROR',
          message: e.toString(),
          userMessage: '写入本地 Markdown 导出目录失败，请检查存储权限。',
        );
        _busy = false;
      });
    }
  }

  /// 生成加密迁移包（口令不持久化）
  Future<void> _createBackup() async {
    final pwdErr = InputValidator.validatePassword(_exportPasswordController.text);
    final ui = ref.read(uiFamilyProvider);
    if (pwdErr != null) {
      showAppToast(context, ui, pwdErr, severity: AppBannerSeverity.error);
      return;
    }

    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    if (scope == null || key == null) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final envelope = await ref.read(backupRepositoryProvider).createBackup(
            scope: scope,
            workspaceKey: key,
            password: _exportPasswordController.text,
          );
      final encoded = const JsonEncoder.withIndent('  ').convert(envelope.toJson());
      // 清空内存中的口令输入框
      _exportPasswordController.clear();
      if (!mounted) return;
      setState(() {
        _backupJsonText = encoded;
        _busy = false;
      });
      showAppToast(
        context,
        ui,
        '加密备份已生成（包含已签名快照与已签名回执，不含未签名草稿）。',
        severity: AppBannerSeverity.success,
      );
    } on ApiFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _busy = false;
      });
    }
  }

  /// 导入加密备份：首次省略 onConflict；遇 409 UNSAVED_CHANGES 弹窗让用户三选一。
  Future<void> _importBackup({String? onConflict}) async {
    final ui = ref.read(uiFamilyProvider);
    final pwdErr = InputValidator.validatePassword(_importPasswordController.text);
    if (pwdErr != null) {
      showAppToast(context, ui, pwdErr, severity: AppBannerSeverity.error);
      return;
    }

    final rawText = _importJsonController.text.trim();
    if (rawText.isEmpty) {
      showAppToast(context, ui, '请先粘贴加密备份 JSON 内容。',
          severity: AppBannerSeverity.error);
      return;
    }

    final sizeErr = InputValidator.validatePayloadSize(rawText);
    if (sizeErr != null) {
      showAppToast(context, ui, sizeErr, severity: AppBannerSeverity.error);
      return;
    }

    BackupEnvelope envelope;
    try {
      final parsed = jsonDecode(rawText) as Map<String, dynamic>;
      envelope = BackupEnvelope.fromJson(parsed);
    } catch (_) {
      showAppToast(context, ui, '备份 JSON 解析失败，请确认文件完整。',
          severity: AppBannerSeverity.error);
      return;
    }

    final session = ref.read(sessionControllerProvider);
    final scope = session.scope;
    final key = session.workspaceKey;
    if (scope == null || key == null) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = await ref.read(backupRepositoryProvider).importBackup(
            scope: scope,
            workspaceKey: key,
            password: _importPasswordController.text,
            backup: envelope,
            onConflict: onConflict,
          );
      _importPasswordController.clear();
      await ref.read(memoryControllerProvider.notifier).applyMemory(updated);
      if (!mounted) return;
      setState(() => _busy = false);
      showAppToast(
        context,
        ui,
        updated.dirty
            ? '加密备份导入成功，非冲突本地修改已保留在草稿中（需另行签名）。'
            : '加密备份导入成功，历史与回执已同步。',
        severity: AppBannerSeverity.success,
      );
    } on ApiFailure catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (e.isUnsavedConflict && onConflict == null) {
        final choice = await showAppCustomDialog<String>(
          context: context,
          ui: ui,
          title: '检测到未保存草稿与备份存在冲突（409 UNSAVED_CHANGES）',
          content: const Text(
            '本机未签名草稿与导入的备份改到了同一条笔记或关联目标。系统未预选任何覆盖方案，请明确决定：\n\n'
            '• 取消导入：不写入，保持现状；\n'
            '• 保留本机冲突项（local）：冲突项以本机草稿为准；\n'
            '• 采用备份冲突项（backup）：冲突项采用备份版本。\n\n'
            '无论哪种选择，非冲突的本机编辑仍会保留在草稿中，后续需重新签名。',
          ),
          actionsBuilder: (ctx) => <Widget>[
            AppSecondaryButton(
              label: '取消导入',
              onPressed: () => Navigator.of(ctx).pop('cancel'),
            ),
            AppSecondaryButton(
              label: '保留本机冲突项 (local)',
              onPressed: () => Navigator.of(ctx).pop('local'),
            ),
            AppPrimaryButton(
              label: '采用备份冲突项 (backup)',
              onPressed: () => Navigator.of(ctx).pop('backup'),
            ),
          ],
        );
        if (choice == 'local' || choice == 'backup') {
          await _importBackup(onConflict: choice);
        }
        return;
      }
      setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(uiFamilyProvider);
    final policy = ref.watch(sessionControllerProvider).policy;

    return AppPageScaffold(
      title: '导出与加密迁移',
      subtitle: '明文 Markdown 导出与加密备份严格隔离',
      showBack: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (_error != null) ...<Widget>[
            ErrorPanel(failure: _error!),
            const SizedBox(height: 14),
          ],

          // 1. 明文 Markdown 导出
          if (policy?.canExportMarkdown == true) ...<Widget>[
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    '明文 Markdown 导出（GET /notes/export）',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  const AppBanner(
                    title: '明文导出安全提示',
                    content:
                        '导出的 MEMORY.md 与 notes/<id>.md 为未加密明文，仅用于个人阅读与归档，请勿与加密迁移包混用。每次导出会写入独立时间戳目录，避免覆盖旧文件。',
                    severity: AppBannerSeverity.warning,
                  ),
                  const SizedBox(height: 12),
                  AppSecondaryButton(
                    label: '导出明文 Markdown 到文档目录',
                    icon: AppIcons.backup(ui),
                    onPressed: _busy ? null : _exportMarkdown,
                  ),
                  if (_markdownSavedDir != null && _markdownExport != null) ...<Widget>[
                    const SizedBox(height: 10),
                    AppBanner(
                      title: '已导出 ${_markdownExport!.pages.length} 篇笔记',
                      content: '保存路径：$_markdownSavedDir',
                      severity: AppBannerSeverity.success,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // 2. 加密迁移导出与导入
          if (policy?.canBackupOrImport == true) ...<Widget>[
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    '加密迁移备份导出（POST /backup）',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '采用 scrypt + AES-256-GCM 加密，仅包含已签名快照与已签名回执（不含未签名草稿）。口令不会被本机保存，请使用强口令并妥善保管。',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  AppTextField(
                    controller: _exportPasswordController,
                    label: '设置备份加密口令（1~1024 字符）',
                    placeholder: '请输入强口令',
                    obscureText: true,
                  ),
                  const SizedBox(height: 10),
                  AppPrimaryButton(
                    label: '生成加密备份',
                    icon: AppIcons.backup(ui),
                    loading: _busy,
                    onPressed: _createBackup,
                  ),
                  if (_backupJsonText != null) ...<Widget>[
                    const SizedBox(height: 12),
                    AppSecondaryButton(
                      label: '复制加密备份 JSON',
                      icon: AppIcons.copy(ui),
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: _backupJsonText!),
                        );
                        if (context.mounted) {
                          showAppToast(context, ui, '已复制加密备份 JSON');
                        }
                      },
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    '导入加密备份（POST /import）',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  AppTextField(
                    controller: _importPasswordController,
                    label: '解密口令',
                    placeholder: '输入生成备份时设置的口令',
                    obscureText: true,
                  ),
                  const SizedBox(height: 10),
                  AppTextField(
                    controller: _importJsonController,
                    label: '加密备份 JSON（最大 32 MiB）',
                    placeholder: '粘贴完整的 Backup JSON 对象',
                    minLines: 4,
                    maxLines: 8,
                  ),
                  const SizedBox(height: 12),
                  AppPrimaryButton(
                    label: '校验并导入备份',
                    icon: AppIcons.restore(ui),
                    loading: _busy,
                    onPressed: () => _importBackup(),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
