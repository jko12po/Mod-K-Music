import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/music_models.dart';

/// 斜排歌词视图：整行歌词按倾斜角度斜向排列，当前行放大发光、其他行淡出。
///
/// 参考椒盐 / Folia 的「舞台歌词」：文字不再是水平滚动列表，
/// 而是整体倾斜一个角度，配合当前行强调与辉光。
class SlantedLyricView extends StatefulWidget {
  const SlantedLyricView({
    super.key,
    required this.lyrics,
    required this.activeIndex,
    this.tiltDegrees = -3,
    this.glow = true,
    this.fontSize = 28,
    this.lineGap = 14,
    this.textColor = const Color(0xFFE2D5C9),
  });

  final List<LyricLine> lyrics;
  final int activeIndex;

  /// 倾斜角度（负数向左倾，正数向右）。0 为水平。
  final double tiltDegrees;
  final bool glow;
  final double fontSize;
  final double lineGap;
  final Color textColor;

  @override
  State<SlantedLyricView> createState() => _SlantedLyricViewState();
}

class _SlantedLyricViewState extends State<SlantedLyricView> {
  final ScrollController _scroll = ScrollController();
  final GlobalKey _activeKey = GlobalKey();
  int _lastIndex = -1;

  @override
  void didUpdateWidget(covariant SlantedLyricView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeIndex != _lastIndex) {
      _lastIndex = widget.activeIndex;
      WidgetsBinding.instance.addPostFrameCallback((_) => _centerActive());
    }
  }

  @override
  void initState() {
    super.initState();
    _lastIndex = widget.activeIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) => _centerActive());
  }

  void _centerActive() {
    final ctx = _activeKey.currentContext;
    if (ctx == null || !_scroll.hasClients) return;
    final box = ctx.findRenderObject();
    if (box is! RenderBox) return;
    final viewport = _scroll.position.viewportDimension;
    final target =
        _scroll.offset +
        box.localToGlobal(Offset.zero).dy -
        MediaQuery.of(context).size.height / 2 +
        box.size.height / 2;
    final clamped = target.clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.animateTo(
      clamped.toDouble(),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = widget.lyrics;
    if (lyrics.isEmpty) {
      return Center(
        child: Text(
          '暂无歌词',
          style: TextStyle(color: widget.textColor.withValues(alpha: .6)),
        ),
      );
    }

    final children = <Widget>[];
    for (var i = 0; i < lyrics.length; i++) {
      final isActive = i == widget.activeIndex;
      children.add(
        Padding(
          key: isActive ? _activeKey : ValueKey('lyric_$i'),
          padding: EdgeInsets.symmetric(vertical: widget.lineGap / 2),
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 280),
            style: TextStyle(
              color: isActive
                  ? widget.textColor
                  : widget.textColor.withValues(alpha: .38),
              fontSize: isActive ? widget.fontSize : widget.fontSize * 0.78,
              fontWeight: isActive ? FontWeight.w900 : FontWeight.w600,
              height: 1.12,
              letterSpacing: -0.4,
              shadows: isActive && widget.glow
                  ? [
                      Shadow(
                        color: widget.textColor.withValues(alpha: .45),
                        blurRadius: 10,
                      ),
                    ]
                  : null,
            ),
            child: Text(lyrics[i].text, textAlign: TextAlign.center),
          ),
        ),
      );
    }

    // 实测椒盐：文字块左边缘 +1.8°、右边缘 -5°，是沿 Y 轴的透视旋转
    // （近处宽、远处窄），不是平面旋转。用 Matrix4 的 rotateY 实现。
    final radians = widget.tiltDegrees * math.pi / 180;
    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.0016) // 透视强度
      ..rotateY(radians);

    return ClipRect(
      child: Transform(
        transform: matrix,
        alignment: Alignment.center,
        child: ListView(
          controller: _scroll,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 180),
          children: children,
        ),
      ),
    );
  }
}
