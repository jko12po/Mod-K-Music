import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart' hide LineMetrics;
import 'package:flutter_lyric/core/lyric_controller.dart';
import 'package:flutter_lyric/core/lyric_model.dart';
import 'package:flutter_lyric/core/lyric_style.dart';
import 'package:flutter_lyric/core/lyric_styles.dart';
import 'package:flutter_lyric/render/lyric_layout.dart';
import 'package:flutter_lyric/render/lyric_painter.dart';
import 'package:flutter_lyric/widgets/mixins/lyric_layout_mixin.dart';
import 'package:flutter_lyric/widgets/mixins/lyric_line_highlight.dart';
import 'package:flutter_lyric/widgets/mixins/lyric_line_switch_mixin.dart';
import 'package:flutter_lyric/widgets/mixins/lyric_mask_mixin.dart';
import 'package:flutter_lyric/widgets/mixins/lyric_scroll_mixin.dart';
import 'package:flutter_lyric/widgets/mixins/lyric_touch_mixin.dart';

/// 在 flutter_lyric 的基础上给非当前行增加随距离递增的高斯模糊。
class BlurredLyricView extends StatefulWidget {
  const BlurredLyricView({
    super.key,
    required this.controller,
    this.width,
    this.height,
    this.style,
    this.maxBlurSigma = 6.0,
    this.blurStep = 1.4,
    this.glowSigma = 0.0,
  });

  final LyricController controller;
  final double? width;
  final double? height;
  final LyricStyle? style;

  /// 距离当前行最远时的最大模糊强度。
  final double maxBlurSigma;

  /// 每远离当前行一行时增加的模糊强度。
  final double blurStep;

  /// 当前行辉光强度（0 关闭）。
  final double glowSigma;

  @override
  State<BlurredLyricView> createState() => _BlurredLyricViewState();
}

class _BlurredLyricViewState extends State<BlurredLyricView>
    with
        TickerProviderStateMixin,
        LyricLayoutMixin,
        LyricScrollMixin,
        LyricMaskMixin,
        LyricTouchMixin,
        LyricLineHightlightMixin,
        LyricLineSwitchMixin {
  @override
  LyricController get controller => widget.controller;

  @override
  LyricStyle get style => widget.style ?? LyricStyles.default1;

  @override
  LyricLayout? layout;

  @override
  Size lyricSize = Size.zero;

  @override
  final scrollYNotifier = ValueNotifier<double>(0.0);

  @override
  void onLayoutChange(LyricLayout layout) {
    super.onLayoutChange(layout);
    updateHighlightWidth();
    updateScrollY(animate: false);
  }

  @override
  void didUpdateWidget(covariant BlurredLyricView oldWidget) {
    if (widget.style != oldWidget.style ||
        widget.maxBlurSigma != oldWidget.maxBlurSigma ||
        widget.blurStep != oldWidget.blurStep) {
      onStyleChange();
    }
    super.didUpdateWidget(oldWidget);
  }

  @override
  Widget build(BuildContext context) {
    return wrapTouchWidget(
      context,
      SizedBox(
        width: widget.width ?? double.infinity,
        height: widget.height ?? double.infinity,
        child: Padding(
          padding: style.contentPadding.copyWith(top: 0, bottom: 0),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(constraints.maxWidth, constraints.maxHeight);
              if (size.width != lyricSize.width ||
                  size.height != lyricSize.height) {
                lyricSize = size;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  computeLyricLayout();
                });
              }
              if (layout == null) return const SizedBox.shrink();
              Widget result = buildLineSwitch((context, switchState) {
                return buildActiveHighlightWidth((double value) {
                  return ValueListenableBuilder(
                    valueListenable: scrollYNotifier,
                    builder: (context, double scrollY, child) {
                      return CustomPaint(
                        painter: _BlurredLyricPainter(
                          layout: layout!,
                          onShowLineRectsChange: (rects) {
                            showLineRects = rects;
                          },
                          style: style,
                          playIndex: controller.activeIndexNotifiter.value,
                          activeHighlightWidth: value,
                          isSelecting: controller.isSelectingNotifier.value,
                          scrollY: scrollY,
                          onAnchorIndexChange: (index) {
                            scheduleMicrotask(() {
                              controller.selectedIndexNotifier.value = index;
                            });
                          },
                          switchState: switchState,
                          maxBlurSigma: widget.maxBlurSigma,
                          blurStep: widget.blurStep,
                          glowSigma: widget.glowSigma,
                        ),
                        size: lyricSize,
                      );
                    },
                  );
                });
              });
              result = wrapMaskIfNeed(result);
              return result;
            },
          ),
        ),
      ),
    );
  }
}

