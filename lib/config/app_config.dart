import 'package:shared_preferences/shared_preferences.dart';

class AppConfig {
  const AppConfig._();

  static const appName = 'KA Music';
  static const appVersion = '4.1.0';
  static const appVersionCode = '410';

  static const _defaultApiBaseUrl = 'https://music.api.hoilai.cn';
  static const _customBaseUrlKey = 'settings.custom_api_base_url';

  /// 新开发者「祈」的独立更新源（JSON 清单或 GitHub Releases latest API）。
  /// 可在构建时通过 `--dart-define=KA_MUSIC_QI_UPDATE_URL=...` 指定，
  /// 也可在「关于」页面随时修改，互不干扰原作者更新通道。
  static const qiUpdateManifestUrl = String.fromEnvironment(
    'KA_MUSIC_QI_UPDATE_URL',
    defaultValue: 'https://api.github.com/repos/jko12po/Mod-K-Music/releases/latest',
  );
  static const _qiUpdateUrlKey = 'settings.qi_update_url';

  static const apiBaseUrl = String.fromEnvironment(
    'KA_MUSIC_API_BASE_URL',
    defaultValue: _defaultApiBaseUrl,
  );

  static const debugLyrics = bool.fromEnvironment(
    'KA_MUSIC_DEBUG_LYRICS',
    defaultValue: true,
  );

  /// 数据缓存目录名 / 下载目录名 / 播放缓存目录名
  static const cacheDirName = 'ka_music_cache';
  static const downloadDirName = 'KA Music';
  static const playCacheDirName = 'ka_music_play_cache';

  /// 鏁版嵁缂撳瓨 TTL锛堝垎绾э級
  static const homeCacheTtl = Duration(minutes: 30); // 棣栭〉鎺ㄨ崘
  static const playlistDetailTtl = Duration(hours: 24); // 姝屽崟/涓撹緫璇︽儏
  static const userProfileTtl = Duration(hours: 24); // 鐢ㄦ埛淇℃伅+姝屽崟鍒楄〃

  /// 鎾斁缂撳瓨澶у皬涓婇檺锛堣秴杩囧垯鎸?LRU 娓呯悊锛夛紝涓嬭浇涓嶈涓婇檺锛堢敤鎴蜂富鍔ㄧ鐞嗭級
  static const playCacheMaxBytes = 300 * 1024 * 1024; // 300MB

  /// 下载并发数
  static const maxConcurrentDownloads = 3;

  /// User-configured API base URL override. When non-null, takes precedence
  /// over the compile-time `apiBaseUrl`.
  static String? _customBaseUrl;
  static String? _qiUpdateUrl;

  /// The effective API base URL (custom if set, otherwise the default).
  static String get effectiveBaseUrl => _customBaseUrl ?? apiBaseUrl;

  /// Whether the user has set a custom API base URL.
  static bool get hasCustomBaseUrl => _customBaseUrl != null;

  /// The custom API base URL, or null if using the default.
  static String? get customBaseUrl => _customBaseUrl;

  /// The default (built-in) API base URL.
  static String get defaultApiBaseUrl => apiBaseUrl;

  /// 「祈」更新通道当前生效的地址（用户设置优先，其次构建期常量）。
  static String get effectiveQiUpdateUrl =>
      _qiUpdateUrl ?? qiUpdateManifestUrl;

  static bool get hasCustomQiUpdateUrl =>
      _qiUpdateUrl != null && _qiUpdateUrl!.trim().isNotEmpty;

  static Future<void> loadQiUpdateUrl() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_qiUpdateUrlKey);
    if (stored != null && stored.trim().isNotEmpty) {
      _qiUpdateUrl = stored.trim();
    }
  }

  static Future<void> saveQiUpdateUrl(String? url) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = url?.trim();
    if (trimmed == null || trimmed.isEmpty || trimmed == qiUpdateManifestUrl) {
      _qiUpdateUrl = null;
      await prefs.remove(_qiUpdateUrlKey);
    } else {
      _qiUpdateUrl = trimmed;
      await prefs.setString(_qiUpdateUrlKey, trimmed);
    }
  }

  /// Load the custom API base URL from persistent storage.
  static Future<void> loadCustomBaseUrl() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_customBaseUrlKey);
    if (stored != null && stored.trim().isNotEmpty) {
      _customBaseUrl = stored.trim();
    }
  }

  /// Save a custom API base URL. Pass `null` or empty to reset to default.
  static Future<void> saveCustomBaseUrl(String? url) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = url?.trim();
    if (trimmed == null || trimmed.isEmpty || trimmed == apiBaseUrl) {
      _customBaseUrl = null;
      await prefs.remove(_customBaseUrlKey);
    } else {
      _customBaseUrl = trimmed;
      await prefs.setString(_customBaseUrlKey, trimmed);
    }
  }

  static Uri apiUri(String path, [Map<String, Object?> query = const {}]) {
    final base = Uri.parse(effectiveBaseUrl);
    final cleanPath = path.startsWith('/') ? path.substring(1) : path;
    final normalizedBasePath = base.path.endsWith('/')
        ? base.path
        : '${base.path}/';

    return base.replace(
      path: '$normalizedBasePath$cleanPath',
      queryParameters: {
        for (final entry in query.entries)
          if (entry.value != null && entry.value.toString().isNotEmpty)
            entry.key: entry.value.toString(),
      },
    );
  }
}
