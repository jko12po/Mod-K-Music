import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../services/splash_settings.dart';

/// 开屏动画：Logo 缩放 + 淡入，约 1.2 秒后进入主界面。
///
/// 用 AnimatedController 而非循环动画，结束后即释放，避免常驻 Ticker 耗电。
class SplashPage extends StatefulWidget {
  const SplashPage({super.key, required this.child, this.onDone});

  final Widget child;
  final VoidCallback? onDone;

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    final scale = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutBack,
    );
    final fade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0, 0.5, curve: Curves.easeOut),
    );
    _scale = scale;
    _fade = fade;
    _controller.forward();
    unawaited(_goNext());
  }

  late final Animation<double> _scale;
  late final Animation<double> _fade;

  Future<void> _goNext() async {
    // 动画与最小展示时间取较长者，避免闪一下就没。
    await Future<void>.delayed(const Duration(milliseconds: 1300));
    if (!mounted || _done) return;
    _done = true;
    widget.onDone?.call();
    Navigator.of(context).replacementPage(widget.child);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final splash = SplashSettings.instance;
    final wallpaper = splash.hasWallpaper ? File(splash.wallpaperPath!) : null;
    final textColor = wallpaper != null
        ? Colors.white
        : theme.colorScheme.onSurface;

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          image: wallpaper != null
              ? DecorationImage(
                  image: FileImage(wallpaper),
                  fit: BoxFit.cover,
                  colorFilter: ColorFilter.mode(
                    Colors.black.withValues(alpha: 0.35),
                    BlendMode.darken,
                  ),
                )
              : null,
          gradient: wallpaper == null
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    theme.colorScheme.primaryContainer,
                    theme.colorScheme.surface,
                    theme.colorScheme.tertiaryContainer,
                  ],
                )
              : null,
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Logo 组：居中
            Center(
              child: FadeTransition(
                opacity: _fade,
                child: ScaleTransition(
                  scale: _scale,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [
                              theme.colorScheme.primary,
                              theme.colorScheme.tertiary,
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: theme.colorScheme.primary.withValues(
                                alpha: .35,
                              ),
                              blurRadius: 32,
                              spreadRadius: 6,
                            ),
                          ],
                        ),
                        child: Icon(
                          Icons.music_note_rounded,
                          size: 52,
                          color: theme.colorScheme.onPrimary,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'KA Music',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.5,
                          color: textColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // 签名：独立居中，固定在屏幕底部，带辉光
            if (splash.signature.trim().isNotEmpty)
              Positioned(
                left: 0,
                right: 0,
                bottom: 64,
                child: FadeTransition(
                  opacity: _fade,
                  child: ShaderMask(
                    blendMode: BlendMode.srcIn,
                    shaderCallback: (bounds) => const LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        Color(0xFFFF8FD0),
                        Color(0xFFB98CFF),
                        Color(0xFF7FC8FF),
                        Color(0xFFFFC77F),
                      ],
                    ).createShader(bounds),
                    child: Text(
                      splash.signature,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.4,
                        // 渐变字本身已上色，发光用同色系弱阴影模拟霓虹
                        shadows: const [
                          Shadow(color: Color(0x88B98CFF), blurRadius: 12),
                          Shadow(color: Color(0x557FC8FF), blurRadius: 24),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

extension _SplashNav on NavigatorState {
  void replacementPage(Widget page) {
    pushReplacement(MaterialPageRoute(builder: (_) => page));
  }
}
