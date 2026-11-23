import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/music_models.dart';
import 'song_artwork.dart';

/// 3D 立体卡片堆叠：专辑封面像一叠扑克牌斜着扇开。
///
/// 用于「我的收藏」页顶部：左右滑动切换歌曲，点中间的卡直接播放。
///
/// 视觉要点：
/// - 透视：`Matrix4.setEntry(3, 2, 0.0012)` 制造近大远小
/// - 扇开：每张卡按序号做 Y 轴旋转 + X 偏移，越靠后越偏右、越模糊
/// - 景深：后排卡片叠一层白色/背景色遮罩模拟空气感
class CardStack3D extends StatefulWidget {
  const CardStack3D({
    super.key,
    required this.songs,
    required this.onPlay,
    this.onTapCard,
    this.height = 430,
    this.visibleCount = 7,
  });

  final List<Song> songs;

  /// 点击最前面的卡片时触发（通常直接播放）。
  final ValueChanged<Song> onPlay;

  /// 点击后排卡片时触发（可选，通常用于把该卡滑到最前）。
  final ValueChanged<Song>? onTapCard;

  final double height;
  final int visibleCount;

  @override
  State<CardStack3D> createState() => _CardStack3DState();
}

class _CardStack3DState extends State<CardStack3D>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double _dragOffset = 0;
  bool _animating = false;

  /// 内部独立维护卡片顺序，避免修改外部传入的歌曲列表。
  late final List<Song> _order = List<Song>.from(widget.songs);

  @override
  void didUpdateWidget(covariant CardStack3D oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.songs, widget.songs)) {
      _order
        ..clear()
        ..addAll(widget.songs);
    }
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    )..addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  int get _count => _order.length;

  void _commitSwipe({required bool forward}) {
    if (_animating || _count <= 1) return;
    _animating = true;
    final target = forward ? -1.0 : 1.0;
    final start = _dragOffset;
    _controller.reset();
    final animation = Tween<double>(
      begin: start,
      end: target,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    void listener() {
      setState(() => _dragOffset = animation.value);
    }

    _controller.addListener(listener);
    _controller.forward().whenComplete(() {
      _controller.removeListener(listener);
      _dragOffset = 0;
      _animating = false;
      if (forward) {
        // 第一张移到末尾
        final first = _order.removeAt(0);
        _order.add(first);
      } else {
        final last = _order.removeLast();
        _order.insert(0, last);
      }
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_count == 0) {
      return SizedBox(
        height: widget.height,
        child: Center(
          child: Text(
            '还没有收藏的歌曲',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    final visible = math.min(widget.visibleCount, _count);
    final cards = <Widget>[];
    // 从后往前画，保证最前面的卡在最上层
    for (var depth = visible - 1; depth >= 0; depth--) {
      final song = _order[depth % _count];
      final isFront = depth == 0;
      cards.add(
        _buildCard(
          context: context,
          song: song,
          depth: depth,
          isFront: isFront,
          progress: _dragOffset,
        ),
      );
    }

    return SizedBox(
      height: widget.height,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (details) {
          if (_animating) return;
          setState(() => _dragOffset += details.delta.dx / 240);
        },
        onHorizontalDragEnd: (details) {
          if (_animating) return;
          final velocity = details.velocity.pixelsPerSecond.dx;
          if (_dragOffset < -0.25 || velocity < -300) {
            _commitSwipe(forward: true);
          } else if (_dragOffset > 0.25 || velocity > 300) {
            _commitSwipe(forward: false);
          } else {
            _springBack();
          }
        },
        child: Stack(alignment: Alignment.center, children: cards),
      ),
    );
  }

  void _springBack() {
    if (_animating) return;
    _animating = true;
    final start = _dragOffset;
    _controller.reset();
    final animation = Tween<double>(
      begin: start,
      end: 0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    void listener() {
      setState(() => _dragOffset = animation.value);
    }

    _controller.addListener(listener);
    _controller.forward().whenComplete(() {
      _controller.removeListener(listener);
      _animating = false;
      if (mounted) setState(() {});
    });
  }

  Widget _buildCard({
    required BuildContext context,
    required Song song,
    required int depth,
    required bool isFront,
    required double progress,
  }) {
    final theme = Theme.of(context);
    final size = MediaQuery.sizeOf(context);
    // 实测 CurrentMusicX：卡片几乎满宽（559/576 ≈ 97%），两侧只留少量边距。
    final cardWidth = size.width * 0.80;
    final cardHeight = cardWidth * 1.30;

    // 实测：同时可见 7-8 张卡，层叠向右下轻微偏移，形成「扇形摊开」。
    final baseOffsetX = depth * 15.0;
    final baseOffsetY = depth * 9.0;
    // 拖拽时前排跟随手指
    final dragX = progress * cardWidth * 0.9;
    final dragRotateY = progress * -0.5;

    // 实测倾角 +2.7~+5.8 度（右低左高），取 4 度。
    final tilt = 4.0 * math.pi / 180;

    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.0009) // 弱透视，接近近平面叠放
      ..translateByDouble(baseOffsetX + dragX, baseOffsetY, -depth * 6.0, 1)
      ..rotateX(-0.10) // 轻微前后俯仰，制造 3D 摊开感
      ..rotateY(-0.10 + dragRotateY)
      ..rotateZ(tilt);

    final opacity = isFront ? 1.0 : (1 - depth * 0.18).clamp(0.35, 1.0);

    return Transform(
      transform: matrix,
      alignment: Alignment.center,
      child: Opacity(
        opacity: opacity,
        child: GestureDetector(
          onTap: () {
            if (isFront) {
              widget.onPlay(song);
            } else {
              widget.onTapCard?.call(song);
              // 把被点的卡滑到最前
              for (var i = 0; i < depth; i++) {
                _commitSwipe(forward: false);
              }
            }
          },
          child: Container(
            width: cardWidth,
            height: cardHeight,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              // 银色金属边框
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFFE8E8EC),
                  const Color(0xFFB8B8C0),
                  const Color(0xFFDCDCE2),
                  const Color(0xFF9A9AA4),
                ],
                stops: const [0, 0.35, 0.7, 1],
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isFront ? 0.35 : 0.2),
                  blurRadius: isFront ? 28 : 14,
                  offset: Offset(6, depth * 4 + 10),
                ),
              ],
            ),
            padding: const EdgeInsets.all(5),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  SongArtwork(song: song, size: cardWidth, borderRadius: 14),
                  // 底部渐变遮罩，让歌名可读
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(12, 28, 12, 12),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.72),
                          ],
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: Colors.white.withValues(alpha: 0.75),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
