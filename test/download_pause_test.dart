import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kgka_music_hl/controllers/download_controller.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/download_service.dart';
import 'package:kgka_music_hl/services/download_metadata_writer.dart';
import 'package:kgka_music_hl/services/music_api.dart';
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
}
