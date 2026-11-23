import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/music_models.dart';

/// 「十四行诗」歌词：同一屏固定显示 N 行（默认 14 行），
/// 当前行居中高亮发光，其余行按距离递减亮度，整体轻微倾斜。
///
/// 与滚动歌词的区别：不做逐行滚动，而是「整屏刷新」——
/// 像一页诗，唱到哪一行就点亮哪一行。
class SonnetLyricView extends StatefulWidget {
  const SonnetLyricView({
    super.key,
    required this.lyrics,
    required this.activeIndex,
    this.lineCount = 14,
    this.tiltDegrees = -3,
    this.glow = true,
    this.fontSize = 22,
    this.textColor = const Color(0xFFE8E2DA),
  });

  final List<LyricLine> lyrics;
  final int activeIndex;

  /// 同屏显示的行数（十四行诗 = 14）。
  final int lineCount;
  final double tiltDegrees;
  final bool glow;
  final double fontSize;
  final Color textColor;

  @override
  State<SonnetLyricView> createState() => _SonnetLyricViewState();
}

class _SonnetLyricViewState extends State<SonnetLyricView> {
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

    final n = widget.lineCount;
    final active = widget.activeIndex.clamp(0, lyrics.length - 1);

    // 让当前行尽量落在窗口中间：窗口起点 = active - n/2
    var start = active - n ~/ 2;
    if (start < 0) start = 0;
    if (start + n > lyrics.length) {
      start = math.max(0, lyrics.length - n);
    }
    final window = lyrics.sublist(start, math.min(start + n, lyrics.length));

    final children = <Widget>[];
    for (var i = 0; i < window.length; i++) {
      final globalIndex = start + i;
      final distance = (globalIndex - active).abs();
      final isActive = distance == 0;

      // 距离当前行越远越暗、越小
      final fade = (1.0 - distance * 0.11).clamp(0.18, 1.0);
      final scale = isActive ? 1.0 : (1.0 - distance * 0.022).clamp(0.72, 1.0);

      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Transform.scale(
            scale: scale,
            alignment: Alignment.centerLeft,
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 260),
              style: TextStyle(
                color: widget.textColor.withValues(alpha: fade),
                fontSize: widget.fontSize * (isActive ? 1.18 : 1.0),
                fontWeight: isActive ? FontWeight.w900 : FontWeight.w600,
                height: 1.18,
                letterSpacing: -0.3,
                shadows: isActive && widget.glow
                    ? [
                        Shadow(
                          color: widget.textColor.withValues(alpha: .40),
                          blurRadius: 10,
                        ),
                      ]
                    : null,
              ),
              child: Text(
                window[i].text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.left,
              ),
            ),
          ),
        ),
      );
    }

    // 整体轻微旋转（平面倾斜，符合「诗页」观感）
    final radians = widget.tiltDegrees * math.pi / 180;

    return ClipRect(
      child: Transform.rotate(
        angle: radians,
        child: Center(
          child: SingleChildScrollView(
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}
