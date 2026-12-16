import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/music_models.dart';
import 'song_artwork.dart';

/// 3D 唱片架：一叠实体唱片盒前后叠压，像摆在架子上的收藏。
///
/// 要点：
/// - 卡片**直立**，只做很轻的侧倾/透视，不再向后躺倒
/// - 靠「缩放 + 上移 + 柔和投影」制造纵深，而不是夸张旋转
/// - 深色哑光盒身 + 极细亮边 + 封面斜向反光，避免廉价金属感
class CardStack3D extends StatefulWidget {
  const CardStack3D({
    super.key,
    required this.songs,
    required this.onPlay,
    this.onTapCard,
    this.height = 430,
    this.visibleCount = 6,
  });

  final List<Song> songs;
  final ValueChanged<Song> onPlay;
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
  late final List<Song> _order = List<Song>.from(widget.songs);

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    )..addListener(() => setState(() {}));
  }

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
    final anim = Tween<double>(
      begin: start,
      end: target,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    void listener() => setState(() => _dragOffset = anim.value);
    _controller.addListener(listener);
    _controller.forward().whenComplete(() {
      _controller.removeListener(listener);
      _dragOffset = 0;
      _animating = false;
      if (forward) {
        _order.add(_order.removeAt(0));
      } else {
        _order.insert(0, _order.removeLast());
      }
      if (mounted) {
        setState(() {});
        // 滑到哪张就播哪张：翻牌结束后自动播放当前最前面的那首。
        if (_order.isNotEmpty) widget.onPlay(_order.first);
      }
    });
  }

  void _springBack() {
    if (_animating) return;
    _animating = true;
    final start = _dragOffset;
    _controller.reset();
    final anim = Tween<double>(
      begin: start,
      end: 0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    void listener() => setState(() => _dragOffset = anim.value);
    _controller.addListener(listener);
    _controller.forward().whenComplete(() {
      _controller.removeListener(listener);
      _animating = false;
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

    return SizedBox(
      height: widget.height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final cards = <Widget>[];
          // 从后往前画：最前面的最后画（压在最上层）
          for (var depth = visible - 1; depth >= 0; depth--) {
            final song = _order[depth % _count];
            cards.add(
              _buildCard(
                context,
                song,
                depth,
                depth == 0,
                constraints.maxWidth,
              ),
            );
          }
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: (d) {
              if (_animating) return;
              setState(() => _dragOffset += d.delta.dx / 240);
            },
            onHorizontalDragEnd: (d) {
              if (_animating) return;
              final v = d.velocity.pixelsPerSecond.dx;
              if (_dragOffset < -0.22 || v < -250) {
                _commitSwipe(forward: true);
              } else if (_dragOffset > 0.22 || v > 250) {
                _commitSwipe(forward: false);
              } else {
                _springBack();
              }
            },
            child: Stack(alignment: Alignment.center, children: cards),
          );
        },
      ),
    );
  }

  Widget _buildCard(
    BuildContext context,
    Song song,
    int depth,
    bool isFront,
    double availableWidth,
  ) {
    final width = math.max(120.0, availableWidth);
    // 前面的卡片大、后面的小：这是「架子有纵深」的第一层信息。
    final cardWidth = width * (isFront ? 0.68 : 0.60);
    final cardHeight = cardWidth * 1.30;

    // 斜向唱片架：参考 CurrentMusicX 的「深度缎带」。
    //
    // 之前每层只错开 3px，6 张叠起来几乎完全重合，所以看着就是一张卡
    // 后面糊了层阴影 —— 「3D 感不足」的根因。真实唱片架的关键是：
    //   ① 每层沿对角线**大幅**错开（横向 ~9%、纵向 ~7% 卡宽）
    //   ② 每层绕 Y 轴转一点，越靠后转得越多（像扇形摊开）
    //   ③ 越靠后越暗、越透明，形成明确的层次
    //   ④ 后层先画，前层压在上面，且有真实投影落在下一张上
    final side = depth.isEven ? -1.0 : 1.0;
    final step = (depth + 1) ~/ 2;
    // 对角线铺开：横向为主，纵向略小，形成斜向排布的架子。
    final dx = side * step * cardWidth * 0.085;
    final dy = -depth * cardHeight * 0.062;
    // 透视：越靠后越远（负 z），配合 rotateY 形成「摊开」的观感。
    final dz = -depth * cardWidth * 0.14;
    final angle = side * step * 0.13;
    final dragX = _dragOffset * cardWidth * 0.9;

    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.0015)
      ..translateByDouble(dx + dragX, dy, dz, 1)
      ..rotateY(-angle)
      ..rotateZ(-side * 0.02)
      ..scaleByDouble(
        1.0 - depth * 0.028,
        1.0 - depth * 0.028,
        1.0,
        1.0,
      );

    final opacity = isFront ? 1.0 : (0.88 - depth * 0.10).clamp(0.35, 1.0);

    return Transform(
      transform: matrix,
      alignment: Alignment.center,
      child: Opacity(
        opacity: opacity,
        child: GestureDetector(
          onTap: () {
            // 点哪张就播哪张：不再要求「必须先翻到最前面」。
            widget.onTapCard?.call(song);
            widget.onPlay(song);
          },
          child: _CdCase(
            song: song,
            width: cardWidth,
            height: cardHeight,
            isFront: isFront,
            depth: depth,
          ),
        ),
      ),
    );
  }
}

