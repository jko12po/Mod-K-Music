import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/music_models.dart';

/// 「十四行诗」歌词：多行同屏、**自动流动**、当前行居中点亮。
///
/// 参考图（浅底斜排）：
/// - 当前行：纯白、粗体、字号略大、带柔光
/// - 其他行：灰白半透明，越远越淡
/// - 整体轻微倾斜（不是纸页旋转，是文字基线倾斜）
/// - **关键：随播放自动滚动**，当前行始终保持在视觉中心
class SonnetLyricView extends StatefulWidget {
  const SonnetLyricView({
    super.key,
    required this.lyrics,
    required this.activeIndex,
    this.lineCount = 14,
    this.tiltDegrees = -8,
    this.glow = true,
    this.fontSize = 26,
    this.textColor = Colors.white,
  });

  final List<LyricLine> lyrics;
  final int activeIndex;
  final int lineCount;
  final double tiltDegrees;
  final bool glow;
  final double fontSize;
  final Color textColor;

  @override
  State<SonnetLyricView> createState() => _SonnetLyricViewState();
}

class _SonnetLyricViewState extends State<SonnetLyricView>
    with SingleTickerProviderStateMixin {
  late final ScrollController _scroll;
  late final AnimationController _float;
  int _lastActive = -1;

  @override
  void initState() {
    super.initState();
    _scroll = ScrollController();
    // 轻微的上下浮动，让「静止时也在呼吸」，不是死板不动。
    _float = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4200),
    )..repeat(reverse: true);
    _lastActive = widget.activeIndex;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _focusActive(animate: false),
    );
  }

  @override
  void didUpdateWidget(covariant SonnetLyricView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeIndex != _lastActive) {
      _lastActive = widget.activeIndex;
      WidgetsBinding.instance.addPostFrameCallback((_) => _focusActive());
    }
  }

  /// 把当前行滚到视口中央。用滚动而非重排，切换时是平滑滑动。
  void _focusActive({bool animate = true}) {
    if (!_scroll.hasClients) return;
    final rows = widget.lyrics.length;
    if (rows == 0) return;
    final active = widget.activeIndex.clamp(0, rows - 1);
    // 每行高度估算（与下面 itemExtent 一致）
    final rowExtent = _rowExtent;
    final viewport = _scroll.position.viewportDimension;
    final target = active * rowExtent - viewport / 2 + rowExtent / 2;
    final clamped = target.clamp(0.0, _scroll.position.maxScrollExtent);
    if (animate) {
      _scroll.animateTo(
        clamped.toDouble(),
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeOutCubic,
      );
    } else {
      _scroll.jumpTo(clamped.toDouble());
    }
  }

  double get _rowExtent => widget.fontSize * 1.55 + 10;

  @override
  void dispose() {
    _scroll.dispose();
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = widget.lyrics;
    if (lyrics.isEmpty) {
      return Center(
        child: Text(
          '暂无歌词',
          style: TextStyle(color: widget.textColor.withValues(alpha: .55)),
        ),
      );
    }

    final active = widget.activeIndex.clamp(0, lyrics.length - 1);
    final radians = widget.tiltDegrees * math.pi / 180;

    return ClipRect(
      // 倾斜只作用于文字块本身（轻微），不是整张「纸」翻转
      child: Transform.rotate(
        angle: radians,
        child: AnimatedBuilder(
          animation: _float,
          builder: (context, child) {
            // 极轻微上下浮动，幅度 3px，让画面有呼吸感
            final dy = (_float.value - 0.5) * 6;
            return Transform.translate(offset: Offset(0, dy), child: child);
          },
          child: ListView.builder(
            controller: _scroll,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: EdgeInsets.symmetric(
              horizontal: 26,
              vertical: (MediaQuery.sizeOf(context).height / 2) - _rowExtent,
            ),
            itemExtent: _rowExtent,
            itemCount: lyrics.length,
            itemBuilder: (context, i) {
              final distance = (i - active).abs();
              final isActive = distance == 0;
              final fade = (1.0 - distance * 0.10).clamp(0.16, 1.0);

              return AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOut,
                style: TextStyle(
                  color: isActive
                      ? widget.textColor
                      : widget.textColor.withValues(alpha: fade * 0.62),
                  fontSize: widget.fontSize * (isActive ? 1.20 : 0.94),
                  fontWeight: isActive ? FontWeight.w900 : FontWeight.w600,
                  height: 1.2,
                  letterSpacing: -0.2,
                  shadows: isActive && widget.glow
                      ? [
                          Shadow(
                            color: widget.textColor.withValues(alpha: .34),
                            blurRadius: 9,
                          ),
                          Shadow(
                            color: widget.textColor.withValues(alpha: .18),
                            blurRadius: 20,
                          ),
                        ]
                      : null,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    lyrics[i].text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
