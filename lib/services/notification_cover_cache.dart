import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// 把网络封面下载到本地缓存，供系统媒体通知使用。
///
/// Android 的 MediaSession / 通知栏不会自行下载网络图片：`MediaItem.artUri`
/// 必须是本地文件 URI，否则系统下载失败后回退成 App 图标（表现为「通知里
/// 只有软件图标、没有歌的封面」）。这里负责把 `song.coverUrl` 落盘并返回
/// `file://` 地址。
class NotificationCoverCache {
  NotificationCoverCache({http.Client? client})
    : _client = client ?? http.Client();

  final http.Client _client;

  /// 已落盘的封面：封面 URL -> 本地文件路径。避免重复下载。
  final Map<String, String> _ready = <String, String>{};

  /// 正在下载的封面：封面 URL -> Future，合并并发请求。
  final Map<String, Future<String?>> _inflight = <String, Future<String?>>{};

  Directory? _dir;
  bool _dirReady = false;

  static const _maxCachedFiles = 80;

  Future<Directory?> _ensureDir() async {
    if (_dirReady) return _dir;
    _dirReady = true;
    try {
      // 优先用 getTemporaryDirectory：在 Android 上它直接对应 App 的 cache 目录，
      // 比 getApplicationCacheDirectory 兼容性更好（后者在部分 ROM 上返回失败）。
      Directory base;
      try {
        base = await getApplicationCacheDirectory();
      } catch (_) {
        base = await getTemporaryDirectory();
      }
      final dir = Directory('${base.path}/notif_cover');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _dir = dir;
      // release 包里 debugPrint 会被移除，这里用 print 保留诊断输出。
      print('[KA Music][cover-cache] 缓存目录就绪: ${dir.path}');
    } catch (error) {
      print('[KA Music][cover-cache] 创建缓存目录失败: $error');
      _dir = null;
    }
    return _dir;
  }

  String _fileNameFor(String url) {
    // 用 URL 的哈希做文件名，规避非法字符与超长路径。
    final hash = url.hashCode.toUnsigned(32).toRadixString(16);
    final ext = url.toLowerCase().contains('.png') ? 'png' : 'jpg';
    return 'cover_$hash.$ext';
  }

  /// 返回本地 `file://` 地址；失败返回 null（调用方回退到网络 URL）。
  Future<String?> resolve(String? coverUrl) async {
    if (coverUrl == null || coverUrl.trim().isEmpty) return null;
    final url = coverUrl.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      // 已经是本地路径，直接返回。
      final file = File(url);
      if (await file.exists()) return file.uri.toString();
      return null;
    }

    final cached = _ready[url];
    if (cached != null) {
      final file = File(cached);
      if (await file.exists()) return file.uri.toString();
      _ready.remove(url);
    }

    final pending = _inflight[url];
    if (pending != null) return pending;

    final future = _download(url);
    _inflight[url] = future;
    try {
      return await future;
    } finally {
      _inflight.remove(url);
    }
  }

  Future<String?> _download(String url) async {
    final dir = await _ensureDir();
    if (dir == null) return null;
    final target = File('${dir.path}/${_fileNameFor(url)}');
    try {
      if (await target.exists() && await target.length() > 0) {
        _ready[url] = target.path;
        print('[KA Music][cover-cache] 命中已有文件: ${target.path}');
        return target.uri.toString();
      }
      print('[KA Music][cover-cache] 开始下载: $url');
      final response = await _client
          .get(Uri.parse(url), headers: const {'User-Agent': 'KA Music'})
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        print('[KA Music][cover-cache] 下载失败 status=${response.statusCode}');
        return null;
      }
      await target.writeAsBytes(response.bodyBytes, flush: true);
      _ready[url] = target.path;
      print('[KA Music][cover-cache] 下载完成: ${target.path} (${response.bodyBytes.length} bytes)');
      unawaited(_prune(dir));
      return target.uri.toString();
    } catch (error) {
      print('[KA Music][cover-cache] 下载异常 $url: $error');
      return null;
    }
  }

  /// 控制缓存体积：超出上限时删除最旧的文件。
  Future<void> _prune(Directory dir) async {
    try {
      final files = await dir
          .list()
          .where((entity) => entity is File)
          .cast<File>()
          .toList();
      if (files.length <= _maxCachedFiles) return;
      files.sort(
        (a, b) => a.statSync().modified.compareTo(b.statSync().modified),
      );
      final removeCount = files.length - _maxCachedFiles;
      for (var i = 0; i < removeCount; i++) {
        try {
          await files[i].delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  void dispose() {
    _client.close();
    _ready.clear();
    _inflight.clear();
  }
}
