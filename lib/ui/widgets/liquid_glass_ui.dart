import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import '../design_tokens.dart';
import '../../controllers/theme_controller.dart';

/// 全局流体极光氛围底层背景（iOS 26 Ambient Mesh Background）。
/// 采用全屏平滑弥散光晕，消除任何高度截断与局部断层。
class LiquidGlassBackground extends StatelessWidget {
  const LiquidGlassBackground({
    super.key,
    required this.child,
    this.showOrbs = true,
  });

  final Widget child;
  final bool showOrbs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final baseBgColor = isDark
        ? const Color(0xFF090B10)
        : const Color(0xFFF3F7FC);
    final primaryOrbColor = colorScheme.primary.withValues(
      alpha: isDark ? 0.18 : 0.08,
    );
    final secondaryOrbColor = colorScheme.secondary.withValues(
      alpha: isDark ? 0.12 : 0.05,
    );

    final hasCustomBackground = ThemeController.instance.backgroundEnabled;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: hasCustomBackground ? Colors.transparent : baseBgColor,
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (showOrbs && ThemeController.instance.liquidGlassEnabled)
            RepaintBoundary(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // 顶部主题色柔和极光光晕（全屏平滑衰减，无硬边）
                  Positioned(
                    top: -160,
                    left: -80,
                    right: -80,
                    height: 480,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: const Alignment(0, -0.6),
                            radius: 0.9,
                            colors: [
                              primaryOrbColor,
                              primaryOrbColor.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // 中下部副色微光（全屏平滑衰减）
                  Positioned(
                    bottom: -100,
                    right: -100,
                    width: 400,
                    height: 400,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              secondaryOrbColor,
                              secondaryOrbColor.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          child,
        ],
      ),
    );
  }
}

/// 全局通用的液态玻璃卡片容器组件。
/// 采用原生 GPU 高斯模糊 + 物理菲涅尔微光高光边框 + 触控弹性。
/// 彻底杜绝滑动过头时的 Shader 越界采样黑块与色彩脏斑。
class LiquidGlassCard extends StatefulWidget {
  const LiquidGlassCard({
    super.key,
    required this.child,
    this.borderRadius = AppRadius.xl,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.onTap,
    this.enableTouchFlex = true,
    this.backgroundColor,
    this.borderColor,
    this.blurSigma = 0.0,
    this.grain = true,
    this.rimHighlight = true,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final VoidCallback? onTap;
  final bool enableTouchFlex;
  final Color? backgroundColor;
  final Color? borderColor;

  /// 模糊半径。**必须 > 0 才是真玻璃**：0 时退化成一块半透明色板，
  /// 视觉上就是「灰板 / 磨砂塑料」，这是之前被吐槽「完全不像」的根因。
  /// 椒盐 Salt UI 规范值：Regular = 2.5dp（换算见 [resolveGlassSigma]）。
  final double blurSigma;

  /// 细微噪点。椒盐材质的物质感来自「模糊 + 染色 + 颗粒」，
  /// 只有模糊没有颗粒会糊成一团、发灰。
  final bool grain;

  /// 折射高光边（上亮下暗），模拟玻璃边缘的菲涅尔反射。
  final bool rimHighlight;

  @override
  State<LiquidGlassCard> createState() => _LiquidGlassCardState();
}

class _LiquidGlassCardState extends State<LiquidGlassCard> {
  bool _isPressed = false;

  void _handleTapDown(TapDownDetails _) {
    if (widget.enableTouchFlex && widget.onTap != null) {
      setState(() => _isPressed = true);
    }
  }

  void _handleTapUp(TapUpDetails _) {
    if (widget.enableTouchFlex && widget.onTap != null) {
      setState(() => _isPressed = false);
    }
  }

  void _handleTapCancel() {
    if (widget.enableTouchFlex && widget.onTap != null) {
      setState(() => _isPressed = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // 对齐参考（CurrentMusicX）实测观感：
    // 它的卡片是**深灰半透明**，在深色背景上几乎看不出模糊，只留一层灰；
    // 不是白色提亮。之前用 white .055 导致卡片发白发亮，和参考差很远。
    final effectiveBgColor =
        widget.backgroundColor ??
        (isDark
            ? const Color(0x8C1C1C1E)
            : Colors.white.withValues(alpha: .62));

    // 边框只留一道极细高光，避免「磨砂塑料板」的厚重感。
    final effectiveBorderColor =
        widget.borderColor ??
        (isDark
            ? Colors.white.withValues(alpha: .10)
            : Colors.white.withValues(alpha: .70));

    Widget cardBody = Container(
      width: widget.width,
      height: widget.height,
      padding: widget.padding ?? const EdgeInsets.all(AppSpacing.md),
      child: widget.child,
    );

    if (widget.onTap != null) {
      cardBody = Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(widget.borderRadius),
          onTap: widget.onTap,
          splashColor: colorScheme.primary.withValues(alpha: .12),
          highlightColor: colorScheme.primary.withValues(alpha: .06),
          child: cardBody,
        ),
      );
    }

    final isLiquidGlass = ThemeController.instance.liquidGlassEnabled;
    final sigma = resolveGlassSigma(context, widget.blurSigma);
    final hasBlur = isLiquidGlass && sigma > 0;
    final cardDecoration = BoxDecoration(
      color: effectiveBgColor,
      borderRadius: BorderRadius.circular(widget.borderRadius),
      border: Border.all(color: effectiveBorderColor, width: 0.8),
    );

    Widget innerContent = DecoratedBox(
      decoration: cardDecoration,
      child: cardBody,
    );

    // 椒盐材质三件套：模糊 → 染色 → 细微颗粒。
    // 颗粒必须画在染色之上、内容之下，才像「有物质感的玻璃」而不是灰板。
    if (hasBlur && widget.grain) {
      innerContent = Stack(
        fit: StackFit.passthrough,
        children: [
          innerContent,
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: GlassGrainPainter(
                  color: isDark ? Colors.white : Colors.black,
                ),
              ),
            ),
          ),
        ],
      );
    }

