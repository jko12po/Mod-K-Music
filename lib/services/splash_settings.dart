import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 开屏设置：自定义壁纸 + 自定义签名，持久化到 SharedPreferences。
class SplashSettings extends ChangeNotifier {
  SplashSettings._();

  static final SplashSettings instance = SplashSettings._();

  static const _wallpaperKey = 'splash.wallpaperPath';
  static const _signatureKey = 'splash.signature';
  static const _enabledKey = 'splash.enabled';

  String? _wallpaperPath;
  String _signature = '两个人，同一个节拍';
  bool _enabled = true;

  String? get wallpaperPath => _wallpaperPath;
  String get signature => _signature;
  bool get enabled => _enabled;

  bool get hasWallpaper =>
      _wallpaperPath != null && File(_wallpaperPath!).existsSync();

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _wallpaperPath = prefs.getString(_wallpaperKey);
    _signature = prefs.getString(_signatureKey) ?? _signature;
    _enabled = prefs.getBool(_enabledKey) ?? true;
    notifyListeners();
  }

  Future<void> setWallpaper(String? path) async {
    _wallpaperPath = path;
    final prefs = await SharedPreferences.getInstance();
    if (path == null) {
      await prefs.remove(_wallpaperKey);
    } else {
      await prefs.setString(_wallpaperKey, path);
    }
    notifyListeners();
  }

  Future<void> setSignature(String text) async {
    final trimmed = text.trim();
    if (trimmed == _signature) return;
    _signature = trimmed.isEmpty ? '两个人，同一个节拍' : trimmed;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_signatureKey, _signature);
    notifyListeners();
  }

  Future<void> setEnabled(bool value) async {
    if (_enabled == value) return;
    _enabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, value);
    notifyListeners();
  }

  /// 从相册选一张图作为开屏壁纸，复制到应用文档目录避免被系统清理。
  Future<bool> pickAndSetWallpaper() async {
    try {
      final picker = ImagePicker();
      final xFile = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
      );
      if (xFile == null) return false;
      final source = File(xFile.path);
      if (!await source.exists()) return false;
      final docsDir = await getApplicationDocumentsDirectory();
      final ext = xFile.path.contains('.')
          ? xFile.path.substring(xFile.path.lastIndexOf('.'))
          : '.jpg';
      // 时间戳命名：避免复选同一张图时 FileImage 命中旧缓存不刷新
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final permanentPath = '${docsDir.path}/splash_wallpaper_$stamp$ext';
      await source.copy(permanentPath);
      final previousPath = _wallpaperPath;
      if (previousPath != null && previousPath != permanentPath) {
        try {
          final old = File(previousPath);
          if (await old.exists()) await old.delete();
        } catch (_) {}
      }
      await setWallpaper(permanentPath);
      return true;
    } catch (error) {
      debugPrint('[KA Music][splash] 选择壁纸失败: $error');
      return false;
    }
  }
}
