import 'package:fluent_ui/fluent_ui.dart' as fluent;
import 'package:material_ui/material_ui.dart' as material;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/ui_family.dart';
import '../../core/i18n/app_locale.dart';
import 'adaptive_icons.dart';

/// 语义化横幅级别
enum AppBannerSeverity { info, success, warning, error }

/// 自适应主题色读取工具（绝不在 Fluent 树下调 Material 主题，也不在 Material 树下调 Fluent 主题）。
class AppColors {
  static Color textPrimary(BuildContext context, AppUiFamily ui) {
    if (ui == AppUiFamily.fluent) {
      return fluent.FluentTheme.of(context).typography.body?.color ??
          const Color(0xFF1A1A1A);
    }
    return material.Theme.of(context).colorScheme.onSurface;
  }

  static Color textSecondary(BuildContext context, AppUiFamily ui) {
    if (ui == AppUiFamily.fluent) {
      return fluent.FluentTheme.of(context)
          .resources
          .textFillColorSecondary;
    }
    return material.Theme.of(context).colorScheme.onSurfaceVariant;
  }

  static Color accent(BuildContext context, AppUiFamily ui) {
    if (ui == AppUiFamily.fluent) {
      return fluent.FluentTheme.of(context).accentColor;
    }
    return material.Theme.of(context).colorScheme.primary;
  }

  static Color surfaceSubtle(BuildContext context, AppUiFamily ui) {
    if (ui == AppUiFamily.fluent) {
      return fluent.FluentTheme.of(context)
          .resources
          .subtleFillColorSecondary;
    }
    return material.Theme.of(context).colorScheme.surfaceContainerHighest;
  }

  static Color border(BuildContext context, AppUiFamily ui) {
    if (ui == AppUiFamily.fluent) {
      return fluent.FluentTheme.of(context).resources.cardStrokeColorDefault;
    }
    return material.Theme.of(context).colorScheme.outlineVariant;
  }

  static Color success(BuildContext context, AppUiFamily ui) {
    final dark = isDark(context, ui);
    return dark ? const Color(0xFF6CCB5F) : const Color(0xFF107C10);
  }

  static Color warning(BuildContext context, AppUiFamily ui) {
    final dark = isDark(context, ui);
    return dark ? const Color(0xFFFCE100) : const Color(0xFF9D5D00);
  }

  static Color danger(BuildContext context, AppUiFamily ui) {
    final dark = isDark(context, ui);
    return dark ? const Color(0xFFFF99A4) : const Color(0xFFC42B1C);
  }

  static bool isDark(BuildContext context, AppUiFamily ui) {
    if (ui == AppUiFamily.fluent) {
      return fluent.FluentTheme.of(context).brightness == Brightness.dark;
    }
    return material.Theme.of(context).brightness == Brightness.dark;
  }
}

/// 统一页面容器：Fluent 用 ScaffoldPage + PageHeader，Material You 用 Scaffold + AppBar。
class AppPageScaffold extends ConsumerWidget {
  const AppPageScaffold({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.actions = const <Widget>[],
    this.showBack = false,
    this.onBack,
    this.maxWidth = 960,
    this.scrollable = true,
    this.padding = const EdgeInsets.all(16),
  });

  final String title;
  final String? subtitle;
  final Widget body;
  final List<Widget> actions;
  final bool showBack;
  final VoidCallback? onBack;
  final double maxWidth;
  final bool scrollable;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    final constrained = Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(padding: padding, child: body),
      ),
    );

    if (ui == AppUiFamily.fluent) {
      final header = fluent.PageHeader(
        leading: showBack
            ? Padding(
                padding: const EdgeInsets.only(right: 8),
                child: fluent.IconButton(
                  icon: Icon(AppIcons.back(ui), size: 16),
                  onPressed: onBack ?? () => Navigator.of(context).maybePop(),
                ),
              )
            : null,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
            if (subtitle != null && subtitle!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  subtitle!,
                  style: fluent.FluentTheme.of(context).typography.caption,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
        commandBar: actions.isEmpty
            ? null
            : Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: actions,
              ),
      );

      if (scrollable) {
        return fluent.ScaffoldPage(
          header: header,
          content: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 32),
            child: constrained,
          ),
        );
      }
      return fluent.ScaffoldPage(
        header: header,
        content: constrained,
      );
    }

    // Material You (Android)
    return material.Scaffold(
      appBar: material.AppBar(
        automaticallyImplyLeading: false,
        leading: showBack
            ? material.IconButton(
                icon: Icon(AppIcons.back(ui)),
                onPressed: onBack ?? () => Navigator.of(context).maybePop(),
              )
            : null,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (subtitle != null && subtitle!.isNotEmpty)
              Text(
                subtitle!,
                style: material.Theme.of(context).textTheme.bodySmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        actions: actions.isEmpty
            ? null
            : <Widget>[
                ...actions,
                const SizedBox(width: 8),
              ],
      ),
      body: SafeArea(
        top: false,
        child: scrollable
            ? SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 32),
                child: constrained,
              )
            : constrained,
      ),
    );
  }
}

