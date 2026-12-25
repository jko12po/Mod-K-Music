import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import 'favorite_button.dart';
import 'song_artwork.dart';

/// 「唱片架」：喜欢歌单的沉浸式卡片视图。
///
/// 参考 QQ 音乐唱片架：
/// - 一整排透明 CD 盒沿对角线扇形铺开，当前唱片被「抽」到右前方；
/// - 后方越远越小、越模糊，前方（上一张）越大、越虚化；
/// - 拖动 / 点击 / 自动切歌时整排唱片连续滚动，换到下一张；
/// - 顶部当前歌曲信息、底部波形进度 + 喜欢 / 帮我挑一首 / 唱片架设置。
class RecordRackView extends StatefulWidget {
  const RecordRackView({
    super.key,
    required this.songs,
    required this.player,
    required this.auth,
    required this.onExit,
    required this.onSearch,
    required this.onPlaySong,
  });

  final List<Song> songs;
  final PlayerController player;
  final AuthController auth;

  /// 返回歌曲列表。
  final VoidCallback onExit;

  /// 切回列表并打开搜索。
  final VoidCallback onSearch;

  /// 播放某首歌（同时把整个歌单设为播放队列）。
  final Future<void> Function(Song song) onPlaySong;

  @override
  State<RecordRackView> createState() => _RecordRackViewState();
}

class _RackEntry {
  const _RackEntry({
    required this.songIndex,
    required this.slot,
    required this.rep,
  });

  final int songIndex;
  final double slot;
  final int rep;
}

class _SlotSpec {
  const _SlotSpec({
    required this.left,
    required this.top,
    required this.width,
    required this.blur,
  });

  final double left;
  final double top;
  final double width;
  final double blur;
}

/// 以 1224 × 2700 参考屏幕为基准的槽位（单位：参考像素）。
///
/// slot 0 是当前唱片（被抽到右前方），负数在左前方（上一张，越往前越大、越糊），
/// 正数往右上后方退去（下一张，越往后越小、越糊）。
const Map<int, _SlotSpec> _kRackSlots = {
  -6: _SlotSpec(left: -560, top: 1520, width: 960, blur: 15),
  -5: _SlotSpec(left: -450, top: 1460, width: 880, blur: 11),
  -4: _SlotSpec(left: -340, top: 1400, width: 810, blur: 7.5),
  -3: _SlotSpec(left: -230, top: 1340, width: 745, blur: 4.8),
  -2: _SlotSpec(left: -120, top: 1280, width: 685, blur: 2.8),
  -1: _SlotSpec(left: -10, top: 1220, width: 625, blur: 1.2),
  0: _SlotSpec(left: 530, top: 1240, width: 500, blur: 0),
  1: _SlotSpec(left: 235, top: 1100, width: 470, blur: 0.6),
  2: _SlotSpec(left: 320, top: 1040, width: 410, blur: 1.1),
  3: _SlotSpec(left: 405, top: 990, width: 355, blur: 1.7),
  4: _SlotSpec(left: 490, top: 945, width: 305, blur: 2.5),
  5: _SlotSpec(left: 565, top: 905, width: 262, blur: 3.5),
  6: _SlotSpec(left: 640, top: 870, width: 224, blur: 4.8),
  7: _SlotSpec(left: 710, top: 838, width: 192, blur: 6.2),
  8: _SlotSpec(left: 780, top: 808, width: 165, blur: 8),
  9: _SlotSpec(left: 845, top: 780, width: 142, blur: 10),
  10: _SlotSpec(left: 905, top: 755, width: 122, blur: 12),
  11: _SlotSpec(left: 965, top: 730, width: 105, blur: 14),
  12: _SlotSpec(left: 1020, top: 708, width: 90, blur: 16),
  13: _SlotSpec(left: 1075, top: 686, width: 78, blur: 18),
};

const double _kRackRefWidth = 1224;
const double _kRackCardSize = 540;
const double _kRackShear = 0.265;

_SlotSpec _rackSpecFor(double slot) {
  final clamped = slot.clamp(-6.0, 13.0);
  final lo = clamped.floor();
  final hi = clamped.ceil();
  final a = _kRackSlots[lo]!;
  if (lo == hi) return a;
  final b = _kRackSlots[hi]!;
  final t = clamped - lo;
  return _SlotSpec(
    left: a.left + (b.left - a.left) * t,
    top: a.top + (b.top - a.top) * t,
    width: a.width + (b.width - a.width) * t,
    blur: a.blur + (b.blur - a.blur) * t,
  );
}

