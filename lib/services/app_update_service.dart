import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_config.dart';
import '../models/app_version.dart';
import 'music_api.dart';

/// 更新结果（双通道独立检测，互不覆盖、互不阻塞）。
class AppUpdateCheckResult {
  const AppUpdateCheckResult({
    this.original,
    this.qi,
    this.originalError,
    this.qiError,
    this.qiConfigured = true,
  });

  /// 原作者通道的新版本（已是最新时为 null）。
  final AppVersionInfo? original;

  /// 新开发者「祈」通道的新版本（已是最新时为 null）。
  final AppVersionInfo? qi;

  final Object? originalError;
  final Object? qiError;

  /// 「祈」通道是否已配置独立更新源。
  final bool qiConfigured;

  bool get hasUpdate => original != null || qi != null;

  /// 界面只展示「祈」的更新；原作者更新入口已隐藏。
  List<AppVersionInfo> get updates => [?qi];
}

class AppUpdateService {
  AppUpdateService(this._api);

  final MusicApi _api;

  static const _updateChannel = MethodChannel('kgka_music_hl/update');

  /// 当前运行平台对应的更新平台（安卓 / iOS）。
  static AppUpdatePlatform get currentPlatform {
    if (kIsWeb) return AppUpdatePlatform.android;
    return defaultTargetPlatform == TargetPlatform.iOS
        ? AppUpdatePlatform.ios
        : AppUpdatePlatform.android;
  }

  static bool get isSupportedPlatform {
    return !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
  }

  /// 兼容旧调用：只检测原作者通道。
  Future<AppVersionInfo?> checkForUpdate() async {
    if (!isSupportedPlatform) return null;
    final latest = await _api.latestAppVersion(currentPlatform);
    return latest.isNewerThanCurrent ? latest : null;
  }

  /// 检测「祈」的独立更新（直接从 GitHub Releases 获取，无需登录）。
  Future<AppUpdateCheckResult> checkAllUpdates({
    bool includeOriginal = false,
  }) async {
    if (!isSupportedPlatform) {
      return const AppUpdateCheckResult(qiConfigured: false);
    }

    final qiUrl = AppConfig.effectiveQiUpdateUrl.trim();
    final results = await Future.wait<Object?>([
      if (includeOriginal)
        checkForUpdate().then<Object?>((v) => v).catchError((Object e) => e),
      if (qiUrl.isNotEmpty)
        _checkQiUpdate(qiUrl).then<Object?>((v) => v).catchError((Object e) => e),
    ]);

    final original = includeOriginal ? results.firstOrNull : null;
    final qi = results.length > (includeOriginal ? 1 : 0)
        ? results[includeOriginal ? 1 : 0]
        : null;
    return AppUpdateCheckResult(
      original: original is AppVersionInfo ? original : null,
      originalError: original is AppVersionInfo ? null : original,
      qi: qi is AppVersionInfo ? qi : null,
      qiError: qi is AppVersionInfo ? null : qi,
      qiConfigured: qiUrl.isNotEmpty,
    );
  }

  /// 单独检测「祈」更新。
  Future<AppVersionInfo?> checkQiUpdate() async {
    final result = await checkAllUpdates();
    if (result.qiError != null) throw result.qiError!;
    return result.qi;
  }

  Future<AppVersionInfo?> _checkQiUpdate(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      throw StateError('「祈」更新源地址无效');
    }
    final raw = await _api.client.getRaw(uri);
    final json = _asMap(raw);
    if (json.isEmpty) {
      throw StateError('「祈」更新源返回为空');
    }
    final version = AppVersionInfo.fromQiReleaseJson(
      json,
      platform: currentPlatform,
    );
    if (!version.hasDownloadUrl) {
      throw StateError('「祈」更新源未提供安装包下载地址');
    }
    return version.isNewerThanCurrent ? version : null;
  }

  /// 一键更新：
  /// - 安卓：走原生 DownloadManager 下载 APK 并拉起系统安装器；
  /// - iOS：打开浏览器下载 IPA（iOS 需侧载工具重签名安装，系统不允许直接装）。
  Future<void> downloadAndInstall(AppVersionInfo version) async {
    if (!version.hasDownloadUrl) {
      throw StateError('更新包下载地址为空');
    }

    final uri = Uri.tryParse(version.downloadUrl);
    if (uri == null) {
      throw StateError('更新包下载地址无效');
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      final fileName = 'ka_music_${version.channel.name}_${version.versionCode}.apk';
      try {
        await _updateChannel.invokeMethod<void>('downloadAndInstallApk', {
          'url': version.downloadUrl,
          'fileName': fileName,
        });
        return;
      } on PlatformException catch (error) {
        debugPrint('[KA Music][update] native install failed: ${error.code} ${error.message}');
      } catch (error) {
        debugPrint('[KA Music][update] native install failed: $error');
      }
    }

    // iOS 或原生通道不可用时：打开浏览器到安装包下载地址。
    final success = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!success) {
      throw StateError('无法在浏览器中打开下载链接');
    }
  }
}

Map<String, dynamic> _asMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((k, v) => MapEntry(k.toString(), v));
  }
  return const {};
}