/// 统一卡片原语
class AppCard extends ConsumerWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.onTap,
  });

  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    if (ui == AppUiFamily.fluent) {
      final card = fluent.Card(padding: padding, child: child);
      if (onTap == null) return card;
      return GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: card,
        ),
      );
    }

    return material.Card.outlined(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: onTap != null
          ? material.InkWell(
              onTap: onTap,
              child: Padding(padding: padding, child: child),
            )
          : Padding(padding: padding, child: child),
    );
  }
}

/// 主按钮
class AppPrimaryButton extends ConsumerWidget {
  const AppPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    final effective = loading ? null : onPressed;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (loading) ...<Widget>[
          SizedBox(
            width: 14,
            height: 14,
            child: ui == AppUiFamily.fluent
                ? const fluent.ProgressRing(strokeWidth: 2)
                : const material.CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
        ] else if (icon != null) ...<Widget>[
          Icon(icon, size: 16),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(label, overflow: TextOverflow.ellipsis),
        ),
      ],
    );

    if (ui == AppUiFamily.fluent) {
      return fluent.FilledButton(onPressed: effective, child: content);
    }
    return material.FilledButton(onPressed: effective, child: content);
  }
}

/// 次要按钮
class AppSecondaryButton extends ConsumerWidget {
  const AppSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (icon != null) ...<Widget>[
          Icon(icon, size: 16),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(label, overflow: TextOverflow.ellipsis),
        ),
      ],
    );

    if (ui == AppUiFamily.fluent) {
      return fluent.Button(onPressed: onPressed, child: content);
    }
    return material.OutlinedButton(onPressed: onPressed, child: content);
  }
}

/// 危险动作按钮（恢复覆盖、退出登录等）
class AppDangerButton extends ConsumerWidget {
  const AppDangerButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    final dangerColor = AppColors.danger(context, ui);
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (icon != null) ...<Widget>[
          Icon(icon, size: 16, color: dangerColor),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: dangerColor),
          ),
        ),
      ],
    );

    if (ui == AppUiFamily.fluent) {
      return fluent.Button(onPressed: onPressed, child: content);
    }
    return material.OutlinedButton(
      onPressed: onPressed,
      style: material.OutlinedButton.styleFrom(
        side: BorderSide(color: dangerColor),
      ),
      child: content,
    );
  }
}

/// 图标按钮
class AppIconButton extends ConsumerWidget {
  const AppIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    if (ui == AppUiFamily.fluent) {
      final btn = fluent.IconButton(
        icon: Icon(icon, size: 16),
        onPressed: onPressed,
      );
      if (tooltip == null) return btn;
      return fluent.Tooltip(message: tooltip!, child: btn);
    }
    return material.IconButton(
      icon: Icon(icon),
      onPressed: onPressed,
      tooltip: tooltip,
    );
  }
}

/// 统一文本输入框
class AppTextField extends ConsumerWidget {
  const AppTextField({
    super.key,
    required this.controller,
    this.label,
    this.placeholder,
    this.maxLines = 1,
    this.minLines,
    this.obscureText = false,
    this.enabled = true,
    this.keyboardType,
    this.onChanged,
    this.onSubmitted,
    this.errorText,
  });

  final TextEditingController controller;
  final String? label;
  final String? placeholder;
  final int maxLines;
  final int? minLines;
  final bool obscureText;
  final bool enabled;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final String? errorText;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    if (ui == AppUiFamily.fluent) {
      final box = fluent.TextBox(
        controller: controller,
        placeholder: placeholder,
        maxLines: obscureText ? 1 : maxLines,
        minLines: obscureText ? 1 : minLines,
        obscureText: obscureText,
        enabled: enabled,
        keyboardType: keyboardType,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (label != null && label!.isNotEmpty)
            fluent.InfoLabel(label: label!, child: box)
          else
            box,
          if (errorText != null && errorText!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                errorText!,
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.danger(context, ui),
                ),
              ),
            ),
        ],
      );
    }

    return material.TextField(
      controller: controller,
      maxLines: obscureText ? 1 : maxLines,
      minLines: obscureText ? 1 : minLines,
      obscureText: obscureText,
      enabled: enabled,
      keyboardType: keyboardType,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      decoration: material.InputDecoration(
        labelText: label,
        hintText: placeholder,
        errorText: errorText,
        border: const material.OutlineInputBorder(),
        alignLabelWithHint: maxLines > 1,
      ),
    );
  }
}

