import 'package:flutter/material.dart';

import '../../controllers/player_controller.dart';
import '../design_tokens.dart';
import 'desktop_lyrics_settings_page.dart';

/// 更多播放设置：从主设置页拆出的二级页面，保持主页简洁。
class PlaybackSettingsPage extends StatelessWidget {
  const PlaybackSettingsPage({super.key, required this.player});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('更多播放设置')),
      body: AnimatedBuilder(
        animation: player,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            _Section(title: '桌面悬浮歌词'),
            _Card(children: [
              _Switch(
                icon: Icons.lyrics_rounded,
                title: '开启桌面悬浮歌词',
                subtitle: '系统悬浮窗实时显示歌词（需授权）',
                value: player.desktopLyricsEnabled,
                onChanged: player.setDesktopLyricsEnabled,
              ),
              const Divider(height: 1),
              _Card(children: [
                ListTile(
                  leading: Icon(Icons.tune_rounded),
                  title: const Text('歌词显示设置'),
                  subtitle: const Text('高度、字号、翻译、锁定'),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => DesktopLyricsSettingsPage(player: player),
                    ),
                  ),
                ),
              ]),
            ]),
            const SizedBox(height: 20),
            _Section(title: '启动与连接'),
            _Card(children: [
              ListTile(
                leading: const Icon(Icons.power_settings_new_rounded),
                title: const Text('启动时'),
                subtitle: Text(_startupBehaviorLabel()),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _selectStartupBehavior(context),
              ),
              const Divider(height: 1),
              _Switch(
                icon: Icons.bluetooth_rounded,
                title: '连接新音频设备自动播放',
                subtitle: '连接蓝牙或耳机时自动恢复播放',
                value: player.autoPlayOnDeviceConnected,
                onChanged: player.setAutoPlayOnDeviceConnected,
              ),
            ]),
            const SizedBox(height: 20),
            // 与其它 App 同时播放（= 关闭打断）。
            // 之前这个开关只存在于 AudioInterruptionSettingsPage，但那个页面
            // 在设置精简时丢了入口，用户完全找不到，这里补回来。
            _Section(title: '与其他应用同时播放'),
            _Card(children: [
              _Switch(
                icon: Icons.play_circle_outline_rounded,
                title: '允许与其他应用同时播放',
                subtitle: '开启后，刷短视频/打游戏时音乐不会被打断',
                value: !player.audioInterruptionEnabled,
                onChanged: (value) =>
                    player.setAudioInterruptionEnabled(!value),
              ),
              const Divider(height: 1),
              _Switch(
                icon: Icons.replay_rounded,
                title: '被打断后自动恢复',
                subtitle: '来电或其它 App 播放结束后，自动继续播放',
                value: player.autoResumeAfterInterruption,
                onChanged: player.setAutoResumeAfterInterruption,
              ),
            ]),
            const SizedBox(height: 20),
            _Section(title: '车载与音量'),
            _Card(children: [
              _Switch(
                icon: Icons.directions_car_rounded,
                title: '车载蓝牙歌词',
                subtitle: '通过蓝牙媒体标题同步实时歌词',
                value: player.bluetoothLyricsEnabled,
                onChanged: player.setBluetoothLyricsEnabled,
              ),
              const Divider(height: 1),
              _Switch(
                icon: Icons.subtitles_rounded,
                title: '蓝牙歌词显示歌名',
                subtitle: '用当前歌词替换媒体标题显示',
                value: player.bluetoothLyricsTitleSyncEnabled,
                onChanged: player.setBluetoothLyricsTitleSyncEnabled,
              ),
              const Divider(height: 1),
              _Switch(
                icon: Icons.volume_up_rounded,
                title: '音量均衡',
                subtitle: '降低各首歌曲音量差异',
                value: player.volumeNormalizationEnabled,
                onChanged: player.setVolumeNormalizationEnabled,
              ),
            ]),
            const SizedBox(height: 20),
            _Section(title: '歌词与显示'),
            _Card(children: [
              _Switch(
                icon: Icons.screen_lock_rotation_rounded,
                title: '播放页保持屏幕常亮',
                subtitle: '关闭后跟随系统自动休眠',
                value: player.keepScreenOnEnabled,
                onChanged: player.setKeepScreenOnEnabled,
              ),
              const Divider(height: 1),
              _Switch(
                icon: Icons.sports_esports_rounded,
                title: '播放页音乐游戏',
                subtitle: '播放页右下角显示节奏小游戏入口',
                value: player.playerGameEnabled,
                onChanged: player.setPlayerGameEnabled,
              ),
            ]),
            const SizedBox(height: 20),
            _Section(title: '统计'),
            _Card(children: [
              _Switch(
                icon: Icons.timer_rounded,
                title: '增加听歌时长',
                subtitle: '每播放 30 分钟自动同步一次',
                value: player.addListeningTimeEnabled,
                onChanged: player.setAddListeningTimeEnabled,
              ),
            ]),
          ],
        ),
      ),
    );
  }

  String _startupBehaviorLabel() {
    if (player.resumeLastPlaylistOnStartupEnabled) return '恢复上次播放列表';
    if (player.autoPlayOnStartupEnabled) return '播放推荐歌单';
    return '不自动播放';
  }

  /// 与设置主页的「启动时」三选一保持一致，避免这里保留两套已合并的旧开关。
  Future<void> _selectStartupBehavior(BuildContext context) async {
    final current = player.resumeLastPlaylistOnStartupEnabled
        ? 1
        : player.autoPlayOnStartupEnabled
        ? 2
        : 0;
    final options = [
      (0, '不自动播放', '打开应用后停留在首页，由你手动选择播放'),
      (1, '恢复上次播放列表', '自动加载并播放上一次播放的列表'),
      (2, '播放推荐歌单', '自动加载并播放推荐歌单'),
    ];
    final selected = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) {
        final colorScheme = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '启动时',
                  style: Theme.of(
                    sheetContext,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 8),
                for (final item in options) ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      item.$1 == current
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: item.$1 == current
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                    ),
                    title: Text(item.$2),
                    subtitle: Text(item.$3),
                    onTap: () => Navigator.of(sheetContext).pop(item.$1),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
    if (selected == null) return;
    if (selected == 0) {
      await player.setAutoPlayOnStartupEnabled(false);
      await player.setResumeLastPlaylistOnStartupEnabled(false);
    } else if (selected == 1) {
      await player.setResumeLastPlaylistOnStartupEnabled(true);
    } else {
      await player.setAutoPlayOnStartupEnabled(true);
    }
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: Theme.of(context).colorScheme.primary,
            ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(children: children),
    );
  }
}

class _Switch extends StatelessWidget {
  const _Switch({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      secondary: Icon(icon, color: Theme.of(context).colorScheme.primary),
      title: Text(title),
      subtitle: Text(subtitle),
      value: value,
      onChanged: onChanged,
    );
  }
}
