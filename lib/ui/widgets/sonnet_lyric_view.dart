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
    this.showTranslation = true,
    this.onSeek,
  });

  final List<LyricLine> lyrics;
  final int activeIndex;
  final int lineCount;
  final double tiltDegrees;
  final bool glow;
  final double fontSize;
  final Color textColor;

  /// 是否显示副行（翻译/音译）。
  /// 中文歌（尤其粤语）必须传 false：它的副行是用汉字写的粤语读音，
  /// 对用户毫无意义，显示出来就是一串读不通的怪字。
  final bool showTranslation;

  /// 点击某一行歌词时跳转到该行的时间点。
  /// 之前这三个自绘视图完全没有点击处理，用户只能顺播或拖进度条。
  final ValueChanged<Duration>? onSeek;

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

  /// 列表顶部实际留白（= 视口一半 - 行高），居中计算必须带上它。
  double _padTop = 0;

  /// 把当前行滚到视口中央。用滚动而非重排，切换时是平滑滑动。
  void _focusActive({bool animate = true}) {
    if (!_scroll.hasClients) return;
    final rows = widget.lyrics.length;
    if (rows == 0) return;
    final active = widget.activeIndex.clamp(0, rows - 1);
    // 每行高度估算（与下面 itemExtent 一致）
    final rowExtent = _rowExtent;
    final viewport = _scroll.position.viewportDimension;
    // 之前漏了顶部留白，当前行会被整体压到视口底部；补上后才是真正居中。
    final padTop = _padTop > 0 ? _padTop : (viewport / 2 - rowExtent);
    final target =
        padTop + active * rowExtent + rowExtent / 2 - viewport / 2;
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

  // 每行按「最多两行文本 + 行距」预留高度。
  // 之前按一行算，maxLines=2 时第二行会溢出压到相邻行 —— 就是「太拥挤」的原因。
  double get _rowExtent => widget.fontSize * 1.18 * 2 + 18;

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
          child: LayoutBuilder(
            builder: (context, constraints) {
              // 用真实视口高度算留白，和 _focusActive 里的 viewport 一致。
              _padTop = math.max(
                0.0,
                constraints.maxHeight / 2 - _rowExtent,
              );
              return ListView.builder(
                controller: _scroll,
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                padding: EdgeInsets.symmetric(
                  horizontal: 26,
                  vertical: _padTop,
                ),
                itemExtent: _rowExtent,
                itemCount: lyrics.length,
                itemBuilder: (context, i) {
                  final distance = (i - active).abs();
                  final isActive = distance == 0;
                  final fade = (1.0 - distance * 0.10).clamp(0.16, 1.0);

                  return GestureDetector(
                    // 点歌词跳转到该行。
                    behavior: HitTestBehavior.opaque,
                    onTap: () => widget.onSeek?.call(lyrics[i].time),
                    child: DefaultTextStyle(
                    style: TextStyle(
                      color: isActive
                          ? widget.textColor
                          : widget.textColor.withValues(alpha: fade * 0.62),
                      fontSize: widget.fontSize * (isActive ? 1.12 : 0.90),
                      fontWeight: isActive
                          ? FontWeight.w900
                          : FontWeight.w600,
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
                    // 原文行 + 翻译行。之前只画了 lyrics[i].text，
                    // 所以英文/日文歌在这个视图下永远看不到中文。
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            lyrics[i].text,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (widget.showTranslation &&
                            (lyrics[i].translation?.trim().isNotEmpty ?? false))
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              lyrics[i].translation!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                // 翻译比原文弱一档：当前行 78%，其它行更淡。
                                color: widget.textColor.withValues(
                                  alpha: isActive ? .78 : fade * 0.40,
                                ),
                                fontSize:
                                    widget.fontSize * (isActive ? 0.58 : 0.50),
                                fontWeight: FontWeight.w500,
                                height: 1.15,
                                letterSpacing: 0,
                              ),
                            ),
                          ),
                      ],
                    ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