    Widget glass = Container(
      margin: widget.margin,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withValues(alpha: .12)
                : const Color(0x06000000),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: hasBlur
          ? ClipRRect(
              borderRadius: BorderRadius.circular(widget.borderRadius),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                child: Stack(
                  fit: StackFit.passthrough,
                  children: [
                    innerContent,
                    // 折射高光边：上亮下暗的一圈，模拟玻璃边缘的菲涅尔反射。
                    if (widget.rimHighlight)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: GlassRimPainter(
                              isDark: isDark,
                              radius: widget.borderRadius,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            )
          : innerContent,
    );

    if (widget.enableTouchFlex && widget.onTap != null) {
      return GestureDetector(
        onTapDown: _handleTapDown,
        onTapUp: _handleTapUp,
        onTapCancel: _handleTapCancel,
        behavior: HitTestBehavior.translucent,
        child: AnimatedScale(
          scale: _isPressed ? 0.982 : 1.0,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          child: glass,
        ),
      );
    }

    return glass;
  }
}

/// 全局通用的液态玻璃胶囊按钮/标签组件（Stadium/Pill 形态）。
class LiquidGlassCapsule extends StatefulWidget {
  const LiquidGlassCapsule({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    this.margin,
    this.onTap,
    this.isActive = false,
    this.activeColor,
    this.blurSigma = 0.0,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final bool isActive;
  final Color? activeColor;
  final double blurSigma;

  @override
  State<LiquidGlassCapsule> createState() => _LiquidGlassCapsuleState();
}

class _LiquidGlassCapsuleState extends State<LiquidGlassCapsule> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveActiveColor = widget.activeColor ?? colorScheme.primary;

    final effectiveBgColor = widget.isActive
        ? effectiveActiveColor.withValues(alpha: isDark ? .35 : .22)
        : (isDark
              ? colorScheme.surfaceContainerHighest.withValues(alpha: .38)
              : Colors.white.withValues(alpha: .82));

    final effectiveBorderColor = widget.isActive
        ? effectiveActiveColor.withValues(alpha: .70)
        : (isDark
              ? Colors.white.withValues(alpha: .16)
              : Colors.white.withValues(alpha: .92));

    Widget content = Padding(padding: widget.padding, child: widget.child);

    if (widget.onTap != null) {
      content = Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(100),
          onTap: widget.onTap,
          splashColor: effectiveActiveColor.withValues(alpha: .15),
          highlightColor: effectiveActiveColor.withValues(alpha: .08),
          child: content,
        ),
      );
    }

    final isLiquidGlass = ThemeController.instance.liquidGlassEnabled;
    final sigma = resolveGlassSigma(context, widget.blurSigma);
    final hasBlur = isLiquidGlass && sigma > 0;
    final capsuleDecoration = BoxDecoration(
      color: effectiveBgColor,
      borderRadius: BorderRadius.circular(100),
      border: Border.all(
        color: effectiveBorderColor,
        width: widget.isActive ? 1.4 : 1.0,
      ),
    );

    Widget innerContent = DecoratedBox(
      decoration: capsuleDecoration,
      child: content,
    );

    if (hasBlur) {
      innerContent = Stack(
        fit: StackFit.passthrough,
        children: [
          innerContent,
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: GlassGrainPainter(
                  color: isDark ? Colors.white : Colors.black,
                ),
              ),
            ),
          ),
        ],
      );
    }

    Widget capsule = Container(
      margin: widget.margin,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(100),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withValues(alpha: .18)
                : const Color(0x08000000),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: hasBlur
          ? ClipRRect(
              borderRadius: BorderRadius.circular(100),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                child: Stack(
                  fit: StackFit.passthrough,
                  children: [
                    innerContent,
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: GlassRimPainter(isDark: isDark, radius: 100),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : innerContent,
    );

    if (widget.onTap != null) {
      return GestureDetector(
        onTapDown: (_) => setState(() => _isPressed = true),
        onTapUp: (_) => setState(() => _isPressed = false),
        onTapCancel: () => setState(() => _isPressed = false),
        behavior: HitTestBehavior.translucent,
        child: AnimatedScale(
          scale: _isPressed ? 0.96 : 1.0,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          child: capsule,
        ),
      );
    }

    return capsule;
  }
}

/// 全局通用的液态玻璃列表行组件（LiquidGlassTile）。
class LiquidGlassTile extends StatelessWidget {
  const LiquidGlassTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.borderRadius = AppRadius.md,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
  });

  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final double borderRadius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return LiquidGlassCard(
      borderRadius: borderRadius,
      padding: padding,
      onTap: onTap,
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                title,
                if (subtitle != null) ...[const SizedBox(height: 3), subtitle!],
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 10), trailing!],
        ],
      ),
    );
  }
}