/// 语义化提示条（同时包含图标与文字）
class AppBanner extends ConsumerWidget {
  const AppBanner({
    super.key,
    required this.title,
    this.content,
    this.severity = AppBannerSeverity.info,
    this.action,
  });

  final String title;
  final String? content;
  final AppBannerSeverity severity;
  final Widget? action;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    if (ui == AppUiFamily.fluent) {
      final fluentSeverity = switch (severity) {
        AppBannerSeverity.info => fluent.InfoBarSeverity.info,
        AppBannerSeverity.success => fluent.InfoBarSeverity.success,
        AppBannerSeverity.warning => fluent.InfoBarSeverity.warning,
        AppBannerSeverity.error => fluent.InfoBarSeverity.error,
      };
      return fluent.InfoBar(
        title: Text(title),
        content: content != null ? Text(content!) : null,
        severity: fluentSeverity,
        action: action,
        isLong: content != null && content!.length > 40,
      );
    }

    final scheme = material.Theme.of(context).colorScheme;
    final (Color bg, Color fg, IconData icon) = switch (severity) {
      AppBannerSeverity.info => (
          scheme.secondaryContainer,
          scheme.onSecondaryContainer,
          AppIcons.info(ui),
        ),
      AppBannerSeverity.success => (
          const Color(0xFF107C10).withValues(alpha: 0.14),
          AppColors.success(context, ui),
          AppIcons.verify(ui),
        ),
      AppBannerSeverity.warning => (
          const Color(0xFF9D5D00).withValues(alpha: 0.14),
          AppColors.warning(context, ui),
          AppIcons.warning(ui),
        ),
      AppBannerSeverity.error => (
          scheme.errorContainer,
          scheme.onErrorContainer,
          AppIcons.error(ui),
        ),
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, color: fg, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(fontWeight: FontWeight.w600, color: fg),
                ),
                if (content != null && content!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(content!, style: TextStyle(color: fg, fontSize: 13)),
                ],
                if (action != null) ...<Widget>[
                  const SizedBox(height: 8),
                  action!,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 统一开关行
class AppSwitchTile extends ConsumerWidget {
  const AppSwitchTile({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(
                  subtitle!,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary(context, ui),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        if (ui == AppUiFamily.fluent)
          fluent.ToggleSwitch(checked: value, onChanged: onChanged)
        else
          material.Switch(value: value, onChanged: onChanged),
      ],
    );
  }
}

/// 统一标签/筛选胶囊
class AppChip extends ConsumerWidget {
  const AppChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.onDeleted,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    if (ui == AppUiFamily.fluent) {
      final accent = AppColors.accent(context, ui);
      final bg = selected
          ? accent.withValues(alpha: 0.18)
          : AppColors.surfaceSubtle(context, ui);
      final borderColor = selected ? accent : AppColors.border(context, ui);
      return GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
              if (onDeleted != null) ...<Widget>[
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: onDeleted,
                  child: const Icon(fluent.FluentIcons.chrome_close, size: 10),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (onDeleted != null) {
      return material.InputChip(
        label: Text(label, overflow: TextOverflow.ellipsis),
        selected: selected,
        onPressed: onTap,
        onDeleted: onDeleted,
      );
    }
    return material.FilterChip(
      label: Text(label, overflow: TextOverflow.ellipsis),
      selected: selected,
      onSelected: onTap == null ? null : (_) => onTap!(),
    );
  }
}

/// 统一下拉选择器
class AppDropdown<T> extends ConsumerWidget {
  const AppDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.labelBuilder,
    required this.onChanged,
    this.label,
  });

  final T value;
  final List<T> items;
  final String Function(T item) labelBuilder;
  final ValueChanged<T?>? onChanged;
  final String? label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    if (ui == AppUiFamily.fluent) {
      final combo = fluent.ComboBox<T>(
        value: value,
        isExpanded: true,
        items: items
            .map(
              (item) => fluent.ComboBoxItem<T>(
                value: item,
                child: Text(
                  labelBuilder(item),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            )
            .toList(growable: false),
        onChanged: onChanged,
      );
      if (label != null && label!.isNotEmpty) {
        return fluent.InfoLabel(label: label!, child: combo);
      }
      return combo;
    }

    return material.DropdownButtonFormField<T>(
      initialValue: value,
      isExpanded: true,
      decoration: material.InputDecoration(
        labelText: label,
        border: const material.OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
      items: items
          .map(
            (item) => material.DropdownMenuItem<T>(
              value: item,
              child: Text(
                labelBuilder(item),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(growable: false),
      onChanged: onChanged,
    );
  }
}

/// 统一可选择文本（Fluent 下使用 fluent.SelectableText，Material You 下使用 material.SelectableText）
class AppSelectableText extends ConsumerWidget {
  const AppSelectableText(
    this.data, {
    super.key,
    this.style,
    this.maxLines,
  });

  final String data;
  final TextStyle? style;
  final int? maxLines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    if (ui == AppUiFamily.fluent) {
      return fluent.SelectableText(
        data,
        style: style,
        maxLines: maxLines,
      );
    }
    return material.SelectableText(
      data,
      style: style,
      maxLines: maxLines,
    );
  }
}

/// 统一加载指示器
class AppProgress extends ConsumerWidget {
  const AppProgress({super.key, this.label});

  final String? label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (ui == AppUiFamily.fluent)
              const fluent.ProgressRing()
            else
              const material.CircularProgressIndicator(),
            if (label != null && label!.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Text(label!),
            ],
          ],
        ),
      ),
    );
  }
}