class _BlurredLyricPainter extends LyricPainter {
  _BlurredLyricPainter({
    required super.layout,
    required super.playIndex,
    required super.scrollY,
    required super.onAnchorIndexChange,
    required super.activeHighlightWidth,
    required super.switchState,
    required super.isSelecting,
    required super.onShowLineRectsChange,
    required super.style,
    required this.maxBlurSigma,
    required this.blurStep,
    required this.glowSigma,
  });

  final double maxBlurSigma;
  final double blurStep;
  final double glowSigma;

  @override
  void drawLine(
    Canvas canvas,
    LineMetrics metric,
    Size size,
    int index,
    bool isInAnchorArea,
  ) {
    final distance = (index - playIndex).abs();
    final shouldStaySharp = distance == 0 || (isSelecting && isInAnchorArea);
    if (shouldStaySharp) {
      // 辉光：当前行先画一层放大模糊的同色副本，再画清晰的原文，
      // 形成可见的外发光。flutter_lyric 的 painter 不读 textStyle.shadows，
      // 所以必须在这里用 saveLayer + blur 自己实现。
      if (distance == 0 && glowSigma > 0) {
        final glowPaint = Paint()
          ..imageFilter = ImageFilter.blur(
            sigmaX: glowSigma,
            sigmaY: glowSigma,
          );
        canvas.saveLayer(null, glowPaint);
        super.drawLine(canvas, metric, size, index, isInAnchorArea);
        super.drawLine(canvas, metric, size, index, isInAnchorArea);
        canvas.restore();
      }
      super.drawLine(canvas, metric, size, index, isInAnchorArea);
      return;
    }

    if (maxBlurSigma <= 0) {
      super.drawLine(canvas, metric, size, index, isInAnchorArea);
      return;
    }

    // 性能优化：saveLayer + ImageFilter.blur 会为每一行创建离屏纹理，
    // 十几行同时模糊时中端机直接掉帧。这里改为「近处轻模糊 + 远处纯透明度」，
    // 视觉差异极小（远处本来就该虚），但消除了绝大部分离屏绘制。
    if (distance > _blurLineLimit) {
      final fade = (1.0 - (distance - _blurLineLimit) * 0.18).clamp(0.15, 0.9);
      final fadePaint = Paint()..color = Colors.white.withValues(alpha: fade);
      canvas.saveLayer(null, fadePaint);
      super.drawLine(canvas, metric, size, index, isInAnchorArea);
      canvas.restore();
      return;
    }

    final sigma = math.min(maxBlurSigma, blurStep * distance).toDouble();
    if (sigma <= 0) {
      super.drawLine(canvas, metric, size, index, isInAnchorArea);
      return;
    }

    final blurPaint = Paint()
      ..imageFilter = ImageFilter.blur(sigmaX: sigma, sigmaY: sigma);
    canvas.saveLayer(null, blurPaint);
    super.drawLine(canvas, metric, size, index, isInAnchorArea);
    canvas.restore();
  }

  /// 只对当前行上下各这么多行做真实模糊，更远的行用透明度代替。
  static const int _blurLineLimit = 2;

  @override
  bool shouldRepaint(covariant _BlurredLyricPainter oldDelegate) {
    return super.shouldRepaint(oldDelegate) ||
        oldDelegate.maxBlurSigma != maxBlurSigma ||
        oldDelegate.blurStep != blurStep ||
        oldDelegate.glowSigma != glowSigma;
  }
}
