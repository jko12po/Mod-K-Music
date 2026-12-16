import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/splash_settings.dart';
import '../widgets/handwriting_signature.dart';

const _sigGradient = LinearGradient(
  begin: Alignment.centerLeft,
  end: Alignment.centerRight,
  colors: [
    Color(0xFFFF9BD5),
    Color(0xFFC48CFF),
    Color(0xFF8FD0FF),
    Color(0xFFFFD18F),
  ],
);

/// 开屏：中央真人手写签名（逐笔描出），壁纸铺底。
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
  final Completer<void> _sigDone = Completer<void>();
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..forward();
    if (SplashSettings.instance.signature.trim().isEmpty) {
      Future<void>.delayed(const Duration(milliseconds: 1200), _markSigDone);
    }
    unawaited(_goNext());
  }

  void _markSigDone() {
    if (!_sigDone.isCompleted) _sigDone.complete();
  }

  Future<void> _goNext() async {
    // 必须等签名**一笔一划写完**才进 App —— 这里不允许任何超时兜底。
    //
    // 之前用的是 Future.any([签名完成, 6 秒超时])：签名稍慢一点就会被
    // 6 秒超时抢先，直接跳进 App，字还没写完 —— 这就是「没写完也调走」的根因。
    // 现在只等 _sigDone，写完才走。写多久就等多久。
    await _sigDone.future;
    // 再停留一小会儿，让人看清写完的整幅字。
    await Future<void>.delayed(const Duration(milliseconds: 380));
    if (!mounted || _navigated) return;
    _navigated = true;
    widget.onDone?.call();
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => widget.child));
  }

  /// 点击开屏任意位置直接跳过，不用等动画。
  void _skipNow() {
    if (_navigated) return;
    _navigated = true;
    widget.onDone?.call();
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => widget.child));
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
    final signature = splash.signature.trim();
    final count = signature.characters.length;
    final width = MediaQuery.sizeOf(context).width;
    final fontSize = math.min(
      78.0,
      (width - 56) / math.max(count, 1) * 1.25,
    );

    return Scaffold(
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _skipNow,
        child: Stack(
          fit: StackFit.expand,
          children: [
          // 背景：壁纸或渐变
          Container(
            decoration: BoxDecoration(
              image: wallpaper != null
                  ? DecorationImage(
                      image: FileImage(wallpaper),
                      fit: BoxFit.cover,
                      colorFilter: ColorFilter.mode(
                        Colors.black.withValues(alpha: 0.30),
                        BlendMode.darken,
                      ),
                    )
                  : null,
              gradient: wallpaper == null
                  ? const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFF1A1033),
                        Color(0xFF0D0A1A),
                        Color(0xFF1F0F2E),
                      ],
                    )
                  : null,
            ),
          ),

          // 中央：真人手写签名（逐笔描出）
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: SizedBox(
                height: math.max(fontSize * 1.7, 90),
                width: double.infinity,
                child: HandwritingSignature(
                  text: signature,
                  fontSize: fontSize,
                  gradient: _sigGradient,
                  onDone: _markSigDone,
                ),
              ),
            ),
          ),

          // 底部小 Logo
          Positioned(
            bottom: 56,
            left: 0,
            right: 0,
            child: FadeTransition(
              opacity: CurvedAnimation(
                parent: _controller,
                curve: const Interval(0.6, 1.0),
              ),
              child: Column(
                children: [
                  // 开屏底部：App 呆萌小人（与应用图标同款）
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: .35),
                        width: 1.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: .35),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: ClipOval(
                      child: Image.asset(
                        'lib/assets/logo.png',
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'KA Music',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: Colors.white.withValues(alpha: .45),
                      letterSpacing: 2,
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
