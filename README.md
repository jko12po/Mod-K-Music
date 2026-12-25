# 魔改版 K Music

KA Music 的魔改版，由 **祈** 独立维护。基于原作者 **小埋-XiaoMai** 及其他 GitHub 开发者的上游版本修改而来，致敬原作者。

- 安卓安装包：[Releases](https://github.com/jko12po/Mod-K-Music/releases)
- 更新日志：[update.md](update.md)（仅记录本魔改版自己的更新）
- iOS 工程：`ios/` 目录（macOS + Xcode 可构建，见下方说明）

## 与上游的差异（本魔改版特性）

- **关于页**：顶部显示「开发者：祈」；只保留应用名称、版本号、检查更新、致敬原作者；不再展示服务地址和上游链接。
- **独立更新**：在「检查更新」中登录你自己的 GitHub 账号并选择本仓库，即可从本仓库的 Releases 检测新版本并一键下载安装（安卓）。
- **首页封面扇形**：居中 5 张圆角封面扇形堆叠，连续滚动切换，滑出外侧逐渐缩小淡出。
- **喜欢歌单 3D 唱片架**：透明 CD 盒唱片架，带书脊、银边、倒角、投影与景深模糊；当前唱片从架中弹出；仅保留「自动随机切换」。
- **歌词**：随播放进度同步滚动，切到歌词页立即定位当前句；默认原文，点「译」显示翻译。
- **性能**：新增「120 帧高刷」开关（设置 → 外观 → 性能与特效）。
- **下载**：下载前确认弹窗（显示数量与歌曲清单）；支持暂停 / 继续（断点续传）、全部暂停 / 全部继续。

## 安卓

直接下载 Releases 中的 `KA-Music-vX.Y.Z.apk` 安装即可（覆盖安装保留数据）。

自行构建：

```bash
flutter pub get
flutter build apk --release
```

## iOS

iOS 工程位于 `ios/`，已包含 `kgka` URL Scheme 与 ATS 配置。iOS 版需要在 macOS + Xcode 环境构建与签名（Windows 无法产出 IPA）：

```bash
flutter pub get
flutter build ipa --release   # 需要 Xcode 与 Apple 开发者签名
```

仓库的 GitHub Actions（`Build unsigned iOS IPA`）会在 macOS runner 上自动构建**未签名** IPA：

- 每次发布 Release 时自动构建，并把 `Mod-K-Music-iOS-unsigned.ipa` 上传到该 Release 的 Assets；
- 也可以在 Actions 页面手动触发，从运行记录里下载 artifact。

未签名 IPA 需用 Sideloadly / AltStore 等工具以你自己的 Apple ID 重签名后安装（免费 Apple ID 签名有效期 7 天）。

## 原作者

上游项目：<https://github.com/umr-xiaomai/kgka_Music_hl>

原作者：**小埋-XiaoMai，其他Github开发者**。本仓库的魔改内容与原作者无关，原作者更新不会自动进入本魔改版。
