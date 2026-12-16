import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/music_models.dart';

/// 竖排斜置歌词：文字按行竖着排（每行从右往左的竖列），整体倾斜，
/// 当前行纯白高亮，其余半透明淡化。
class VerticalLyricView extends StatefulWidget {
  const VerticalLyricView({
    super.key,
    required this.lyrics,
    required this.activeIndex,
    this.tiltDegrees = -8,
    this.glow = true,
    this.fontSize = 20,
    this.textColor = Colors.white,
    this.showTranslation = true,
    this.onSeek,
  });

  final List<LyricLine> lyrics;
  final int activeIndex;
  final double tiltDegrees;
  final bool glow;
  final double fontSize;
  final Color textColor;

  /// 是否显示副行（翻译/音译）。中文歌必须传 false：
  /// 粤语歌的副行是用汉字写的粤语读音，显示出来是读不通的怪字。
  final bool showTranslation;

  /// 点击某一行歌词时跳转到该行的时间点。
  final ValueChanged<Duration>? onSeek;

  @override
  State<VerticalLyricView> createState() => _VerticalLyricViewState();
}

class _VerticalLyricViewState extends State<VerticalLyricView> {
  late final ScrollController _scroll;
  int _lastActive = -1;

  @override
  void initState() {
    super.initState();
    _scroll = ScrollController();
    _lastActive = widget.activeIndex;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _focusActive(animate: false),
    );
  }

  @override
  void didUpdateWidget(covariant VerticalLyricView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeIndex != _lastActive) {
      _lastActive = widget.activeIndex;
      WidgetsBinding.instance.addPostFrameCallback((_) => _focusActive());
    }
  }

  void _focusActive({bool animate = true}) {
    if (!_scroll.hasClients) return;
    final rows = widget.lyrics.length;
    if (rows == 0) return;
    final active = widget.activeIndex.clamp(0, rows - 1);
    final extent = _colExtent;
    final viewport = _scroll.position.viewportDimension;
    final target = active * extent - viewport / 2 + extent / 2;
    final clamped = target.clamp(0.0, _scroll.position.maxScrollExtent);
    if (animate) {
      _scroll.animateTo(
        clamped.toDouble(),
        duration: const Duration(milliseconds: 480),
        curve: Curves.easeOutCubic,
      );
    } else {
      _scroll.jumpTo(clamped.toDouble());
    }
  }

  // 列宽 = 单字宽 + 列间距。之前太窄会让竖列贴在一起。
  double get _colExtent => widget.fontSize * 1.25 + 34;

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
          style: TextStyle(color: widget.textColor.withValues(alpha: .5)),
        ),
      );
    }
    final active = widget.activeIndex.clamp(0, lyrics.length - 1);
    final radians = widget.tiltDegrees * math.pi / 180;

    return ClipRect(
      child: Transform.rotate(
        angle: radians,
        child: ListView.builder(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          reverse: true, // 从右往左排（中文竖排习惯）
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.symmetric(
            horizontal: (MediaQuery.sizeOf(context).width / 2) - _colExtent,
            vertical: 40,
          ),
          itemExtent: _colExtent,
          itemCount: lyrics.length,
          itemBuilder: (context, i) {
            final distance = (i - active).abs();
            final isActive = distance == 0;
            final fade = (1.0 - distance * 0.10).clamp(0.15, 1.0);
            final text = lyrics[i].text;
            final translation = lyrics[i].translation?.trim();
            final hasTranslation =
                widget.showTranslation &&
                translation != null &&
                translation.isNotEmpty;

            // 点歌词跳转到该行：之前三个自绘视图都没有点击处理，
            // 用户只能顺着播或拖进度条。
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onSeek?.call(lyrics[i].time),
              child: DefaultTextStyle(
                style: TextStyle(
                  // 当前行纯白清晰，其余纯灰——不做模糊/辉光堆叠，避免「糊」
                  color: isActive
                      ? widget.textColor
                      : widget.textColor.withValues(alpha: fade * 0.45),
                  fontSize: widget.fontSize * (isActive ? 1.22 : 1.0),
                  fontWeight: isActive ? FontWeight.w900 : FontWeight.w500,
                  height: 1.22,
                  // 只给当前行一层很淡的外发光，且半径小
                  shadows: isActive && widget.glow
                      ? [
                          Shadow(
                            color: widget.textColor.withValues(alpha: .18),
                            blurRadius: 4,
                          ),
                        ]
                      : null,
                ),
                // 竖排：逐字换行
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final ch in text.characters)
                      Text(ch, textAlign: TextAlign.center),
                    // 翻译行：竖排视图之前只排原文，英文/日文歌看不到中文。
                    if (hasTranslation)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          translation,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: widget.textColor.withValues(
                              alpha: isActive ? .70 : .28,
                            ),
                            fontSize: widget.fontSize * 0.52,
                            fontWeight: FontWeight.w500,
                            height: 1.1,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
