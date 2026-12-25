import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 高刷新率显示控制：通过原生层切换系统显示模式，让 Flutter 动画跟随 120Hz 刷新。
class DisplayRefreshService {
  const DisplayRefreshService._();

  static const MethodChannel _channel = MethodChannel('kgka_music_hl/display');

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<double> getMaxRefreshRate() async {
    if (!isSupported) return 60;
    try {
      final value = await _channel.invokeMethod<double>('getMaxRefreshRate');
      return value ?? 60;
    } catch (_) {
      return 60;
    }
  }

  static Future<bool> setHighRefreshRate(bool enabled) async {
    if (!isSupported) return false;
    try {
      final ok = await _channel.invokeMethod<bool>(
        'setHighRefreshRate',
        {'enabled': enabled},
      );
      return ok ?? false;
    } catch (error) {
      debugPrint('[KA Music][display] setHighRefreshRate failed: $error');
      return false;
    }
  }
}
