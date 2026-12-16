import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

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
    this.lineGap = 22,
    this.textColor = const Color(0xFFE2D5C9),
    this.showTranslation = true,
    this.onSeek,
  });

  final List<LyricLine> lyrics;
  final int activeIndex;

  /// 倾斜角度（负数向左倾，正数向右）。0 为水平。
  final double tiltDegrees;
  final bool glow;
  final double fontSize;
  final double lineGap;
  final Color textColor;

  /// 是否显示副行（翻译/音译）。中文歌必须传 false：
  /// 粤语歌的副行是用汉字写的粤语读音，显示出来是读不通的怪字。
  final bool showTranslation;

  /// 点击某一行歌词时跳转到该行的时间点。
  /// 之前这三个自绘视图完全没有点击处理，用户只能顺播或拖进度条。
  final ValueChanged<Duration>? onSeek;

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
    if (!mounted || !_scroll.hasClients) return;
    final ctx = _activeKey.currentContext;
    if (ctx == null) return;
    final box = ctx.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;

    // 关键修复：不能用 Scrollable.ensureVisible。
    //
    // ensureVisible 会滚动**所有祖先滚动组件**，而播放页外面套着一个横向
    // PageView（封面页 ←→ 歌词页）。于是每次歌词换行，PageView 都被往左
    // 推一点点 —— 这就是斜排视图「歌词一换行就左移」的根因。
    //
    // 这里只计算「要把当前行居中，我这个 ListView 该滚到哪」，
    // 然后只驱动自己的 ScrollController，绝不触碰祖先滚动。
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return;
    final target = viewport.getOffsetToReveal(box, 0.5).offset;
    final clamped = target.clamp(
      _scroll.position.minScrollExtent,
      _scroll.position.maxScrollExtent,
    );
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

    // 注意：这里必须用 ListView.builder 懒加载。
    // 之前用 ListView(children: [...]) 一次性把**全部**歌词（几百行）
    // 连同每行的 AnimatedDefaultTextStyle 全部建出来并常驻，
    // 歌词多的歌一进页面就卡、滚动也掉帧 —— 这就是「歌词多会卡顿」的根因。
    Widget buildRow(BuildContext context, int i) {
      final isActive = i == widget.activeIndex;
      return GestureDetector(
        // 点歌词跳转到该行（之前这三个自绘视图完全没有点击处理）。
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onSeek?.call(lyrics[i].time),
        child: Padding(
          key: isActive ? _activeKey : ValueKey('lyric_$i'),
          padding: EdgeInsets.symmetric(vertical: widget.lineGap),
          child: DefaultTextStyle(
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
                        color: widget.textColor.withValues(alpha: .16),
                        blurRadius: 4,
                      ),
                    ]
                  : null,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(lyrics[i].text, textAlign: TextAlign.center),
                // 翻译行：斜排视图之前只画原文，英文/日文歌看不到中文。
                if (widget.showTranslation &&
                    (lyrics[i].translation?.trim().isNotEmpty ?? false))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      lyrics[i].translation!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: widget.textColor.withValues(
                          alpha: isActive ? .72 : .30,
                        ),
                        fontSize: widget.fontSize * (isActive ? 0.52 : 0.46),
                        fontWeight: FontWeight.w500,
                        height: 1.2,
                        letterSpacing: 0,
                        shadows: null,
                      ),
                    ),
                  ),
              ],
            ),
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
      child: LayoutBuilder(
        builder: (context, constraints) {
          // 上下各留半个视口，保证第一行/最后一行都能滚到正中间。
          final pad = math.max(160.0, constraints.maxHeight / 2);
          return Transform(
            transform: matrix,
            alignment: Alignment.center,
            child: ListView.builder(
              controller: _scroll,
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.symmetric(horizontal: 28, vertical: pad),
              itemCount: lyrics.length,
              itemBuilder: buildRow,
            ),
          );
        },
      ),
    );
  }
}
