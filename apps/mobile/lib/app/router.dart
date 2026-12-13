import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/providers.dart';
import '../data/models/common_models.dart';
import '../features/audit/audit_detail_page.dart';
import '../features/audit/audit_list_page.dart';
import '../features/auth/login_page.dart';
import '../features/connect/connect_page.dart';
import '../features/history/diff_page.dart';
import '../features/history/history_detail_page.dart';
import '../features/history/history_list_page.dart';
import '../features/home/home_page.dart';
import '../features/memory/memory_list_page.dart';
import '../features/memory/note_detail_page.dart';
import '../features/memory/note_edit_page.dart';
import '../features/memory/remember_page.dart';
import '../features/profile/backup_page.dart';
import '../features/profile/profile_page.dart';
import '../features/recall/recall_page.dart';
import '../features/transaction/transaction_page.dart';
import 'fluent/fluent_shell_scaffold.dart';
import 'material/material_shell_scaffold.dart';
import 'ui_family.dart';

/// 全局声明式路由（覆盖第 4 节全部 14 条路由 + 双 UI 4 常驻入口壳层 + 守卫）
final routerProvider = Provider<GoRouter>((ref) {
  final ui = ref.watch(uiFamilyProvider);
  final refreshNotifier = ValueNotifier<int>(0);
  ref.onDispose(refreshNotifier.dispose);

  ref.listen(
    sessionControllerProvider.select(
      (s) => (s.isConnected, s.needsLogin, s.isWorkspaceReady, s.workspaceEpoch),
    ),
    (_, _) => refreshNotifier.value++,
  );

  return GoRouter(
    initialLocation: '/connect',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final session = ref.read(sessionControllerProvider);
      final location = state.matchedLocation;

      if (!session.isConnected || session.policy?.isConfigInvalid == true) {
        return location == '/connect' ? null : '/connect';
      }

      if (session.needsLogin) {
        if (location == '/login' || location == '/connect') return null;
        return '/login';
      }

      if (session.isWorkspaceReady && location == '/login') {
        return '/home';
      }

      return null;
    },
    routes: <RouteBase>[
      GoRoute(
        path: '/connect',
        builder: (context, state) => const ConnectPage(),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginPage(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return switch (ui) {
            AppUiFamily.fluent =>
              FluentShellScaffold(navigationShell: navigationShell),
            AppUiFamily.materialYou =>
              MaterialShellScaffold(navigationShell: navigationShell),
          };
        },
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/home',
                builder: (context, state) => const HomePage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/memory',
                builder: (context, state) => const MemoryListPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/audit',
                builder: (context, state) => const AuditListPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/profile',
                builder: (context, state) => const ProfilePage(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/memory/:id',
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          final extra = state.extra;
          if (extra is Map<String, dynamic>) {
            return NoteDetailPage(
              noteId: id,
              readonlyNote: extra['note'] as NoteModel?,
              readonlySiblings: extra['siblings'] as List<NoteModel>?,
              readonlyVersion: extra['version'] as int?,
            );
          }
          return NoteDetailPage(noteId: id);
        },
      ),
      GoRoute(
        path: '/edit',
        builder: (context, state) {
          final existing = state.extra is NoteModel ? state.extra as NoteModel : null;
          return NoteEditPage(existing: existing);
        },
      ),
      GoRoute(
        path: '/remember',
        builder: (context, state) => const RememberPage(),
      ),
      GoRoute(
        path: '/recall',
        builder: (context, state) => const RecallPage(),
      ),
      GoRoute(
        path: '/history',
        builder: (context, state) => const HistoryListPage(),
      ),
      GoRoute(
        path: '/history/:version',
        builder: (context, state) {
          final v = int.tryParse(state.pathParameters['version'] ?? '') ?? 1;
          return HistoryDetailPage(version: v);
        },
      ),
      GoRoute(
        path: '/diff',
        builder: (context, state) {
          final from = int.tryParse(state.uri.queryParameters['from'] ?? '');
          final to = int.tryParse(state.uri.queryParameters['to'] ?? '');
          return DiffPage(initialFrom: from, initialTo: to);
        },
      ),
      GoRoute(
        path: '/audit/:id',
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          return AuditDetailPage(actionId: id);
        },
      ),
      GoRoute(
        path: '/transaction',
        builder: (context, state) => const TransactionPage(),
      ),
      GoRoute(
        path: '/backup',
        builder: (context, state) => const BackupPage(),
      ),
    ],
  );
});