class _RecordRackViewState extends State<RecordRackView>
    with TickerProviderStateMixin {
  late final AnimationController _slide;
  late final AnimationController _enter;
  late final AnimationController _popController;
  final ValueNotifier<double> _pop = ValueNotifier<double>(0);
  final ValueNotifier<double> _scroll = ValueNotifier<double>(0);
  int _centerIndex = 0;

  double _slideFrom = 0;
  double _slideTo = 0;
  bool _slidePlay = false;
  Curve _slideCurve = Curves.easeOutCubic;

  bool _dragging = false;
  double _dragStartScroll = 0;
  double _dragStartX = 0;

  String _lastPlayerKey = '';
  bool _autoRandom = false;
  Timer? _randomTimer;

  String _waveformKey = '';
  List<double> _waveform = const [];

  double _screenWidth = 400;

  @override
  void initState() {
    super.initState();
    _slide = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    )
      ..addListener(_onSlideTick)
      ..addStatusListener(_onSlideStatus);
    _enter = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    )..forward();
    _popController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    )..addListener(() {
        _pop.value = Curves.easeOutBack.transform(_popController.value).clamp(
          0.0,
          1.15,
        );
      });
    widget.player.addListener(_onPlayerChanged);
    _lastPlayerKey = _keyOf(widget.player.currentSong);
    _resetScrollToPlayer();
    _triggerPop();
    _applySystemUi();
  }

  @override
  void didUpdateWidget(covariant RecordRackView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.player, widget.player)) {
      oldWidget.player.removeListener(_onPlayerChanged);
      widget.player.addListener(_onPlayerChanged);
    }
    if (!identical(oldWidget.songs, widget.songs) &&
        !_sameSongOrder(oldWidget.songs, widget.songs)) {
      _handleSongsChanged(oldWidget.songs, widget.songs);
    }
  }

  @override
  void dispose() {
    widget.player.removeListener(_onPlayerChanged);
    _randomTimer?.cancel();
    _slide.dispose();
    _enter.dispose();
    _popController.dispose();
    _scroll.dispose();
    if (Platform.isAndroid) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  void _applySystemUi() {
    if (!Platform.isAndroid) return;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  String _keyOf(Song? song) {
    if (song == null) return '';
    final hash = song.hash.trim();
    if (hash.isNotEmpty) return '${song.source.name}:$hash';
    if (song.id.isNotEmpty) return '${song.source.name}:id:${song.id}';
    return '${song.source.name}:${song.title}:${song.artist}';
  }

  bool _sameSongOrder(List<Song> a, List<Song> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (_keyOf(a[i]) != _keyOf(b[i])) return false;
    }
    return true;
  }

  int _mod(int value, int n) {
    if (n <= 0) return 0;
    return ((value % n) + n) % n;
  }

  int _indexOfSong(Song song, [List<Song>? list]) {
    final songs = list ?? widget.songs;
    final key = _keyOf(song);
    for (var i = 0; i < songs.length; i++) {
      if (_keyOf(songs[i]) == key) return i;
    }
    return -1;
  }

  Song get _currentSong => widget.songs[_centerIndex];

  void _resetScrollToPlayer() {
    final n = widget.songs.length;
    if (n == 0) {
      _centerIndex = 0;
      _scroll.value = 0;
      return;
    }
    final current = widget.player.currentSong;
    var index = current == null ? -1 : _indexOfSong(current);
    if (index < 0) index = 0;
    _centerIndex = index;
    _scroll.value = index.toDouble();
  }

  void _handleSongsChanged(List<Song> oldSongs, List<Song> newSongs) {
    _slide.stop();
    _dragging = false;
    final n = newSongs.length;
    if (n == 0) {
      _centerIndex = 0;
      _scroll.value = 0;
      return;
    }
    final oldIndex = _centerIndex;
    final previous = (oldIndex >= 0 && oldIndex < oldSongs.length)
        ? oldSongs[oldIndex]
        : null;
    final fractional = _scroll.value - _scroll.value.roundToDouble();
    var newIndex = previous == null ? -1 : _indexOfSong(previous, newSongs);
    if (newIndex < 0) newIndex = _mod(_scroll.value.round(), n);
    _centerIndex = newIndex;
    _scroll.value = newIndex + fractional;
  }

  double _nearestDelta(int index) {
    final n = widget.songs.length;
    if (n == 0) return 0;
    var d = index - _scroll.value;
    d = d % n;
    if (d > n / 2) d -= n;
    return d;
  }

  void _setScroll(double value) {
    _scroll.value = value;
    final n = widget.songs.length;
    if (n == 0) return;
    final next = _mod(value.round(), n);
    if (next != _centerIndex) {
      setState(() => _centerIndex = next);
    }
  }

  void _onSlideTick() {
    final t = _slideCurve.transform(_slide.value);
    _setScroll(_slideFrom + (_slideTo - _slideFrom) * t);
  }

  void _onSlideStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _setScroll(_slideTo);
    _triggerPop();
    if (_slidePlay) {
      _slidePlay = false;
      unawaited(_playCurrent());
    }
  }

  /// 当前唱片从唱片架里「弹出来」：带回弹的向前抽出动画。
  void _triggerPop() {
    _pop.value = 0;
    _popController.forward(from: 0);
  }

  void _animateScrollTo(
    double target, {
    required bool play,
    Duration? duration,
  }) {
    if (widget.songs.isEmpty) return;
    _slideCurve = Curves.easeOutCubic;
    _slideFrom = _scroll.value;
    _slideTo = target;
    _slidePlay = play;
    _slide.duration = duration ?? const Duration(milliseconds: 420);
    _slide.forward(from: 0);
  }

  void _onPlayerChanged() {
    final song = widget.player.currentSong;
    final key = _keyOf(song);
    if (key == _lastPlayerKey) return;
    _lastPlayerKey = key;
    if (song == null || widget.songs.isEmpty || _dragging) return;
    final index = _indexOfSong(song);
    if (index < 0) return;
    final current = _mod(_scroll.value.round(), widget.songs.length);
    if (index == current) return;
    _animateScrollTo(
      _scroll.value + _nearestDelta(index),
      play: false,
      duration: const Duration(milliseconds: 460),
    );
  }

  Future<void> _playCurrent() async {
    if (widget.songs.isEmpty) return;
    final song = _currentSong;
    _lastPlayerKey = _keyOf(song);
    try {
      await widget.onPlaySong(song);
    } catch (_) {
      // 播放失败的提示由外层页面统一处理。
    }
  }

  void _syncRandomTimer() {
    _randomTimer?.cancel();
    _randomTimer = null;
    if (!_autoRandom) return;
    _randomTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted || _dragging || _slide.isAnimating) return;
      if (widget.songs.length < 2) return;
      _pickRandom();
    });
  }

  void _pickRandom() {
    final n = widget.songs.length;
    if (n == 0) return;
    if (n == 1) {
      if (!_slide.isAnimating) unawaited(_playCurrent());
      return;
    }
    final current = _mod(_scroll.value.round(), n);
    final random = math.Random();
    var next = random.nextInt(n - 1);
    if (next >= current) next++;
    _animateScrollTo(
      _scroll.value + _nearestDelta(next),
      play: true,
      duration: const Duration(milliseconds: 520),
    );
  }

  void _onDragStart(DragStartDetails details) {
    _slide.stop();
    _dragging = true;
    _slidePlay = false;
    _popController.stop();
    _pop.value = 0;
    _dragStartScroll = _scroll.value;
    _dragStartX = details.localPosition.dx;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_dragging) return;
    final unit = _screenWidth * 0.42;
    final dx = details.localPosition.dx - _dragStartX;
    _setScroll(_dragStartScroll - dx / unit);
  }

  void _onDragEnd(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    final unit = _screenWidth * 0.42;
    final velocity = details.primaryVelocity ?? 0;
    final projected = _scroll.value - (velocity / unit) * 0.16;
    final target = projected.roundToDouble();
    final changed = _mod(target.round(), widget.songs.length) !=
        _mod(_dragStartScroll.round(), widget.songs.length);
    _animateScrollTo(
      target,
      play: changed,
      duration: const Duration(milliseconds: 380),
    );
  }

  void _onCardTap(double slot) {
    if (_slide.isAnimating || _dragging) return;
    if (slot.abs() < 0.5) {
      final p = widget.player;
      final isCurrent =
          p.currentSong != null && _keyOf(p.currentSong) == _keyOf(_currentSong);
      if (!isCurrent) {
        unawaited(_playCurrent());
        return;
      }
      if (!p.isPlaying) {
        unawaited(p.play());
      } else {
        unawaited(p.pause());
      }
      return;
    }
    _animateScrollTo(
      _scroll.value + slot,
      play: true,
      duration: const Duration(milliseconds: 480),
    );
  }

  List<_RackEntry> _entriesFor(double scroll) {
    final n = widget.songs.length;
    final entries = <_RackEntry>[];
    if (n == 0) return entries;
    for (var i = 0; i < n; i++) {
      final base = i - scroll;
      var rep = (-4.8 - base) / n;
      var start = rep.ceil();
      var slot = base + start * n;
      while (slot <= 10.0) {
        entries.add(_RackEntry(songIndex: i, slot: slot, rep: start));
        start++;
        slot += n;
      }
    }
    entries.sort((a, b) => b.slot.compareTo(a.slot));
    return entries;
  }

  List<double> _waveformFor(Song song) {
    final key = _keyOf(song);
    if (_waveformKey == key && _waveform.isNotEmpty) return _waveform;
    final seed = song.hash.isNotEmpty
        ? song.hash.hashCode
        : (song.id.isNotEmpty ? song.id.hashCode : song.title.hashCode);
    final random = math.Random(seed);
    final bars = 92;
    final values = List<double>.generate(bars, (i) {
      final noise = 0.08 + random.nextDouble() * 0.14;
      if (i < 14) {
        final decay = math.pow(1 - i / 14, 1.6).toDouble();
        return (0.24 + decay * 0.76 + random.nextDouble() * 0.05).clamp(0.0, 1.0);
      }
      return noise;
    });
    _waveformKey = key;
    _waveform = values;
    return values;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        widget.onExit();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: Brightness.light,
          systemStatusBarContrastEnforced: false,
          systemNavigationBarContrastEnforced: false,
        ),
        child: Material(
          color: const Color(0xFF38333E),
          child: _enter.isCompleted
              ? (widget.songs.isEmpty
                    ? _buildEmpty(theme)
                    : MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.05,
                        child: _buildContent(context),
                      ))
              : AnimatedBuilder(
                  animation: _enter,
                  builder: (context, child) {
                    final t = Curves.easeOutCubic.transform(_enter.value);
                    return Opacity(
                      opacity: t.clamp(0.0, 1.0),
                      child: Transform.scale(
                        scale: 0.9 + 0.1 * t,
                        alignment: Alignment.bottomCenter,
                        child: child,
                      ),
                    );
                  },
                  child: widget.songs.isEmpty
                      ? _buildEmpty(theme)
                      : MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.05,
                          child: _buildContent(context),
                        ),
                ),
        ),
      ),
    );
  }

  Widget _buildEmpty(ThemeData theme) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '还没有可以试听的歌曲',
            style: theme.textTheme.bodyLarge?.copyWith(color: Colors.white70),
          ),
          const SizedBox(height: 16),
          TextButton(
            onPressed: widget.onExit,
            child: const Text('返回歌曲列表'),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        _screenWidth = width;
        final u = width / _kRackRefWidth;
        final song = _currentSong;
        return Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              child: _RackBackdrop(song: song, player: widget.player),
            ),
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: _onDragStart,
                onHorizontalDragUpdate: _onDragUpdate,
                onHorizontalDragEnd: _onDragEnd,
                child: ValueListenableBuilder<double>(
                  valueListenable: _scroll,
                  builder: (context, scroll, _) {
                    return ValueListenableBuilder<double>(
                      valueListenable: _pop,
                      builder: (context, pop, _) =>
                          _buildRack(scroll, u, width, pop),
                    );
                  },
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: _buildHeader(context, u, song),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _buildFooter(context, u, song),
            ),
          ],
        );
      },
    );
  }

  Widget _buildRack(double scroll, double u, double width, double pop) {
    final entries = _entriesFor(scroll);
    final children = <Widget>[];
    for (final entry in entries) {
      final spec = _rackSpecFor(entry.slot);
      final song = widget.songs[entry.songIndex];
      final isActive = entry.slot.abs() < 0.55;
      final cardPop = isActive ? pop : 0.0;
      // 当前唱片向前弹出：向右下位移、放大、回正并加深投影。
      final left = spec.left * u + 110 * u * cardPop;
      final top = spec.top * u + 66 * u * cardPop;
      final scale = (spec.width / _kRackCardSize) * (1 + 0.18 * cardPop);
      final cx = _kRackCardSize * u * 0.5;
      final cy = _kRackCardSize * 1.03 * u * 0.5;
      // 3D 透视：每张唱片盒沿架子向纵深倾斜，配合错切与侧壁厚度形成
      // 实体 CD 盒的立体感（不是贴平的卡片）。
      final yaw = entry.slot > 0.5
          ? -0.46 - (entry.slot - 0.5) * 0.035
          : -0.34;
      final matrix = Matrix4.identity()
        ..setEntry(3, 2, 0.0032)
        ..setEntry(1, 0, _kRackShear)
        ..scaleByDouble(scale, scale, 1.0, 1.0)
        ..translateByDouble(cx, cy, 0, 1)
        ..rotateY(yaw * (1 - 0.45 * cardPop))
        ..rotateZ(-0.02)
        ..translateByDouble(-cx, -cy, 0, 1);
      final sigma = isActive ? 0.0 : spec.blur * u;
      final haze = entry.slot > 2.0
          ? ((entry.slot - 2.0) * 0.045).clamp(0.0, 0.22)
          : 0.0;
      children.add(
        Positioned(
          left: left,
          top: top,
          width: _kRackCardSize * u,
          height: _kRackCardSize * 1.03 * u,
          child: Transform(
            transform: matrix,
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              child: ImageFiltered(
                enabled: sigma > 0.25,
                imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _onCardTap(entry.slot),
                  child: _RackCard(
                    key: ValueKey(
                      'rack-${_keyOf(song)}-${entry.rep}',
                    ),
                    song: song,
                    size: _kRackCardSize * u,
                    haze: haze,
                    pop: cardPop,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return ClipRect(
      child: Stack(clipBehavior: Clip.hardEdge, children: children),
    );
  }

  Widget _buildHeader(BuildContext context, double u, Song song) {
    final top = MediaQuery.paddingOf(context).top + 138 * u;
    final button = 157 * u;
    final subtitle = <String>[
      if (song.artist.trim().isNotEmpty) song.artist.trim(),
      if ((song.albumName ?? '').trim().isNotEmpty) song.albumName!.trim(),
    ].join(' · ');
    return Padding(
      padding: EdgeInsets.only(top: top, left: 48 * u, right: 48 * u),
      child: SizedBox(
        height: 320 * u,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _RackCircleButton(
                  size: button,
                  tooltip: '搜索',
                  onTap: widget.onSearch,
                  child: Icon(
                    Icons.search_rounded,
                    size: button * 0.46,
                    color: Colors.white.withValues(alpha: 0.92),
                  ),
                ),
                const Spacer(),
                _RackCircleButton(
                  size: button,
                  tooltip: '唱片架设置',
                  onTap: _showRackSheet,
                  child: _ShelfIcon(
                    size: button * 0.46,
                    color: Colors.white.withValues(alpha: 0.94),
                  ),
                ),
              ],
            ),
            Positioned(
              top: 0,
              left: button + 18 * u,
              right: button + 18 * u,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    layoutBuilder: (current, previous) {
                      return Stack(
                        alignment: Alignment.topCenter,
                        children: [...previous, ?current],
                      );
                    },
                    child: Text(
                      song.title,
                      key: ValueKey('rack-title-${_keyOf(song)}'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 72 * u,
                        fontWeight: FontWeight.w700,
                        height: 1.14,
                        letterSpacing: 0.5 * u,
                      ),
                    ),
                  ),
                  SizedBox(height: 16 * u),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    child: Text(
                      subtitle,
                      key: ValueKey('rack-sub-${_keyOf(song)}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.68),
                        fontSize: 36 * u,
                        fontWeight: FontWeight.w400,
                        height: 1.25,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFooter(BuildContext context, double u, Song song) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final control = 170 * u;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom + 60 * u),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 76 * u),
            child: _RackWaveform(
              player: widget.player,
              song: song,
              songKey: _keyOf(song),
              heights: _waveformFor(song),
              height: 126 * u,
              unit: u,
            ),
          ),
          SizedBox(height: 22 * u),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 54 * u),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                AnimatedBuilder(
                  animation: widget.auth,
                  builder: (context, _) {
                    final liked = FavoriteAction.isLiked(widget.auth, song);
                    return _RackCircleButton(
                      size: control,
                      tooltip: liked ? '取消喜欢' : '喜欢',
                      onTap: () => FavoriteAction.toggle(
                        context,
                        widget.auth,
                        song,
                      ),
                      child: Icon(
                        liked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        size: control * 0.5,
                        color: liked
                            ? const Color(0xFFFF4D6D)
                            : Colors.white.withValues(alpha: 0.88),
                      ),
                    );
                  },
                ),
                const Spacer(),
                _RackPickButton(
                  height: 155 * u,
                  width: 525 * u,
                  unit: u,
                  onTap: _pickRandom,
                ),
                const Spacer(),
                _RackCircleButton(
                  size: control,
                  tooltip: '唱片架设置',
                  onTap: _showRackSheet,
                  child: Icon(
                    Icons.tune_rounded,
                    size: control * 0.48,
                    color: Colors.white.withValues(alpha: 0.92),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showRackSheet() async {
    final u = _screenWidth / _kRackRefWidth;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.18),
      isScrollControlled: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            Widget row(
              String title,
              String description,
              bool value,
              ValueChanged<bool> onChanged,
            ) {
              return Padding(
                padding: EdgeInsets.symmetric(vertical: 30 * u),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 60 * u,
                              fontWeight: FontWeight.w500,
                              height: 1.2,
                            ),
                          ),
                          SizedBox(height: 10 * u),
                          Text(
                            description,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.62),
                              fontSize: 38 * u,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: 24 * u),
                    _RackSwitch(
                      value: value,
                      width: 144 * u,
                      height: 82 * u,
                      unit: u,
                      onChanged: (next) {
                        setSheetState(() => onChanged(next));
                      },
                    ),
                  ],
                ),
              );
            }

            return SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(56 * u, 0, 56 * u, 60 * u),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(46 * u),
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: 36, sigmaY: 36),
                    child: Container(
                      padding: EdgeInsets.fromLTRB(78 * u, 46 * u, 78 * u, 68 * u),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(46 * u),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.10),
                          width: 1,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '唱片架',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 66 * u,
                              fontWeight: FontWeight.w600,
                              height: 1.2,
                            ),
                          ),
                          SizedBox(height: 20 * u),
                          row(
                            '自动随机切换',
                            '随机抽出另一张唱片并试听',
                            _autoRandom,
                            (v) {
                              _autoRandom = v;
                              _syncRandomTimer();
                            },
                          ),
                          SizedBox(height: 26 * u),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              Navigator.of(sheetContext).pop();
                              widget.onExit();
                            },
                            child: Container(
                              height: 154 * u,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(100),
                              ),
                              child: Text(
                                '返回歌曲列表',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 54 * u,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// 唱片架背景：当前封面的重度模糊 + 暗色渐变，颜色随唱片切换。
class _RackBackdrop extends StatelessWidget {
  const _RackBackdrop({required this.song, required this.player});

  final Song song;
  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: const Color(0xFF38333E)),
        ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: 32, sigmaY: 32),
          child: Transform.scale(
            scale: 1.3,
            child: SongArtwork(
              song: song,
              size: double.infinity,
              borderRadius: 0,
              cacheWidth: 512,
            ),
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0x66332F39),
                Color(0x992E2A33),
                Color(0xCC2A2630),
              ],
              stops: [0.0, 0.55, 1.0],
            ),
          ),
        ),
      ],
    );
  }
}

