import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

/// 在 isolate 里只解析需要的字，避免把 2MB 字体数据留在 UI 线程。
List<dynamic> _decodeGlyphs(Map<String, dynamic> args) {
  final raw = args['raw'] as String;
  final chars = (args['chars'] as List).cast<String>();
  final all = jsonDecode(raw) as Map<String, dynamic>;
  return [for (final c in chars) all[c]];
}

/// 真人手写签名：按字形笔画数据逐笔描出来，带笔尖光标与彩色辉光。
class HandwritingSignature extends StatefulWidget {
  const HandwritingSignature({
    super.key,
    required this.text,
    required this.fontSize,
    this.gradient = const LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [
        Color(0xFFFF9BD5),
        Color(0xFFC48CFF),
        Color(0xFF8FD0FF),
        Color(0xFFFFD18F),
      ],
    ),
    this.strokeWidthFactor = .085,
    this.onDone,
  });

  final String text;
  final double fontSize;
  final Gradient gradient;
  final double strokeWidthFactor;
  final VoidCallback? onDone;

  @override
  State<HandwritingSignature> createState() => _HandwritingSignatureState();
}

class _HandwritingSignatureState extends State<HandwritingSignature>
    with SingleTickerProviderStateMixin {
  static const double _gapFactor = .22;
  static const double _gapSeconds = .10;

  /// 整体书写速度倍率。>1 更快。
  ///
  /// 签名时长是按「字形总笔画时长」累加的，名字越长越慢（3 个字可能要 4~5 秒）。
  /// 开屏只是装饰，等太久很烦，所以整体加速。
  static const double _speedFactor = 1.45;

  List<_Glyph>? _glyphs;
  AnimationController? _controller;
  double _totalSeconds = 1;
  bool _failed = false;
  bool _doneNotified = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final text = widget.text;
    if (text.trim().isEmpty) {
      _failed = true;
      _notifyDoneSoon();
      return;
    }
    final chars = text.characters.toList();
    final hasCjk = RegExp(r'[\u3400-\u9fff]').hasMatch(text);
    final asset = hasCjk
        ? 'lib/assets/signature/wenkai.json'
        : 'lib/assets/signature/parisienne.json';
    try {
      final raw = await rootBundle.loadString(asset);
      final maps = await compute(_decodeGlyphs, {
        'raw': raw,
        'chars': chars,
      });
      if (!mounted) return;
      final glyphs = <_Glyph>[];
      for (var i = 0; i < chars.length; i++) {
        final m = maps[i];
        glyphs.add(
          m == null
              ? _Glyph.missing(chars[i])
              : _Glyph.fromJson(chars[i], m as Map<String, dynamic>),
        );
      }
      setState(() => _glyphs = glyphs);
      _start();
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
      _notifyDoneSoon();
    }
  }

  void _start() {
    final glyphs = _glyphs;
    if (glyphs == null || glyphs.isEmpty) {
      // 没有字形数据（加载失败）时不能无限等，但也要给足时间。
      Timer(const Duration(milliseconds: 900), _notifyDoneSoon);
      return;
    }
    var t = 0.0;
    for (final g in glyphs) {
      g.timeStart = t;
      t += g.total + _gapSeconds;
    }
    // _totalSeconds 是「时间轴总长」，必须等于笔画自然总时长。
    //
    // 之前把 _speedFactor 直接除到这里，导致时间轴被压短，
    // 而画笔是按绝对时间判断每笔该画到哪的 —— 时间轴一短，
    // 最后几笔永远画不到，观感就是「还没写完就进 App 了」。
    // 正确做法：时间轴保持不变，只把「播放这段时长的墙钟时间」压缩。
    _totalSeconds = math.max(1.2, t + .25);
    final controller = AnimationController(
      vsync: this,
      duration: Duration(
        milliseconds: (_totalSeconds * 1000 / _speedFactor).round(),
      ),
    );
    controller.addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        // 动画跑完 = 所有笔画都已画到终点（painter 用 elapsed 判断进度）。
        // 这里再多留一帧，确保最后一帧的完整画面已经渲染出来，
        // 否则会出现「最后一笔还没显出来就跳走」。
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _notifyDoneSoon();
        });
      }
    });
    _controller = controller;
    controller.forward();
    if (mounted) setState(() {});
  }

  void _notifyDoneSoon() {
    if (_doneNotified) return;
    _doneNotified = true;
    // 留 420ms 让人看清写完的整幅字，再进 App。
    Timer(const Duration(milliseconds: 420), () {
      if (mounted) widget.onDone?.call();
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (b) => widget.gradient.createShader(b),
        child: Text(
          widget.text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: widget.fontSize * .82,
            height: 1.1,
            fontWeight: FontWeight.w800,
            color: Colors.white,
            shadows: const [
              Shadow(color: Color(0x99C48CFF), blurRadius: 18),
              Shadow(color: Color(0x668FD0FF), blurRadius: 32),
            ],
          ),
        ),
      );
    }
    final glyphs = _glyphs;
    final controller = _controller;
    if (glyphs == null || controller == null) {
      return const SizedBox.shrink();
    }
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => CustomPaint(
        painter: _HandwritingPainter(
          glyphs: glyphs,
          elapsed: controller.value * _totalSeconds,
          fontSize: widget.fontSize,
          gradient: widget.gradient,
          strokeWidthFactor: widget.strokeWidthFactor,
          gapFactor: _gapFactor,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _Stroke {
  _Stroke({required this.points, this.delay});

  final List<Offset> points;
  final double? delay;
  double start = 0;
  double end = 0;
}

class _Glyph {
  _Glyph({
    required this.char,
    required this.advance,
    required this.total,
    required this.strokes,
    required this.minX,
    required this.minY,
    required this.maxX,
    required this.maxY,
    required this.missing,
  });

  factory _Glyph.fromJson(String ch, Map<String, dynamic> m) {
    final advance = (m['w'] as num?)?.toDouble() ?? 1000;
    final total = (m['t'] as num?)?.toDouble() ?? 1;
    final rawStrokes = (m['s'] as List?) ?? const [];
    final strokes = <_Stroke>[];
    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = -double.infinity;
    var maxY = -double.infinity;
    for (final rs in rawStrokes) {
      final sm = rs as Map<String, dynamic>;
      final points = <Offset>[];
      for (final rp in (sm['p'] as List)) {
        final a = rp as List;
        final x = (a[0] as num).toDouble();
        final y = (a[1] as num).toDouble();
        points.add(Offset(x, y));
        minX = math.min(minX, x);
        minY = math.min(minY, y);
        maxX = math.max(maxX, x);
        maxY = math.max(maxY, y);
      }
      strokes.add(
        _Stroke(points: points, delay: (sm['d'] as num?)?.toDouble()),
      );
    }
    if (minX == double.infinity) {
      minX = 0;
      minY = -1000;
      maxX = 1000;
      maxY = 0;
    }
    final n = strokes.length;
    for (var i = 0; i < n; i++) {
      final s = strokes[i];
      final start = s.delay ?? (total * i / math.max(1, n) * .9);
      final next = (i + 1 < n)
          ? (strokes[i + 1].delay ?? total)
          : total;
      s.start = start.clamp(0, total);
      s.end = (next > start ? next : start + total * .25).clamp(
        s.start + .02,
        total + .05,
      );
    }
    return _Glyph(
      char: ch,
      advance: advance <= 0 ? 1000 : advance,
      total: total <= 0 ? .5 : total,
      strokes: strokes,
      minX: minX,
      minY: minY,
      maxX: maxX,
      maxY: maxY,
      missing: false,
    );
  }

  factory _Glyph.missing(String ch) => _Glyph(
        char: ch,
        advance: 1000,
        total: .45,
        strokes: const [],
        minX: 0,
        minY: -1000,
        maxX: 1000,
        maxY: 0,
        missing: true,
      );

  final String char;
  final double advance;
  final double total;
  final List<_Stroke> strokes;
  final double minX;
  final double minY;
  final double maxX;
  final double maxY;
  final bool missing;
  double timeStart = 0;

  double get width => maxX - minX;
  double get height => maxY - minY;
}

class _HandwritingPainter extends CustomPainter {
  _HandwritingPainter({
    required this.glyphs,
    required this.elapsed,
    required this.fontSize,
    required this.gradient,
    required this.strokeWidthFactor,
    required this.gapFactor,
  });

  final List<_Glyph> glyphs;
  final double elapsed;
  final double fontSize;
  final Gradient gradient;
  final double strokeWidthFactor;
  final double gapFactor;

  @override
  void paint(Canvas canvas, Size size) {
    if (glyphs.isEmpty) return;
    var unitHeight = 1.0;
    for (final g in glyphs) {
      if (!g.missing && g.height > unitHeight) unitHeight = g.height;
    }
    final advanceSum = glyphs.fold<double>(0, (a, g) => a + g.advance);
    final gap = fontSize * gapFactor;
    var scale = fontSize / unitHeight;
    final n = glyphs.length;
    final maxW = math.max(40.0, size.width - 48);
    final naturalW = advanceSum * scale + gap * (n - 1);
    // 按字数自适应：
    //   字多 → 超宽就整体等比缩小，保证一行放得下；
    //   字少 → 撑不满一行时按比例放大，别让签名孤零零一小撮。
    // 关键：缩放是**整行等比**的，所有字同比例，不会出现大小不一。
    if (advanceSum > 0) {
      if (naturalW > maxW) {
        scale = math.max(.0001, (maxW - gap * (n - 1)) / advanceSum);
      } else if (n <= 4) {
        // 1~4 个字：允许放大到最多 1.45 倍，且不超过可用宽度。
        final roomScale = (maxW - gap * (n - 1)) / advanceSum;
        final grow = math.min(1.45, roomScale);
        if (grow > 1) scale *= grow;
      }
    }
    final usedW = advanceSum * scale + gap * (n - 1);
    final startX = (size.width - usedW) / 2;
    final baselineY = size.height / 2 + fontSize * .30;

    final shader = gradient.createShader(
      Rect.fromLTWH(0, 0, size.width, size.height),
    );
    final width = math.max(1.2, fontSize * strokeWidthFactor);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = width
      ..shader = shader
      ..isAntiAlias = true;
    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = width * 1.7
      ..color = Colors.white.withValues(alpha: .30)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, fontSize * .16)
      ..isAntiAlias = true;

    var x = startX;
    Offset? cursor;
    for (final g in glyphs) {
      if (g.missing) {
        final local = (elapsed - g.timeStart).clamp(0.0, g.total);
        final a = (local / math.max(.001, g.total)).clamp(0.0, 1.0);
        if (a > 0) {
          // 字体里没有这个字时用系统字体兜底。
          // 字号必须跟随 scale（和手写笔画同比例），否则会出现
          // 「笔画字小、兜底字大」——看起来就像中途换了字体。
          final tp = TextPainter(
            text: TextSpan(
              text: g.char,
              style: TextStyle(
                fontSize: fontSize * scale / (fontSize / unitHeight),
                fontWeight: FontWeight.w600,
                foreground: Paint()..shader = shader,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          canvas.saveLayer(
            null,
            Paint()..color = Colors.white.withValues(alpha: a),
          );
          tp.paint(
            canvas,
            Offset(
              x + (g.advance * scale - tp.width) / 2,
              baselineY - tp.height * .82,
            ),
          );
          canvas.restore();
          cursor = Offset(
            x + g.advance * scale / 2,
            baselineY - tp.height * .35,
          );
        }
      } else {
        final yShift = -g.maxY;
        final xShift = -g.minX;
        for (final s in g.strokes) {
          final st = g.timeStart + s.start;
          final en = g.timeStart + s.end;
          if (elapsed <= st || s.points.length < 2) continue;
          final frac = ((elapsed - st) / math.max(.001, en - st)).clamp(
            0.0,
            1.0,
          );
          final path = _buildPath(
            s.points,
            x,
            scale,
            xShift,
            yShift,
            baselineY,
          );
          if (frac >= 1) {
            canvas.drawPath(path, glow);
            canvas.drawPath(path, stroke);
          } else {
            final metric = path.computeMetrics().first;
            final part = metric.extractPath(0, metric.length * frac);
            canvas.drawPath(part, glow);
            canvas.drawPath(part, stroke);
            final tan = metric.getTangentForOffset(metric.length * frac);
            if (tan != null) cursor = tan.position;
          }
        }
      }
      x += g.advance * scale + gap;
    }

    if (cursor != null) {
      canvas.drawCircle(
        cursor,
        math.max(4.0, fontSize * .11),
        Paint()
          ..color = Colors.white.withValues(alpha: .25)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, fontSize * .08),
      );
      canvas.drawCircle(
        cursor,
        math.max(2.0, fontSize * .055),
        Paint()..shader = shader,
      );
    }
  }

  Path _buildPath(
    List<Offset> pts,
    double x,
    double scale,
    double xShift,
    double yShift,
    double baselineY,
  ) {
    Offset m(Offset p) => Offset(
          x + (p.dx + xShift) * scale,
          baselineY + (p.dy + yShift) * scale,
        );
    final path = Path();
    final first = m(pts.first);
    path.moveTo(first.dx, first.dy);
    if (pts.length == 2) {
      final l = m(pts[1]);
      path.lineTo(l.dx, l.dy);
      return path;
    }
    for (var i = 1; i < pts.length - 1; i++) {
      final cur = m(pts[i]);
      final next = m(pts[i + 1]);
      final mid = Offset((cur.dx + next.dx) / 2, (cur.dy + next.dy) / 2);
      path.quadraticBezierTo(cur.dx, cur.dy, mid.dx, mid.dy);
    }
    final last = m(pts.last);
    path.lineTo(last.dx, last.dy);
    return path;
  }

  @override
  bool shouldRepaint(covariant _HandwritingPainter old) =>
      old.elapsed != elapsed || old.glyphs != glyphs;
}