/// 统一分割线
class AppDivider extends ConsumerWidget {
  const AppDivider({super.key, this.height = 16});

  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(uiFamilyProvider);
    if (ui == AppUiFamily.fluent) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: height / 2),
        child: const fluent.Divider(),
      );
    }
    return material.Divider(height: height);
  }
}

/// 统一确认弹窗（Fluent 用 ContentDialog，Material You 用 AlertDialog）
Future<bool> showAppConfirmDialog({
  required BuildContext context,
  required AppUiFamily ui,
  required String title,
  required String message,
  String? confirmLabel,
  String? cancelLabel,
  bool isDanger = false,
}) async {
  final effectiveConfirm = confirmLabel ?? tr('Confirm', '确认');
  final effectiveCancel = cancelLabel ?? tr('Cancel', '取消');
  if (ui == AppUiFamily.fluent) {
    final result = await fluent.showDialog<bool>(
      context: context,
      builder: (ctx) => fluent.ContentDialog(
        title: Text(title),
        content: Text(message),
        actions: <Widget>[
          fluent.Button(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(effectiveCancel),
          ),
          fluent.FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(effectiveConfirm),
          ),
        ],
      ),
    );
    return result == true;
  }

  final result = await material.showDialog<bool>(
    context: context,
    builder: (ctx) => material.AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: <Widget>[
        material.TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(effectiveCancel),
        ),
        material.FilledButton(
          style: isDanger
              ? material.FilledButton.styleFrom(
                  backgroundColor: material.Theme.of(ctx).colorScheme.error,
                  foregroundColor: material.Theme.of(ctx).colorScheme.onError,
                )
              : null,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(effectiveConfirm),
        ),
      ],
    ),
  );
  return result == true;
}

/// 统一自定义内容弹窗
Future<T?> showAppCustomDialog<T>({
  required BuildContext context,
  required AppUiFamily ui,
  required String title,
  required Widget content,
  required List<Widget> Function(BuildContext dialogContext) actionsBuilder,
}) {
  if (ui == AppUiFamily.fluent) {
    return fluent.showDialog<T>(
      context: context,
      builder: (ctx) => fluent.ContentDialog(
        title: Text(title),
        content: SingleChildScrollView(child: content),
        actions: actionsBuilder(ctx),
      ),
    );
  }
  return material.showDialog<T>(
    context: context,
    builder: (ctx) => material.AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(child: content),
      actions: actionsBuilder(ctx),
    ),
  );
}

/// 统一轻提示（Fluent 用 displayInfoBar，Material You 用 SnackBar）
void showAppToast(
  BuildContext context,
  AppUiFamily ui,
  String message, {
  AppBannerSeverity severity = AppBannerSeverity.info,
}) {
  if (!context.mounted) return;
  if (ui == AppUiFamily.fluent) {
    final fluentSeverity = switch (severity) {
      AppBannerSeverity.info => fluent.InfoBarSeverity.info,
      AppBannerSeverity.success => fluent.InfoBarSeverity.success,
      AppBannerSeverity.warning => fluent.InfoBarSeverity.warning,
      AppBannerSeverity.error => fluent.InfoBarSeverity.error,
    };
    fluent.displayInfoBar(
      context,
      builder: (ctx, close) => fluent.InfoBar(
        title: Text(message),
        severity: fluentSeverity,
        action: fluent.IconButton(
          icon: const Icon(fluent.FluentIcons.clear, size: 12),
          onPressed: close,
        ),
      ),
    );
    return;
  }

  final messenger = material.ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    material.SnackBar(content: Text(message)),
  );
}