class _RackCircleButton extends StatelessWidget {
  const _RackCircleButton({
    required this.size,
    required this.tooltip,
    required this.onTap,
    required this.child,
  });

  final double size;
  final String tooltip;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: Colors.white.withValues(alpha: 0.075),
          shape: CircleBorder(
            side: BorderSide(
              color: Colors.white.withValues(alpha: 0.10),
              width: 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox.square(
              dimension: size,
              child: Center(child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class _RackPickButton extends StatelessWidget {
  const _RackPickButton({
    required this.height,
    required this.width,
    required this.unit,
    required this.onTap,
  });

  final double height;
  final double width;
  final double unit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF1C1B24);
    return Semantics(
      button: true,
      label: '帮我挑一首',
      child: Material(
        color: const Color(0xFFDEDFF3),
        borderRadius: BorderRadius.circular(height),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: height,
            width: width,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.shuffle_rounded, size: 70 * unit, color: ink),
                SizedBox(width: 20 * unit),
                Text(
                  '帮我挑一首',
                  style: TextStyle(
                    color: ink,
                    fontSize: 56 * unit,
                    fontWeight: FontWeight.w600,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RackSwitch extends StatelessWidget {
  const _RackSwitch({
    required this.value,
    required this.width,
    required this.height,
    required this.unit,
    required this.onChanged,
  });

  final bool value;
  final double width;
  final double height;
  final double unit;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final thumb = height * 0.72;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: width,
        height: height,
        padding: EdgeInsets.all((height - thumb) / 2),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: value ? 0.34 : 0.16),
          borderRadius: BorderRadius.circular(height),
        ),
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: thumb,
          height: thumb,
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

/// 波形进度条：点击/拖动跳转播放进度。
class _RackWaveform extends StatelessWidget {
  const _RackWaveform({
    required this.player,
    required this.song,
    required this.songKey,
    required this.heights,
    required this.height,
    required this.unit,
  });

  final PlayerController player;
  final Song song;
  final String songKey;
  final List<double> heights;
  final double height;
  final double unit;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          void seekTo(double dx) {
            final duration = player.duration;
            if (duration <= Duration.zero) return;
            final ratio = (dx / width).clamp(0.0, 1.0);
            unawaited(
              player.seek(
                Duration(
                  milliseconds: (duration.inMilliseconds * ratio).round(),
                ),
              ),
            );
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => seekTo(d.localPosition.dx),
            onHorizontalDragUpdate: (d) => seekTo(d.localPosition.dx),
            child: ValueListenableBuilder<Duration>(
              valueListenable: player.positionNotifier,
              builder: (context, _, _) {
                final isCurrent = player.currentSong != null &&
                    (player.currentSong!.hash.isNotEmpty
                        ? '${player.currentSong!.source.name}:${player.currentSong!.hash.trim()}'
                        : '${player.currentSong!.source.name}:id:${player.currentSong!.id}') ==
                        songKey;
                final duration = player.duration;
                final position = player.position;
                final progress = (!isCurrent || duration <= Duration.zero)
                    ? 0.0
                    : (position.inMilliseconds / duration.inMilliseconds)
                          .clamp(0.0, 1.0);
                return CustomPaint(
                  painter: _RackWaveformPainter(
                    heights: heights,
                    progress: progress,
                    unit: unit,
                  ),
                  child: const SizedBox.expand(),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _RackWaveformPainter extends CustomPainter {
  _RackWaveformPainter({
    required this.heights,
    required this.progress,
    required this.unit,
  });

  final List<double> heights;
  final double progress;
  final double unit;

  @override
  void paint(Canvas canvas, Size size) {
    final baseline = size.height;
    final maxBar = size.height * 0.74;
    final count = heights.length;
    if (count == 0 || size.width <= 0) return;
    final period = size.width / count;
    final barWidth = math.max(1.6 * unit, period * 0.26);
    final paint = Paint()..isAntiAlias = true;
    final dotX = (size.width * progress).clamp(0.0, size.width);
    final dotY = 5.0 * unit;
    for (var i = 0; i < count; i++) {
      final h = math.max(3.0 * unit, heights[i] * maxBar);
      final x = period * i + period / 2;
      paint.color = (i + 0.5) / count <= progress
          ? Colors.white
          : Colors.white.withValues(alpha: 0.30);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x - barWidth / 2, baseline - h, barWidth, h),
          Radius.circular(barWidth / 2),
        ),
        paint,
      );
    }
    final linePaint = Paint()
      ..color = Colors.white
      ..strokeWidth = math.max(1.4, 2.4 * unit)
      ..isAntiAlias = true;
    canvas.drawLine(Offset(dotX, dotY), Offset(dotX, baseline), linePaint);
    canvas.drawCircle(
      Offset(dotX, dotY),
      6.5 * unit,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant _RackWaveformPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.heights != heights ||
        oldDelegate.unit != unit;
  }
}

/// 唱片盒：透明 CD 盒的银色边框 + 封面。
///
/// 所有唱片都用同一个基准尺寸渲染（封面解码尺寸固定），外层再通过矩阵缩放 +
/// 错切 + 轻微透视形成扇形纵深，避免动画时反复按不同尺寸解码图片。
class _RackCard extends StatelessWidget {
  const _RackCard({
    super.key,
    required this.song,
    required this.size,
    this.haze = 0,
    this.pop = 0,
  });

  final Song song;
  final double size;

  /// 远处卡片的空气透视（越远越泛白、越淡）。
  final double haze;

  /// 当前唱片从架子中弹出的程度（0~1.15）。
  final double pop;

  @override
  Widget build(BuildContext context) {
    final s = size;
    final h = s * 1.03;
    final insetX = s * 0.048;
    final insetY = s * 0.065;
    final cover = s - insetX * 2;
    return SizedBox(
      width: s,
      height: h,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(painter: _JewelCasePainter(pop: pop)),
          ),
          Positioned(
            left: insetX,
            right: insetX,
            top: insetY,
            bottom: insetY,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(s * 0.006),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  SongArtwork(
                    song: song,
                    size: cover,
                    borderRadius: s * 0.006,
                    cacheWidth: 640,
                  ),
                  // 透明盒面的斜向反光。
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Colors.white.withValues(alpha: 0.14),
                            Colors.white.withValues(alpha: 0.0),
                            Colors.white.withValues(alpha: 0.05),
                          ],
                          stops: const [0, 0.36, 1],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (haze > 0.004)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFFB9C6D2).withValues(alpha: haze),
                    borderRadius: BorderRadius.circular(s * 0.014),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// CD 盒的实体结构：左上角露出的透明塑料侧壁 + 多层倒角银边 + 合页 + 书脊。
class _JewelCasePainter extends CustomPainter {
  const _JewelCasePainter({this.pop = 0});

  final double pop;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final r = w * 0.014;
    final depthX = w * 0.062;
    final depthY = w * 0.030;

    Paint grad(Rect rect, List<Color> colors, [List<double>? stops]) {
      return Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
          stops: stops,
        ).createShader(rect);
    }

    // 1. 落在后面唱片上的投影（向左下方压出厚度，明显区分前后层）。
    final shadow = RRect.fromRectAndRadius(
      Rect.fromLTWH(-depthX - w * 0.02, -depthY + w * 0.03, w, h),
      Radius.circular(r),
    );
    canvas.drawRRect(
      shadow,
      Paint()
        ..color = Colors.black.withValues(alpha: (0.68 + 0.22 * pop).clamp(0, 1))
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * (0.045 + 0.03 * pop)),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * (0.04 + 0.04 * pop), w * (0.045 + 0.03 * pop), w, h),
        Radius.circular(r),
      ),
      Paint()
        ..color = Colors.black.withValues(alpha: (0.42 + 0.18 * pop).clamp(0, 1))
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * (0.06 + 0.04 * pop)),
    );

    // 2. 透明塑料盒的厚度：向左上偏移，露出明显的左侧壁与顶面。
    final backRect = Rect.fromLTWH(-depthX, -depthY, w, h);
    final back = RRect.fromRectAndRadius(backRect, Radius.circular(r));
    canvas.drawRRect(
      back,
      grad(
        backRect,
        const [
          Color(0xFFF2F6F8),
          Color(0xFF9DA8B2),
          Color(0xFF4C5660),
          Color(0xFFAAB6BF),
        ],
        const [0, 0.22, 0.62, 1],
      ),
    );
    canvas.drawRRect(
      back,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.006
        ..color = const Color(0xCC252D35),
    );
    // 侧壁内侧的竖向亮条（塑料折边的高光）
    canvas.drawRect(
      Rect.fromLTWH(-depthX + w * 0.008, -depthY + h * 0.06, w * 0.014, h * 0.88),
      Paint()..color = Colors.white.withValues(alpha: 0.55),
    );
    for (final fx in const [0.024, 0.036, 0.048]) {
      canvas.drawLine(
        Offset(-depthX + w * fx, -depthY + h * 0.08),
        Offset(-depthX + w * fx, -depthY + h * 0.92),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.26)
          ..strokeWidth = w * 0.003,
      );
    }

    // 3. 正面：从外到内叠出「暗边 - 亮倒角 - 凹槽 - 内唇 - 深缝」。
    RRect inset(double x, double y) {
      return RRect.fromRectAndRadius(
        Rect.fromLTWH(x * w, y * w, w - 2 * x * w, h - 2 * y * w),
        Radius.circular(math.max(1, r - x * w * 0.5)),
      );
    }

    void ring(RRect outer, RRect inner, Paint paint) {
      final path = Path.combine(
        PathOperation.difference,
        Path()..addRRect(outer),
        Path()..addRRect(inner),
      );
      canvas.drawPath(path, paint);
    }

    final faceRect = Rect.fromLTWH(0, 0, w, h);
    final face = inset(0, 0);
    canvas.drawRRect(
      face,
      grad(
        faceRect,
        const [
          Color(0xFFF4F7F8),
          Color(0xFFC5CDD4),
          Color(0xFFE9ECEF),
          Color(0xFF98A2AB),
          Color(0xFFD6DCE1),
        ],
        const [0, 0.22, 0.48, 0.76, 1],
      ),
    );
    // 最外圈暗边（更粗，强化实体轮廓）
    ring(face, inset(0.008, 0.010), Paint()..color = const Color(0xFF1D2329));
    // 亮银倒角
    ring(
      inset(0.008, 0.010),
      inset(0.020, 0.024),
      grad(
        faceRect,
        const [Color(0xFFFFFFFF), Color(0xFFD9E0E6), Color(0xFF77838D)],
        const [0, 0.5, 1],
      ),
    );
    // 凹槽（上暗下亮，形成倒角）
    ring(
      inset(0.020, 0.024),
      inset(0.034, 0.044),
      grad(
        faceRect,
        const [Color(0xFF38414A), Color(0xFF7D8892), Color(0xFFD0D8DF)],
        const [0, 0.55, 1],
      ),
    );
    // 内侧亮唇
    ring(
      inset(0.034, 0.044),
      inset(0.042, 0.056),
      grad(
        faceRect,
        const [Color(0xFFFFFFFF), Color(0xFFC6D0D8), Color(0xFF7E8A94)],
        const [0, 0.5, 1],
      ),
    );
    // 深色缝
    ring(
      inset(0.042, 0.056),
      inset(0.048, 0.065),
      Paint()..color = const Color(0xFF0E1216),
    );

    // 顶部/底部的横向塑料棱：让一排 CD 盒的上下边缘清晰可辨，
    // 形成「一摞实体盒子」而不是贴平的方卡。
    canvas.drawRect(
      Rect.fromLTWH(w * 0.02, h * 0.008, w * 0.96, h * 0.014),
      grad(
        Rect.fromLTWH(0, 0, w, h * 0.03),
        [Colors.black.withValues(alpha: 0.55), Colors.white.withValues(alpha: 0.32)],
        const [0, 1],
      ),
    );
    canvas.drawRect(
      Rect.fromLTWH(w * 0.02, h - h * 0.022, w * 0.96, h * 0.014),
      grad(
        Rect.fromLTWH(0, h - h * 0.03, w, h * 0.03),
        [Colors.white.withValues(alpha: 0.42), Colors.black.withValues(alpha: 0.45)],
        const [0, 1],
      ),
    );

    // 封面四周边缘的暗角（封面陷在透明盒里，而不是贴在表面）。
    final inner = inset(0.048, 0.065);
    canvas.drawRRect(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.010
        ..color = Colors.black.withValues(alpha: 0.42)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.006),
    );

    // 4. 左侧书脊的竖向细纹。
    final spineTop = h * 0.11;
    final spineBottom = h * 0.89;
    for (final item in const [
      (0.008, 0.22),
      (0.014, 0.10),
      (0.020, 0.18),
      (0.026, 0.08),
    ]) {
      canvas.drawLine(
        Offset(w * item.$1, spineTop),
        Offset(w * item.$1, spineBottom),
        Paint()
          ..color = Colors.white.withValues(alpha: item.$2)
          ..strokeWidth = w * 0.0022,
      );
    }
    // 书脊暗侧（最左边一条暗线）
    canvas.drawLine(
      Offset(w * 0.003, spineTop),
      Offset(w * 0.003, spineBottom),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.30)
        ..strokeWidth = w * 0.004,
    );

    // 5. 顶部合页卡扣（两颗）。
    final tabPaint = Paint()
      ..color = const Color(0x99303840)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.0035;
    for (final fx in const [0.185, 0.60]) {
      final rect = Rect.fromLTWH(fx * w, 0.011 * w, 0.086 * w, 0.031 * w);
      final rr = RRect.fromRectAndRadius(rect, Radius.circular(w * 0.004));
      canvas.drawRRect(
        rr,
        grad(
          rect,
          const [Color(0xFFFFFFFF), Color(0xFFD7DDE2), Color(0xFFB3BDC5)],
          const [0, 0.55, 1],
        ),
      );
      canvas.drawRRect(rr, tabPaint);
      // 卡扣中间的缝
      canvas.drawLine(
        Offset(rect.center.dx, rect.top + rect.height * 0.28),
        Offset(rect.center.dx, rect.bottom - rect.height * 0.28),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.65)
          ..strokeWidth = w * 0.0028,
      );
    }

    // 6. 底部细亮边 + 左上角高光。
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.06, h - w * 0.028, w * 0.88, w * 0.008),
        Radius.circular(w * 0.003),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.34),
    );
    // 斜向的塑料反光带（从左上到右下的亮带，强化透明塑料质感）。
    final highlight = Path()
      ..moveTo(w * 0.02, h * 0.02)
      ..lineTo(w * 0.28, h * 0.02)
      ..lineTo(w * 0.10, h * 0.30)
      ..lineTo(w * 0.02, h * 0.30)
      ..close();
    canvas.drawPath(
      highlight,
      grad(
        faceRect,
        [Colors.white.withValues(alpha: 0.24), Colors.white.withValues(alpha: 0.0)],
        const [0, 1],
      ),
    );
    canvas.drawLine(
      Offset(w * 0.012, w * 0.062),
      Offset(w * 0.062, w * 0.012),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.55)
        ..strokeWidth = w * 0.006
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _JewelCasePainter oldDelegate) =>
      oldDelegate.pop != pop;
}

