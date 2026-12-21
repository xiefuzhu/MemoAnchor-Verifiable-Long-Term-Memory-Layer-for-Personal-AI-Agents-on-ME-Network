import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memo_anchor/app/app_root.dart';
import 'package:memo_anchor/app/ui_family.dart';
import 'package:memo_anchor/core/i18n/app_locale.dart';
import 'package:memo_anchor/core/network/api_client.dart';
import 'package:memo_anchor/core/providers.dart';
import 'package:memo_anchor/core/session/kv_store.dart';
import 'package:memo_anchor/shared/ui/adaptive_icons.dart';

class _FixtureHttpAdapter implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    Map<String, dynamic> payload;
    if (path == '/health') {
      payload = <String, dynamic>{
        'mode': 'mock',
        'chainId': 0,
        'registry': '0x0000000000000000000000000000000000000000',
        'agentId': 'personal',
        'recall': 'text',
        'demoOwner': '0x1111111111111111111111111111111111111111',
      };
    } else if (path == '/memory') {
      payload = <String, dynamic>{
        'owner': '0x1111111111111111111111111111111111111111',
        'agentId': 'personal',
        'head': 2,
        'version': 2,
        'dirty': false,
        'restoredFrom': null,
        'notes': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'n1',
            'title': '旅行偏好',
            'body': '跨城出差优先直达高铁，上午十点之后出发。',
            'tags': <String>['出行', '交通'],
            'links': <String>[],
            'updatedAt': '2026-12-12T02:00:00.000Z',
          },
          <String, dynamic>{
            'id': 'n2',
            'title': '杭州项目',
            'body': '下周需要去杭州，与产品组确认原型。',
            'tags': <String>['项目'],
            'links': <String>['n1'],
            'updatedAt': '2026-12-12T03:00:00.000Z',
          },
        ],
        'snapshots': <Map<String, dynamic>>[
          <String, dynamic>{
            'version': 2,
            'root': '0x${'2' * 64}',
            'parentRoot': '0x${'1' * 64}',
            'txHash': '0x${'b' * 64}',
            'createdAt': '2026-12-12T05:00:00.000Z',
            'noteCount': 2,
            'restoredFrom': null,
            'status': 'current',
          },
        ],
        'actions': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': '0x${'3' * 64}',
            'tool': 'travel.plan',
            'summary': '生成杭州出差行程草案',
            'at': '2026-12-12T06:00:00.000Z',
            'version': 2,
            'root': '0x${'2' * 64}',
            'digest': '0x${'4' * 64}',
            'txHash': '0x${'c' * 64}',
            'status': 'verified',
          },
        ],
      };
    } else if (path == '/identity') {
      payload = <String, dynamic>{
        'address': '0x1111111111111111111111111111111111111111',
        'meAddress': '',
        'status': 'unavailable',
      };
    } else {
      payload = <String, dynamic>{
        'mode': 'text',
        'hits': <dynamic>[],
      };
    }

    return ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }
}

Future<void> _pumpDualUiSmoke(
  WidgetTester tester, {
  required AppUiFamily uiFamily,
  required Size surfaceSize,
  AppThemeMode themeMode = AppThemeMode.light,
}) async {
  tester.view.physicalSize = surfaceSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final dio = Dio()..httpClientAdapter = _FixtureHttpAdapter();
  final prefs = MemoryPrefsStore();
  await prefs.setString('memoanchor.theme_mode', themeMode.name);

  await tester.pumpWidget(
    ProviderScope(
      overrides: <dynamic>[
        uiFamilyProvider.overrideWithValue(uiFamily),
        prefsStoreProvider.overrideWithValue(prefs),
        secureKvStoreProvider.overrideWithValue(MemorySecureKvStore()),
        apiClientProvider.overrideWithValue(
          ApiClient(baseUrl: 'http://127.0.0.1:8787', dio: dio),
        ),
      ].cast(),
      child: const MemoAnchorApp(),
    ),
  );
  await tester.pumpAndSettle();

  // 1. 初始落在 /connect 连接页（默认英文）
  expect(find.text('Connect to MemoAnchor Service'), findsOneWidget);
  expect(find.text('Read /health & Connect'), findsOneWidget);

  // 2. 点击连接进入 /home 首页
  final connectBtn = find.text('Read /health & Connect');
  await tester.ensureVisible(connectBtn);
  await tester.tap(connectBtn);
  await tester.pumpAndSettle();

  expect(find.text('MemoAnchor Workspace'), findsOneWidget);
  expect(find.text('2 notes'), findsOneWidget);
  expect(find.textContaining('Sample Mode'), findsWidgets);

  // 3. 切换四个常驻导航入口：Memory -> 笔记详情 -> 返回 -> Audit -> Settings
  await tester.tap(find.text('Memory').first);
  await tester.pumpAndSettle();
  expect(find.text('旅行偏好'), findsOneWidget);
  expect(find.text('杭州项目'), findsOneWidget);

  await tester.ensureVisible(find.text('杭州项目'));
  await tester.tap(find.text('杭州项目'));
  await tester.pumpAndSettle();
  expect(find.text('Linked Notes (1)'), findsOneWidget);
  await tester.tap(find.byIcon(AppIcons.back(uiFamily)).first);
  await tester.pumpAndSettle();

  await tester.tap(find.text('Audit').first);
  await tester.pumpAndSettle();
  expect(find.text('travel.plan'), findsOneWidget);

  await tester.tap(find.text('Settings').first);
  await tester.pumpAndSettle();
  expect(find.text('Profile & Settings'), findsOneWidget);
  expect(find.textContaining(uiFamily.displayName), findsWidgets);
}

