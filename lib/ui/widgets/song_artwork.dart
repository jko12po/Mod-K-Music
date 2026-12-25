import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/music_models.dart';
import '../../services/cover_service.dart';
import 'artwork.dart';
import '../../services/netease_image_provider.dart';

/// 歌曲封面：在 [Artwork] 外面加了一层"封面获取"。
///
/// - 歌曲自带封面：直接用，并按控件尺寸取合适分辨率（网易云走 `?param=WxH`）
/// - 没有封面：异步补取（目前支持网易云），拿到后自动刷新
///
/// 用法与 [Artwork] 基本一致，只是把 `url` 换成 `song`。
class SongArtwork extends StatefulWidget {
  const SongArtwork({
    super.key,
    required this.song,
    required this.size,
    this.borderRadius = 8,
    this.icon = Icons.music_note_rounded,
    this.cacheWidth,
  });

  final Song song;
  final double size;
  final double borderRadius;
  final IconData icon;

  /// 解码尺寸（像素）。为空时沿用原来的 `size * 2`。
  final int? cacheWidth;

  @override
  State<SongArtwork> createState() => _SongArtworkState();
}

/// 批量预热一批歌曲封面到 Flutter ImageCache。
///
/// 列表页一进来封面是逐张「灰底→出图」，因为每张图都要等
/// 「解析地址 → 下载 → 解码」三步，串行下来第一屏要好几秒。
/// 提前并行预热，等用户看到时大多已命中缓存，观感就是「一进来就有图」。
void precacheSongCovers(
  BuildContext context,
  Iterable<Song> songs, {
  double size = 120,
}) {
  final seen = <String>{};
  var count = 0;
  for (final song in songs) {
    if (count >= 12) break;
    final url = CoverService.sized(song.coverUrl, size);
    if (url == null || url.isEmpty) continue;
    if (!seen.add(url)) continue;
    count++;
    final ImageProvider provider = CoverService.isNeteaseImage(url)
        ? NeteaseImageProvider(url)
        : NetworkImage(url);
    unawaited(
      precacheImage(provider, context).catchError((_) {}),
    );
  }
}

class _SongArtworkState extends State<SongArtwork> {
  String? _url;

  @override
  void initState() {
    super.initState();
    _url = CoverService.instance.resolveSync(widget.song);
    unawaited(_fetchIfNeeded());
  }

  @override
  void didUpdateWidget(covariant SongArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    final songChanged =
        oldWidget.song.hash != widget.song.hash ||
        oldWidget.song.id != widget.song.id ||
        oldWidget.song.coverUrl != widget.song.coverUrl;
    if (!songChanged && oldWidget.size == widget.size) return;
    // didUpdateWidget 之后一定会 rebuild，这里不需要再 setState。
    _url = CoverService.instance.resolveSync(widget.song);
    unawaited(_fetchIfNeeded());
  }

  Future<void> _fetchIfNeeded() async {
    if (_url != null && _url!.isNotEmpty) return;
    final song = widget.song;
    final url = await CoverService.instance.resolve(song);
    if (!mounted || url == null || url.isEmpty) return;
    // 期间切歌了就丢弃这次结果，避免封面错位。
    if (widget.song.hash != song.hash || widget.song.id != song.id) return;
    setState(() => _url = url);
  }

  @override
  Widget build(BuildContext context) {
    return Artwork(
      url: _url,
      size: widget.size,
      borderRadius: widget.borderRadius,
      icon: widget.icon,
      cacheWidth: widget.cacheWidth,
    );
  }
}
