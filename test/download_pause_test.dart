import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kgka_music_hl/controllers/auth_controller.dart';
import 'package:kgka_music_hl/controllers/player_controller.dart';
import 'package:kgka_music_hl/controllers/theme_controller.dart';
import 'package:kgka_music_hl/controllers/download_controller.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/cache_service.dart';
import 'package:kgka_music_hl/services/download_service.dart';
import 'package:kgka_music_hl/services/download_metadata_writer.dart';
import 'package:kgka_music_hl/services/music_audio_handler.dart';
import 'package:kgka_music_hl/services/music_api.dart';
import 'package:kgka_music_hl/ui/pages/downloaded_songs_page.dart';
import 'package:kgka_music_hl/ui/widgets/download_confirm.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 可控的下载服务：第一次传输挂起，取消时以错误结束（模拟 Dio 取消）。
class _PausableDownloadService extends DownloadService {
  Completer<String>? _pending;
  int transferCount = 0;

  @override
  Future<String> download({
    required Song song,
    required AudioQuality quality,
    required String url,
    required void Function(int received, int total) onProgress,
  }) {
    transferCount++;
    onProgress(50, 100);
    final completer = Completer<String>();
    _pending = completer;
    return completer.future;
  }

  @override
  Future<void> cancel(String cacheKey) async {
    final pending = _pending;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(Exception('cancelled'));
    }
  }

  @override
  Future<DownloadMetadataResult> writeDownloadMetadata({
    required String filePath,
    required Song song,
    String? lyricsText,
    bool saveLyricsFile = false,
  }) async => DownloadMetadataResult(
    tagsWritten: false,
    lyricsEmbedded: false,
    sidecarWritten: false,
  );
}

class _PauseApi extends MusicApi {
  _PauseApi() : super(ApiClient());

  @override
  Future<PlayUrl> songUrl(
    Song song, {
    AudioQuality quality = AudioQuality.standard,
    bool hashOnly = false,
  }) async => PlayUrl(url: 'https://example.com/audio', hash: song.hash);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('暂停下载保留进度，继续下载从断点恢复并重新发起传输', () async {
    SharedPreferences.setMockInitialValues({});
    final service = _PausableDownloadService();
    final controller = DownloadController(service, _PauseApi());
    const song = Song(id: 'p1', hash: 'pause-hash', title: '暂停测试', artist: '歌手');

    final first = controller.download(song, AudioQuality.standard);
    // 等待 songUrl 解析并进入传输，进度回调 50/100。
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(controller.entryFor(song)?.status, DownloadStatus.downloading);
    expect(controller.entryFor(song)?.progress, 0.5);
    expect(service.transferCount, 1);

    await controller.pauseDownload(song);
    await first;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final paused = controller.entryFor(song);
    expect(paused?.status, DownloadStatus.paused);
    expect(paused?.progress, 0.5);
    expect(controller.isDownloaded(song), isFalse);
    expect(controller.downloadedSongs, isEmpty);

    // 暂停状态被持久化，重启后可恢复。
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('ka_music_downloads_index') ?? '';
    expect(saved, contains('"paused":true'));
    final restored = DownloadController(_PausableDownloadService(), _PauseApi());
    await restored.initialize();
    expect(restored.entryFor(song)?.status, DownloadStatus.paused);
    expect(restored.entryFor(song)?.progress, 0.5);

    // 继续下载：重新发起传输，并保留断点进度。
    unawaited(controller.resumeDownload(song));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final resumed = controller.entryFor(song);
    expect(resumed?.status, DownloadStatus.downloading);
    expect(resumed?.progress, 0.5);
    expect(service.transferCount, 2);
  });

  test('取消已暂停的下载会移除条目', () async {
    SharedPreferences.setMockInitialValues({});
    final service = _PausableDownloadService();
    final controller = DownloadController(service, _PauseApi());
    const song = Song(id: 'p2', hash: 'pause-hash-2', title: '取消暂停', artist: '歌手');

    final first = controller.download(song, AudioQuality.standard);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await controller.pauseDownload(song);
    await first;
    await controller.cancelDownload(song);
    expect(controller.entryFor(song), isNull);
    expect(controller.downloadEntries, isEmpty);
  });

  testWidgets('下载前弹出确认框并显示数量与歌曲清单', (tester) async {
    bool? result;
    const songs = [
      Song(id: 'a', hash: 'a', title: '第一首歌', artist: '歌手甲'),
      Song(id: 'b', hash: 'b', title: '第二首歌', artist: '歌手乙'),
      Song(id: 'c', hash: 'c', title: '第三首歌', artist: '歌手丙'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await confirmDownloadSongs(context, songs: songs);
              },
              child: const Text('触发下载'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('触发下载'));
    await tester.pumpAndSettle();

    expect(find.text('本次将下载 3 首歌曲：'), findsOneWidget);
    expect(find.text('第一首歌'), findsOneWidget);
    expect(find.text('第二首歌'), findsOneWidget);
    expect(find.text('第三首歌'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(result, isFalse);

    await tester.tap(find.text('触发下载'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下载'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('已下载页可暂停与继续下载', (tester) async {
    SharedPreferences.setMockInitialValues({});
    const channels = [
      'com.ryanheise.just_audio.methods',
      'com.ryanheise.audio_service.client.methods',
      'com.ryanheise.audio_service.handler.methods',
      'kgka_music_hl/audio_effects',
      'kgka_music_hl/super_lyric',
      'kgka_music_hl/bluetooth_lyrics',
      'kgka_music_hl/desktop_lyrics',
    ];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in channels) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
        if (name == 'com.ryanheise.just_audio.methods') {
          return call.method == 'init' ? {'id': 'dl-test'} : {};
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(MethodChannel(name), null),
      );
    }
    final theme = ThemeController();
    final client = ApiClient();
    final api = _PauseApi();
    final auth = AuthController(api, CacheService());
    final player = PlayerController(api, MusicAudioHandler());
    final service = _PausableDownloadService();
    final controller = DownloadController(service, api);
    addTearDown(() {
      player.dispose();
      auth.dispose();
      client.close();
      theme.dispose();
    });
    await player.settingsRestored;
    const song = Song(id: 'ui1', hash: 'ui-hash', title: '暂停按钮测试', artist: '歌手');
    unawaited(controller.download(song, AudioQuality.standard));
    await tester.pumpWidget(
      MaterialApp(
        home: DownloadedSongsPage(
          api: api,
          auth: auth,
          player: player,
          downloads: controller,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 150));

    expect(find.text('下载中'), findsOneWidget);
    expect(find.byTooltip('暂停下载'), findsOneWidget);
    await tester.tap(find.byTooltip('暂停下载'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.entryFor(song)?.status, DownloadStatus.paused);
    expect(find.text('已暂停'), findsOneWidget);
    expect(find.byTooltip('继续下载'), findsOneWidget);

    await tester.tap(find.byTooltip('继续下载'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(controller.entryFor(song)?.status, DownloadStatus.downloading);
  });
}
