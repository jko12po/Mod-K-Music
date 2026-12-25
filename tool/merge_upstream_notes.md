# 上游融合说明（merge_upstream）

本地仓库是作者上游 [umr-xiaomai/kgka_Music_hl](https://github.com/umr-xiaomai/kgka_Music_hl) 的魔改版，
本地 git 历史与上游无关（无法用 `git merge`），所以用脚本按文件做三方融合。

## 下次怎么融合

```powershell
# 在项目根目录 D:\dev\projects\ka-music 下：
# 1. 确认工作区干净（先 commit 或 stash 自己的改动）
git status

# 2. 预览：只报告上游改了哪些文件、哪些会冲突，不改文件
powershell -ExecutionPolicy Bypass -File tool\merge_upstream.ps1 -DryRun

# 3. 正式融合（默认：基线=upstream_sync.json 里的 baseRef，目标=上游 master）
powershell -ExecutionPolicy Bypass -File tool\merge_upstream.ps1

# 也可以指定版本 tag
powershell -ExecutionPolicy Bypass -File tool\merge_upstream.ps1 -TargetRef v3.5.0
```

脚本做的事：
1. 读 `tool/upstream_sync.json` 的 `baseRef`（上次已融合到的上游提交）；
2. 从 codeload 下载 `baseRef` 和 `TargetRef`（默认 `master`）的 zip 到 `%TEMP%\opencode\upstream_merge\` 并解压（有缓存不重复下）；
3. 计算上游改动文件，逐文件处理：
   - 新增且本地没有 → 直接采用上游；
   - 本地 == 基线（本地没改过）→ 上游版本直接覆盖 / 上游删除则删除；
   - 本地 == 上游 → 跳过；
   - 两边都改过 → `git merge-file` 三方合并，冲突标记写进本地文件；
   - `lib/controllers/player_controller.dart` → 不自动覆盖，合并草稿写到 `%TEMP%\opencode\upstream_merge\manual\`，需要按下面「本地特性清单」手工重贴；
4. 无冲突时跑 `dart analyze lib test` + `flutter test --no-pub`（加 `-NoVerify` 可跳过）；
5. 通过后自动把 `upstream_sync.json` 的 `baseRef` 更新为本次目标提交 sha，下次直接再跑脚本即可；
6. 运行前自动给当前 HEAD 打 `backup-pre-merge-<时间>` 标签。

注意：`flutter test` 一定要加 `--no-pub`（这台机器上 Flutter 自动 pub get 会卡住）；依赖没变时不需要联网。

## 本地魔改特性清单（融合时别丢）

主要风险在 `lib/controllers/player_controller.dart`：它是本地大改过的文件，上游重写这段时代码结构会变，
脚本不会自动覆盖它。若上游改了它，做法是：**以新的上游 master 版本为基，把下面这些本地特性重新贴回去**，
可参考本次合并提交 `ee85dfd` 和快照标签 `backup-20261216`。

`player_controller.dart` 里的本地特性：
1. **与其他 App 同时播放默认开启**
   - 常量 `_allowPlayWithOthersKey = 'playback.allow_with_others'`；
   - 字段 `bool allowPlayWithOthers = false;`、`audioInterruptionEnabled` 字段默认 `false`；
   - `_audioSessionConfiguration` 最前面加 `if (allowPlayWithOthers) return ... gainTransientMayDuck / androidWillPauseWhenDucked: false`；
   - `setAllowPlayWithOthers(bool)` 方法（更新 prefs 并 `_reconfigureAudioSession()`）；
   - 加载设置处：`audioInterruptionEnabled = prefs.getBool(...) ?? false;`、`allowPlayWithOthers = prefs.getBool(_allowPlayWithOthersKey) ?? true;`。
2. **下一首播放地址预取**（切歌更快）
   - 字段 `_prefetchedUrls` / `_prefetchingHash` 和方法 `_prefetchNextSongUrl()`；
   - `playSong` 解析非本地歌曲地址时先查 `_prefetchedUrls.remove(song.hash)` 命中则跳过网络；
   - `_schedulePlayCache` 之后调用 `_prefetchNextSongUrl()`；
   - 方法内跳过 `next.hash == currentSong?.hash`（单曲循环不预取，避免与切音质重复解析）。
3. **歌词缓存版本号**：`static const _lyricsCacheVersion = 3;`，`cacheKey = 'cache_lyric_v${_lyricsCacheVersion}_${song.hash}'`。
4. **恢复上次播放去重**（修「点继续听一直闪」）：`_restoringSongHash` / `_restoreFuture`，
   `prepareRestoredSong` 对同一首歌复用在途 Future，实际逻辑在 `_prepareRestoredSongImpl`；补起播时调用 `_startPlayback(expectedIntent: intent)`。
5. **桌面歌词封面**：`_syncDesktopLyricsVisibility` 里 `_desktopLyrics.show(... coverUrl: CoverService.sized(song.coverUrl, 120))`
   （依赖本地版 `lib/services/desktop_lyrics_service.dart` 的 `coverUrl` 参数）。

对应测试适配：
- `test/audio_interruption_test.dart` 的 `setUp` 里用
  `SharedPreferences.setMockInitialValues({'settings.audio_interruption_enabled': true});`
  因为本地默认关闭「打断暂停」，而上游这组用例假定默认开启（上游默认值）。上游以后改这个测试时要保留这处初始化值。

其余本地专属文件上游根本没有，不会冲突：
`lib/assets/signature/*`、`handwriting_signature.dart`、`sonnet_lyric_view.dart`、`slanted_lyric_view.dart`、
`vertical_lyric_view.dart`、`card_stack_3d.dart`、`splash_page.dart`、`liquid_glass_ui.dart`、
`listen_together_*`、`room_*`、`share_service.dart`、`playback_settings_page.dart` 等。

## 合并记录

- **2026-12-16**：上游基线 `v3.4.0`（`2cfb596`）→ `master`（`42132ff`，2026-12-10）。
  上游改动 34 个文件：新增 `playback_guard.dart` / `audio_route_monitor.dart`（PR #190 播放闸门、断连/路由修复）、
  `search_ui_settings.dart`、`artist_albums_page.dart`、`artist_album_card.dart` 及 7 个测试；
  修改播放/音频处理、网易云解析与下载、歌手页、搜索页、设置页、Windows 图标等。
  `player_controller.dart` 以 master 为基重新贴回上述 5 项本地特性；测试 294 项全部通过；APK 26.6MB 已安装到手机。

- **2026-12-25**：上游基线 `42132ff` → `v4.0.0`（`a4ab76be4edc5c7424e282fbb10a1e6c41af8e86`）。
  合并 v4.0.0 全部更新（105 个上游改动文件 + 新增页面/服务），并重贴本地特性：
  `player_page.dart` 以 v4.0.0 为底（BakedCoverImage 背景、新播放器布局与样式、队列页保留）并重贴本地歌词副行分类、
  Slanted/Sonnet/Vertical 歌词视图、性能特效开关（blur/glow）、kugou 收藏、一起听入口、静态单行歌词；
  `playlist_detail_page.dart` 保留本地卡片模式/分享/定位/平滑加载；`home_page.dart` 保留首屏预取与收藏；
  `app_shell.dart` 保留本地玻璃 Dock；`player_controller.dart` 保留本地 5 项特性；
  恢复上游 `player_queue_view.dart`、`playlist_export.dart`、`scroll_to_list_row.dart`；补齐 `MusicApi.playlistSongsForExport`。
  续作复审补齐：恢复上游 v4.0 收藏状态加固（`AuthController` 以 v4.0.0 为底 + 保留本地 `createPlaylistWithSongs`）、
  `Song.matchesPlaybackTrack` 与歌单定位/首屏加载去重/失败重试逻辑；车机面板恢复上游 `PlayerQueueView`；
  `PlaybackSettingsPage` 去掉 v4.0 已合并/强制的旧开关并改用「启动时」三选一；歌词模糊/辉光图层加行级边界。
  恢复上游 `favorite_feedback_test.dart`、`playlist_export_test.dart`、`player_queue_locate_test.dart` 三个测试文件。
  `dart analyze lib test` 0 issues，`flutter test --no-pub` 360 项全部通过。

> 注意：上游仓库启用了 Git LFS，从 codeload 下载的 zip 中部分 `.png` 是 128 字节的 LFS 指针文本，不能直接进 Android `res`。
> v4.0.0 新增的 4 个 `android/app/src/main/res/drawable/audio_service_*.png` 已通过
> `https://media.githubusercontent.com/media/umr-xiaomai/kgka_Music_hl/v4.0.0/<path>` 下载真实 PNG 并按指针 sha256 校验后提交。