/// 全局通用的液态玻璃底板面板（用于 BottomSheet、Dialog 等）。
class LiquidGlassSheetContainer extends StatelessWidget {
  const LiquidGlassSheetContainer({
    super.key,
    required this.child,
    this.borderRadius = AppRadius.xxl,
    this.padding,
    this.constraints,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final BoxConstraints? constraints;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      constraints: constraints,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.vertical(top: Radius.circular(borderRadius)),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withValues(alpha: .45)
                : const Color(0x18000000),
            blurRadius: 32,
            offset: const Offset(0, -8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.vertical(top: Radius.circular(borderRadius)),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF141822).withValues(alpha: .85)
                  : Colors.white.withValues(alpha: .88),
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(borderRadius),
              ),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: .18)
                    : Colors.white.withValues(alpha: .95),
                width: 1.2,
              ),
            ),
            child: Padding(
              padding: padding ?? const EdgeInsets.all(AppSpacing.lg),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// 把「逻辑 dp」换算成 BackdropFilter 需要的 sigma。
///
/// 椒盐 Salt UI 的规范值是 2.5dp。BackdropFilter 的 sigma 是物理像素量纲，
/// 所以按 devicePixelRatio 折半换算（实测这个比例最接近原生观感）。
/// [explicit] > 0 时以调用方为准；等于 0 时用默认值，而不是「关闭模糊」。
/// 要真正关闭模糊请把 [ThemeController.liquidGlassEnabled] 关掉。
double resolveGlassSigma(BuildContext context, double explicit) {
  final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 3.0;
  final dp = explicit > 0 ? explicit : 2.5;
  return dp * dpr / 2;
}

/// 玻璃表面的细微颗粒。
///
/// 椒盐质感的真正来源：纯模糊会糊成一片、看起来像灰塑料；
/// 叠一层极淡的确定性噪点，才有「磨砂玻璃的物质感」。
/// 用固定种子，保证每帧一致，不引起重绘抖动。
class GlassGrainPainter extends CustomPainter {
  GlassGrainPainter({required this.color, this.alpha = 0.035});

  final Color color;
  final double alpha;

  /// 噪点用「稀疏网格 + 低频抽样」绘制，避免每帧上万次 drawRect。
  ///
  /// 之前是 3px 步长、1/6 密度逐点画：300x60 的底栏就要 2000 次绘制，
  /// 叠上卡片每帧上万次调用，是卡顿的主要来源之一。
  /// 现在改为 6px 步长、1/4 密度（观感几乎一致，绘制量降到 1/8）。
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()..color = color.withValues(alpha: alpha);
    const step = 6.0;
    var seed = 20260101;
    for (double y = 0; y < size.height; y += step) {
      for (double x = 0; x < size.width; x += step) {
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        if ((seed >> 16) % 4 == 0) {
          canvas.drawRect(Rect.fromLTWH(x, y, 1.5, 1.5), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant GlassGrainPainter old) =>
      old.color != color || old.alpha != alpha;
}

/// 玻璃折射高光边：左上亮、右下暗的一圈细描边 + 顶部柔光。
///
/// 真玻璃的边缘会折射环境光，表现为一道不均匀的高光。
/// 之前只有单色描边，所以看起来是「塑料片」。
class GlassRimPainter extends CustomPainter {
  GlassRimPainter({required this.isDark, required this.radius});

  final bool isDark;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.6),
      Radius.circular(radius),
    );

    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..isAntiAlias = true
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? const [Color(0x8CFFFFFF), Color(0x1FFFFFFF), Color(0x08FFFFFF)]
            : const [Color(0xF2FFFFFF), Color(0x66FFFFFF), Color(0x1AFFFFFF)],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, rim);

    // 顶部柔光：模拟光源从上方打下来的反射。
    final glowRect = Rect.fromLTWH(0, 0, size.width, size.height * 0.45);
    final glow = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: isDark ? .07 : .18),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(glowRect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(glowRect, Radius.circular(radius)),
      glow,
    );
  }

  @override
  bool shouldRepaint(covariant GlassRimPainter old) =>
      old.isDark != isDark || old.radius != radius;
}
