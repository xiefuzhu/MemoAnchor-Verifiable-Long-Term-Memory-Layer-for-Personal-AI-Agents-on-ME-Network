import 'package:fluent_ui/fluent_ui.dart' as fluent;
import 'package:material_ui/material_ui.dart' as material;
import 'package:flutter/widgets.dart';

import '../../app/ui_family.dart';

/// 语义化图标映射：桌面端使用 Segoe Fluent Icons，安卓端使用 Material Rounded Icons。
class AppIcons {
  static IconData home(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.home
      : material.Icons.home_rounded;

  static IconData memory(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.library
      : material.Icons.auto_stories_rounded;

  static IconData audit(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.shield
      : material.Icons.verified_user_rounded;

  static IconData profile(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.contact
      : material.Icons.person_rounded;

  static IconData connect(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.plug_connected
      : material.Icons.dns_rounded;

  static IconData add(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.add
      : material.Icons.add_rounded;

  static IconData edit(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.edit
      : material.Icons.edit_rounded;

  static IconData search(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.search
      : material.Icons.search_rounded;

  static IconData spark(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.lightbulb
      : material.Icons.auto_awesome_rounded;

  static IconData history(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.history
      : material.Icons.history_rounded;

  static IconData diff(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.branch_compare
      : material.Icons.compare_arrows_rounded;

  static IconData verify(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.completed_solid
      : material.Icons.verified_rounded;

  static IconData warning(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.warning
      : material.Icons.warning_amber_rounded;

  static IconData error(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.error_badge
      : material.Icons.error_outline_rounded;

  static IconData info(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.info
      : material.Icons.info_outline_rounded;

  static IconData copy(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.copy
      : material.Icons.content_copy_rounded;

  static IconData refresh(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.refresh
      : material.Icons.refresh_rounded;

  static IconData restore(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.undo
      : material.Icons.restore_rounded;

  static IconData sign(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.permissions
      : material.Icons.draw_rounded;

  static IconData link(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.link
      : material.Icons.link_rounded;

  static IconData backup(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.cloud_download
      : material.Icons.backup_rounded;

  static IconData logout(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.sign_out
      : material.Icons.logout_rounded;

  static IconData back(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.back
      : material.Icons.arrow_back_rounded;

  static IconData chevronRight(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.chevron_right
      : material.Icons.chevron_right_rounded;

  static IconData delete(AppUiFamily ui) => ui == AppUiFamily.fluent
      ? fluent.FluentIcons.delete
      : material.Icons.delete_outline_rounded;
}
