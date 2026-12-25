import '../config/app_config.dart';
import 'music_models.dart';

enum AppUpdatePlatform {
  android('android'),
  ios('ios'),
  hm('hm');

  const AppUpdatePlatform(this.apiValue);

  final String apiValue;
}

/// 两个互相独立的更新通道：
/// - [original]：原作者（小埋-XiaoMai 等上游开发者）的正式更新；
/// - [qi]：新开发者「祈」的魔改版更新，检测与下载都不经过原作者通道。
enum AppUpdateChannel {
  original(label: '原作者', developer: '小埋-XiaoMai，其他Github开发者'),
  qi(label: '祈', developer: '祈');

  const AppUpdateChannel({required this.label, required this.developer});

  final String label;
  final String developer;

  String get updateTitle => '$label更新';
}

class AppVersionInfo {
  const AppVersionInfo({
    required this.platform,
    required this.versionName,
    required this.versionCode,
    required this.updateContent,
    required this.downloadUrl,
    required this.forceUpdate,
    this.channel = AppUpdateChannel.original,
    this.releaseDate,
  });

  final String platform;
  final String versionName;
  final int versionCode;
  final String updateContent;
  final String downloadUrl;
  final bool forceUpdate;
  final AppUpdateChannel channel;
  final DateTime? releaseDate;

  bool get hasDownloadUrl => downloadUrl.trim().isNotEmpty;

  bool get isNewerThanCurrent {
    final currentCode = normalizedVersionCode(AppConfig.appVersionCode);
    return versionCode > currentCode;
  }

  factory AppVersionInfo.fromJson(Map<String, dynamic> json) {
    return AppVersionInfo(
      platform: asString(json['platform']) ?? '',
      versionName: asString(json['versionName']) ?? '',
      versionCode: normalizedVersionCode(json['versionCode']),
      updateContent: asString(json['updateContent']) ?? '',
      downloadUrl: asString(json['downloadUrl']) ?? '',
      forceUpdate: _asBool(json['forceUpdate']),
      channel: json['channel'] == 'qi'
          ? AppUpdateChannel.qi
          : AppUpdateChannel.original,
      releaseDate: DateTime.tryParse(asString(json['releaseDate']) ?? ''),
    );
  }

  /// GitHub Releases latest API / 自定义清单解析（「祈」通道）。
  ///
  /// [platform] 决定从发布资源里挑哪个安装包：安卓取 `.apk`，iOS 取 `.ipa`。
  factory AppVersionInfo.fromQiReleaseJson(
    Map<String, dynamic> json, {
    AppUpdatePlatform platform = AppUpdatePlatform.android,
  }) {
    final isGitHubRelease = json.containsKey('tag_name');
    final tag = asString(json['tag_name']) ?? '';
    final versionName =
        (isGitHubRelease ? tag.replaceFirst(RegExp(r'^v'), '') : null) ??
        asString(json['versionName']) ??
        tag;
    final body = asString(json['body']) ?? asString(json['updateContent']) ?? '';
    String downloadUrl = asString(json['downloadUrl']) ?? '';
    if (downloadUrl.isEmpty && isGitHubRelease) {
      final assets = json['assets'];
      final assetExtension =
          platform == AppUpdatePlatform.ios ? '.ipa' : '.apk';
      if (assets is List) {
        for (final asset in assets) {
          final name = asString(asMap(asset)['name'])?.toLowerCase() ?? '';
          if (name.endsWith(assetExtension)) {
            downloadUrl =
                asString(asMap(asset)['browser_download_url']) ?? '';
            if (downloadUrl.isNotEmpty) break;
          }
        }
      }
    }
    // 允许在更新说明里写 `versionCode: 401` 指定整数版本码；
    // 否则从版本号数字推导（4.0.1 -> 401）。
    var versionCode = normalizedVersionCode(json['versionCode']);
    if (versionCode == 0) {
      final match = RegExp(r'versionCode\s*[:：]\s*(\d+)').firstMatch(body);
      if (match != null) {
        versionCode = normalizedVersionCode(match.group(1));
      }
    }
    if (versionCode == 0) {
      final parts = versionName.split(RegExp(r'[.\-+]'));
      if (parts.length >= 2) {
        final major = int.tryParse(parts[0]) ?? 0;
        final minor = int.tryParse(parts[1]) ?? 0;
        final patch = parts.length >= 3 ? (int.tryParse(parts[2]) ?? 0) : 0;
        versionCode = major * 100 + minor * 10 + patch;
      } else {
        versionCode = normalizedVersionCode(versionName);
      }
    }
    return AppVersionInfo(
      platform: platform.apiValue,
      versionName: versionName,
      versionCode: versionCode,
      updateContent: body,
      downloadUrl: downloadUrl,
      forceUpdate: _asBool(json['forceUpdate']),
      channel: AppUpdateChannel.qi,
      releaseDate: DateTime.tryParse(
        asString(json['published_at']) ?? asString(json['releaseDate']) ?? '',
      ),
    );
  }
}

int normalizedVersionCode(Object? value) {
  if (value == null) {
    return 0;
  }
  if (value is int) {
    return value < 0 ? 0 : value;
  }

  final digits = value.toString().replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) {
    return 0;
  }
  return int.tryParse(digits) ?? 0;
}

bool _asBool(Object? value) {
  if (value is bool) {
    return value;
  }
  if (value is num) {
    return value == 1;
  }

  final text = value?.toString().trim().toLowerCase();
  return text == 'true' || text == '1';
}
