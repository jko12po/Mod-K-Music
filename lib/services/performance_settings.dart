import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'display_refresh_service.dart';

/// 特效档位：在视觉效果与流畅度之间取舍。
///
/// - [balanced] 均衡（默认）：保留模糊景深、辉光，动画锁 60fps
/// - [smooth] 流畅：减少模糊与粒子，优先保证不掉帧
/// - [vivid] 华丽：完整特效（当前设备性能够用时推荐）
enum EffectLevel { smooth, balanced, vivid }

/// 性能设置：全局单例，持久化用户选择。
class PerformanceSettings extends ChangeNotifier {
  PerformanceSettings._();

  static final PerformanceSettings instance = PerformanceSettings._();

  static const _key = 'performance.effectLevel';
  static const _lockFpsKey = 'performance.lock60fps';
  static const _highRefreshKey = 'performance.highRefreshRate120';
  static const _lyricModeKey = 'performance.lyricMode';
  static const _tiltKey = 'performance.lyricTilt';

  EffectLevel _effectLevel = EffectLevel.balanced;
  bool _lock60fps = true; // 默认锁 60fps
  bool _highRefreshRate = false; // 120 帧高刷，默认跟随系统
  /// 歌词视图：0=景深滚动(默认) 1=斜排 2=十四行诗
  int _lyricMode = 0;

  /// 斜排倾角（负值向左）。实测参考：CurrentMusicX≈-2°，椒盐≈-7°。
  double _lyricTilt = -3;

  EffectLevel get effectLevel => _effectLevel;
  bool get lock60fps => _lock60fps;
  bool get highRefreshRate => _highRefreshRate;
  int get lyricMode => _lyricMode;
  bool get slantedLyrics => _lyricMode != 0;
  double get lyricTilt => _lyricTilt;

  bool get blurEnabled => _effectLevel != EffectLevel.smooth;
  bool get glowEnabled => _effectLevel != EffectLevel.smooth;
  bool get particleEnabled => _effectLevel == EffectLevel.vivid;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final levelName = prefs.getString(_key);
    if (levelName != null) {
      _effectLevel = EffectLevel.values.firstWhere(
        (e) => e.name == levelName,
        orElse: () => EffectLevel.balanced,
      );
    }
    _lock60fps = prefs.getBool(_lockFpsKey) ?? true;
    _highRefreshRate = prefs.getBool(_highRefreshKey) ?? false;
    _lyricMode = prefs.getInt(_lyricModeKey) ?? 0;
    _lyricTilt = prefs.getDouble(_tiltKey) ?? -3;
    notifyListeners();
    if (_highRefreshRate) {
      unawaited(DisplayRefreshService.setHighRefreshRate(true));
    }
  }

  Future<void> setEffectLevel(EffectLevel level) async {
    if (_effectLevel == level) return;
    _effectLevel = level;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, level.name);
    notifyListeners();
  }

  Future<void> setLock60fps(bool value) async {
    if (_lock60fps == value) return;
    _lock60fps = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_lockFpsKey, value);
    notifyListeners();
  }

  /// 开启 120 帧高刷时同步解除 60 帧锁；关闭后回到系统默认刷新率。
  Future<void> setHighRefreshRate(bool value) async {
    if (_highRefreshRate == value) return;
    _highRefreshRate = value;
    if (value) _lock60fps = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_highRefreshKey, value);
    if (value) await prefs.setBool(_lockFpsKey, false);
    notifyListeners();
    unawaited(DisplayRefreshService.setHighRefreshRate(value));
  }

  /// 设置斜排倾角（-10 ~ 0）。
  Future<void> setLyricTilt(double value) async {
    final clamped = value.clamp(-10.0, 0.0);
    if (_lyricTilt == clamped) return;
    _lyricTilt = clamped;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_tiltKey, clamped);
    notifyListeners();
  }

  /// 歌词视图模式：0=景深滚动 1=斜排 2=十四行诗
  Future<void> setLyricMode(int mode) async {
    final m = mode.clamp(0, 2);
    if (_lyricMode == m) return;
    _lyricMode = m;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_lyricModeKey, m);
    notifyListeners();
  }

  static String labelOf(EffectLevel level) => switch (level) {
    EffectLevel.smooth => '流畅',
    EffectLevel.balanced => '均衡',
    EffectLevel.vivid => '华丽',
  };
}