void main() {
  testWidgets('Fluent UI（Windows / macOS 桌面端）浅色主题核心流程零异常', (tester) async {
    await _pumpDualUiSmoke(
      tester,
      uiFamily: AppUiFamily.fluent,
      surfaceSize: const Size(1280, 800),
      themeMode: AppThemeMode.light,
    );
  });

  testWidgets('Fluent UI（Windows / macOS 桌面端）深色主题核心流程零异常', (tester) async {
    await _pumpDualUiSmoke(
      tester,
      uiFamily: AppUiFamily.fluent,
      surfaceSize: const Size(1100, 720),
      themeMode: AppThemeMode.dark,
    );
  });

  testWidgets('Material You（Android 移动端）小屏 360x780 + 1.35x 大字号浅色零溢出',
      (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.35;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pumpDualUiSmoke(
      tester,
      uiFamily: AppUiFamily.materialYou,
      surfaceSize: const Size(360, 780),
      themeMode: AppThemeMode.light,
    );
  });

  testWidgets('Material You（Android 移动端）深色主题大屏 NavigationRail 核心流程零异常',
      (tester) async {
    await _pumpDualUiSmoke(
      tester,
      uiFamily: AppUiFamily.materialYou,
      surfaceSize: const Size(900, 700),
      themeMode: AppThemeMode.dark,
    );
  });

  testWidgets('默认使用英文，连接页与设置页均可实时切换中英文并持久化', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() {
      AppLocaleState.current = AppLocale.en;
    });

    final dio = Dio()..httpClientAdapter = _FixtureHttpAdapter();
    final prefs = MemoryPrefsStore();

    await tester.pumpWidget(
      ProviderScope(
        overrides: <dynamic>[
          uiFamilyProvider.overrideWithValue(AppUiFamily.fluent),
          prefsStoreProvider.overrideWithValue(prefs),
          secureKvStoreProvider.overrideWithValue(MemorySecureKvStore()),
          apiClientProvider.overrideWithValue(
            ApiClient(baseUrl: 'http://127.0.0.1:8787', dio: dio),
          ),
        ].cast(),
        child: const MemoAnchorApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 默认英文
    expect(find.text('Connect to MemoAnchor Service'), findsOneWidget);
    expect(find.text('中文'), findsOneWidget);

    // 连接页一键切到中文
    await tester.tap(find.text('中文'));
    await tester.pumpAndSettle();
    expect(find.text('连接 MemoAnchor 服务'), findsOneWidget);
    expect(prefs.getString('memoanchor.app_locale'), 'zh');

    // 进入工作台并检查中文导航，再进入设置页切换回英文
    await tester.tap(find.text('读取 /health 并连接'));
    await tester.pumpAndSettle();
    expect(find.text('MemoAnchor 工作台'), findsOneWidget);

    await tester.tap(find.text('我的').first);
    await tester.pumpAndSettle();
    expect(find.text('我的与环境设置'), findsOneWidget);

    // 打开语言下拉框切回 English
    final langDropdown = find.text('简体中文');
    await tester.ensureVisible(langDropdown);
    await tester.tap(langDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();

    expect(find.text('Profile & Settings'), findsOneWidget);
    expect(prefs.getString('memoanchor.app_locale'), 'en');
  });
}