/// 右上角的「唱片架」小图标（Material Icons 里没有完全一致的）。
class _ShelfIcon extends StatelessWidget {
  const _ShelfIcon({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _ShelfIconPainter(color: color)),
    );
  }
}

class _ShelfIconPainter extends CustomPainter {
  const _ShelfIconPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()
      ..color = color
      ..isAntiAlias = true;
    final stroke = w * 0.085;
    // 顶部两条「搁板」。
    final topPaint = Paint()
      ..color = color
      ..isAntiAlias = true
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(w * 0.30, h * 0.13),
      Offset(w * 0.70, h * 0.13),
      topPaint,
    );
    canvas.drawLine(
      Offset(w * 0.22, h * 0.28),
      Offset(w * 0.78, h * 0.28),
      topPaint,
    );
    // 主体框。
    final body = Rect.fromLTRB(w * 0.16, h * 0.42, w * 0.84, h * 0.96);
    final bodyPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas.drawRect(body, bodyPaint);
    // 两侧的唱片格子。
    final cell = w * 0.105;
    for (var row = 0; row < 3; row++) {
      final top = h * (0.51 + row * 0.145);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.235, top, cell, cell),
          Radius.circular(w * 0.02),
        ),
        paint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.66, top, cell, cell),
          Radius.circular(w * 0.02),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ShelfIconPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