/// 实体唱片盒：深色哑光盒身 + 细亮边 + 封面斜向反光 + 底部信息条。
class _CdCase extends StatelessWidget {
  const _CdCase({
    required this.song,
    required this.width,
    required this.height,
    required this.isFront,
    required this.depth,
  });

  final Song song;
  final double width;
  final double height;
  final bool isFront;
  final int depth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(16);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2C2C34), Color(0xFF17171C), Color(0xFF101014)],
          stops: [0, 0.55, 1],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: isFront ? .16 : .08),
          width: 1,
        ),
        boxShadow: [
          // 主投影：往前下方压出实体厚度。前层投影更重、更远，
          // 这样才会「压」在下一张卡上，架子才有实体的堆叠感。
          BoxShadow(
            color: Colors.black.withValues(alpha: isFront ? .52 : .34),
            blurRadius: isFront ? 30 : 18,
            spreadRadius: isFront ? -2 : -4,
            offset: Offset(0, isFront ? 20 : 12),
          ),
          // 接触阴影：贴着卡片底边的一圈极短投影，
          // 让卡片像「立」在架子上，而不是飘着。
          BoxShadow(
            color: Colors.black.withValues(alpha: .30),
            blurRadius: 4,
            spreadRadius: -1,
            offset: const Offset(0, 3),
          ),
          // 顶部细高光，模拟塑料壳边缘反光
          BoxShadow(
            color: Colors.white.withValues(alpha: .06),
            blurRadius: 1,
            spreadRadius: 0,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      padding: const EdgeInsets.all(7),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Stack(
          fit: StackFit.expand,
          children: [
            SongArtwork(song: song, size: width, borderRadius: 10),
            // 封面玻璃反光：左上到右下的斜向亮带
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.white.withValues(alpha: .18),
                    Colors.white.withValues(alpha: .02),
                    Colors.transparent,
                    Colors.white.withValues(alpha: .05),
                  ],
                  stops: const [0, 0.28, 0.62, 1],
                ),
              ),
            ),
            // 左侧书脊：一条很细的深色竖条 + 亮线
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 5,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      Colors.black.withValues(alpha: .42),
                      Colors.black.withValues(alpha: .06),
                    ],
                  ),
                  border: Border(
                    right: BorderSide(
                      color: Colors.white.withValues(alpha: .10),
                    ),
                  ),
                ),
              ),
            ),
            // 底部信息条
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 26, 10, 9),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: .80),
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
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: Colors.white.withValues(alpha: .72),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
