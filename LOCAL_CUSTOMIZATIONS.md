# 本地魔改版约定（合并上游时请保留）

本仓库在 upstream（原作者）基础上由**新开发者「祈」**维护。合并上游更新时，请保留以下本地化约定，避免被上游覆盖：

## 作者归属（设置 → 关于）
- 顶部展示 **「开发者：祈」**（不提供任何登录入口）。
- 仅保留 **「致敬原作者：小埋-XiaoMai，其他Github开发者」** 署名，不展示原作者更新入口、原作者仓库链接或服务地址。
- 「关于」页应用信息只保留：应用名称、版本号、检查更新、致敬原作者。

## 「祈」独立更新（GitHub Releases，无需登录）
- 入口：「设置 → 关于 → 检查更新」或首页新版本提示条。
- 更新源：`AppConfig.qiUpdateManifestUrl` 默认 `https://api.github.com/repos/jko12po/Mod-K-Music/releases/latest`（公开仓库，无需登录；不要加回 GitHub 登录界面）。
- 检测：解析 tag/body/首个 `.apk` 资源；`versionCode` 可写在 body 中（`versionCode: 412`），否则由版本号推导（4.1.2 → 412）。
- 安装：Android 走原生 `kgka_music_hl/update` `downloadAndInstallApk` 一键下载安装，失败回退浏览器。
- 原作者更新检测已从界面隐藏；`update.md` 只写「祈」魔改版自己的更新日志。

## 120 帧高刷
- 「设置 → 性能与特效 → 120 帧高刷」（`PerformanceSettings.highRefreshRate`），通过 `kgka_music_hl/display` 切换系统最高刷新率显示模式，关闭时恢复系统默认，不影响其他功能。

## 本地 UI 特性
- 首页「每日推荐」居中 5 张扇形封面堆叠 + 连续滑动淡出切换（`lib/ui/pages/home_page.dart` `_HomeCoverStack`）。
- 「我喜欢」歌单卡片模式 = 沉浸式 3D 唱片架（`lib/ui/widgets/record_rack.dart`），当前唱片带回弹从架中弹出，设置仅保留「自动随机切换」。
- 歌词随进度同步滚动、切到歌词页立即定位、默认原文点「译」显示译文（`lib/ui/pages/player_page.dart`）。
- 下载支持暂停/继续：`DownloadStatus.paused`，暂停保留 `.part` 与进度并持久化，「已下载」页可继续（断点续传）或取消。

## iOS
- 保留上游 `ios/` 工程，已补充 `kgka` URL Scheme 与 ATS 配置；登录与播放逻辑为纯 Dart，可复用。
- iOS 构建与签名需在 macOS + Xcode 环境完成，Windows 本机无法产出 IPA。
