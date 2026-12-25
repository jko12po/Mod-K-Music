import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:kgka_music_hl/config/app_config.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/models/app_version.dart';
import 'package:kgka_music_hl/services/app_update_service.dart';
import 'package:kgka_music_hl/services/music_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppConfig.loadQiUpdateUrl();
    const channel = MethodChannel('kgka_music_hl/update');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'downloadAndInstallApk') return null;
      return null;
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
  });

  test('作者归属区分原作者与新开发者祈', () {
    expect(AppUpdateChannel.original.developer, contains('小埋-XiaoMai'));
    expect(AppUpdateChannel.qi.developer, '祈');
    expect(AppUpdateChannel.original.updateTitle, '原作者更新');
    expect(AppUpdateChannel.qi.updateTitle, '祈更新');
  });

  test('原作者清单默认属于原作者通道', () {
    final info = AppVersionInfo.fromJson({
      'platform': 'android',
      'versionName': '4.0.1',
      'versionCode': 401,
      'updateContent': 'upstream',
      'downloadUrl': 'https://example.com/upstream.apk',
      'forceUpdate': false,
    });
    expect(info.channel, AppUpdateChannel.original);
    expect(info.versionCode, 401);
  });

  test('GitHub Releases 清单解析为祈通道并提取 APK', () {
    final info = AppVersionInfo.fromQiReleaseJson({
      'tag_name': 'v4.1.0',
      'body': '## 祈版更新\nversionCode: 410',
      'assets': [
        {'name': 'notes.txt', 'browser_download_url': 'https://example.com/n.txt'},
        {'name': 'ka-music.apk', 'browser_download_url': 'https://example.com/qi.apk'},
      ],
    });
    expect(info.channel, AppUpdateChannel.qi);
    expect(info.versionName, '4.1.0');
    expect(info.versionCode, 410);
    expect(info.downloadUrl, 'https://example.com/qi.apk');
    expect(info.updateContent, contains('祈版更新'));
  });

  test('iOS 从 GitHub Releases 提取 .ipa 资产而非 .apk', () {
    final info = AppVersionInfo.fromQiReleaseJson(
      {
        'tag_name': 'v4.1.3',
        'body': '祈版 iOS 更新\nversionCode: 413',
        'assets': [
          {
            'name': 'KA-Music-v4.1.3.apk',
            'browser_download_url': 'https://example.com/qi-413.apk',
          },
          {
            'name': 'KA-Music-v4.1.3.ipa',
            'browser_download_url': 'https://example.com/qi-413.ipa',
          },
        ],
      },
      platform: AppUpdatePlatform.ios,
    );
    expect(info.channel, AppUpdateChannel.qi);
    expect(info.platform, AppUpdatePlatform.ios.apiValue);
    expect(info.versionName, '4.1.3');
    expect(info.versionCode, 413);
    expect(info.downloadUrl, 'https://example.com/qi-413.ipa');
  });

  test('双通道独立检测：原作者失败时祈仍可返回更新', () async {
    await AppConfig.saveQiUpdateUrl('https://example.com/qi-update.json');
    final client = MockClient((request) async {
      if (request.url.path == '/mobile/app/versions/latest') {
        return Response('{"error":"upstream down"}', 500);
      }
      if (request.url.toString() == 'https://example.com/qi-update.json') {
        return Response(
          jsonEncode({
            'versionName': '4.2.0',
            'versionCode': 420,
            'updateContent': '祈的更新',
            'downloadUrl': 'https://example.com/qi-420.apk',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return Response('not found', 404);
    });
    final api = MusicApi(ApiClient(client: client));
    final result = await AppUpdateService(api).checkAllUpdates(
      includeOriginal: true,
    );

    expect(result.original, isNull);
    expect(result.originalError, isNotNull);
    expect(result.qi, isNotNull);
    expect(result.qi!.channel, AppUpdateChannel.qi);
    expect(result.qi!.versionName, '4.2.0');
    expect(result.qiConfigured, isTrue);
    expect(result.hasUpdate, isTrue);
  });

  test('一键更新走原生下载安装通道', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final calls = <MethodCall>[];
    const channel = MethodChannel('kgka_music_hl/update');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    final api = MusicApi(ApiClient(client: MockClient((_) async => Response('{}', 200))));
    final version = AppVersionInfo(
      platform: 'android',
      versionName: '4.2.0',
      versionCode: 420,
      updateContent: '',
      downloadUrl: 'https://example.com/qi-420.apk',
      forceUpdate: false,
      channel: AppUpdateChannel.qi,
    );
    await AppUpdateService(api).downloadAndInstall(version);

    expect(calls, hasLength(1));
    expect(calls.first.method, 'downloadAndInstallApk');
    expect(calls.first.arguments['url'], 'https://example.com/qi-420.apk');
    expect(calls.first.arguments['fileName'], 'ka_music_qi_420.apk');
  });
}
