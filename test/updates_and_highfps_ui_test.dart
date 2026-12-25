import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:kgka_music_hl/controllers/theme_controller.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/models/app_version.dart';
import 'package:kgka_music_hl/services/app_update_service.dart';
import 'package:kgka_music_hl/services/music_api.dart';
import 'package:kgka_music_hl/services/performance_settings.dart';
import 'package:kgka_music_hl/ui/pages/about_page.dart';
import 'package:kgka_music_hl/ui/pages/performance_settings_page.dart';
import 'package:kgka_music_hl/ui/widgets/app_update_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await PerformanceSettings.instance.load();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const display = MethodChannel('kgka_music_hl/display');
    const update = MethodChannel('kgka_music_hl/update');
    messenger.setMockMethodCallHandler(display, (call) async {
      if (call.method == 'getMaxRefreshRate') return 120.0;
      if (call.method == 'setHighRefreshRate') return true;
      return null;
    });
    messenger.setMockMethodCallHandler(update, (call) async => null);
    addTearDown(() {
      messenger.setMockMethodCallHandler(display, null);
      messenger.setMockMethodCallHandler(update, null);
    });
  });

  testWidgets('关于页只保留应用信息、检查更新与致敬原作者', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final theme = ThemeController();
    final api = MusicApi(
      ApiClient(client: MockClient((_) async => Response('{}', 200))),
    );
    try {
      await tester.pumpWidget(MaterialApp(home: AboutPage(api: api)));
      await tester.pumpAndSettle();

      expect(find.text('应用名称'), findsOneWidget);
      expect(find.text('版本号'), findsOneWidget);
      expect(find.text('检查更新'), findsOneWidget);
      expect(find.text('致敬原作者'), findsOneWidget);
      expect(find.text('小埋-XiaoMai，其他Github开发者'), findsOneWidget);
      expect(find.textContaining('开发者：祈'), findsOneWidget);
      expect(find.textContaining('登录'), findsNothing);
      expect(find.text('服务地址'), findsNothing);
      expect(find.text('祈更新源'), findsNothing);
      expect(find.text('更新通道'), findsNothing);
      expect(find.textContaining('umr-xiaomai'), findsNothing);
    } finally {
      theme.dispose();
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('性能设置提供 120 帧高刷开关', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await tester.pumpWidget(const MaterialApp(home: PerformanceSettingsPage()));
      await tester.pumpAndSettle();

      expect(find.text('120 帧高刷'), findsOneWidget);
      expect(find.textContaining('120Hz'), findsOneWidget);

      expect(PerformanceSettings.instance.highRefreshRate, isFalse);
      await tester.tap(find.text('120 帧高刷'));
      await tester.pumpAndSettle();
      expect(PerformanceSettings.instance.highRefreshRate, isTrue);
      expect(PerformanceSettings.instance.lock60fps, isFalse);

      await tester.tap(find.text('120 帧高刷'));
      await tester.pumpAndSettle();
      expect(PerformanceSettings.instance.highRefreshRate, isFalse);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('更新面板显示新版本与立即更新，不显示 GitHub 登录', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final api = MusicApi(
      ApiClient(client: MockClient((_) async => Response('{}', 200))),
    );
    final service = AppUpdateService(api);
    final version = AppVersionInfo(
      platform: 'android',
      versionName: '9.9.9',
      versionCode: 999,
      updateContent: '测试更新',
      downloadUrl: 'https://example.com/a.apk',
      forceUpdate: false,
      channel: AppUpdateChannel.qi,
    );
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAppUpdatesSheet(
                  context: context,
                  service: service,
                  result: AppUpdateCheckResult(qi: version),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.textContaining('发现新版本 v9.9.9'), findsOneWidget);
      expect(find.text('立即更新'), findsOneWidget);
      expect(find.textContaining('登录'), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
