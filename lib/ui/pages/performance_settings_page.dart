import 'package:flutter/material.dart';

import '../../services/display_refresh_service.dart';
import '../../services/performance_settings.dart';

/// 性能与特效：独立二级页面，主设置页只留入口。
class PerformanceSettingsPage extends StatefulWidget {
  const PerformanceSettingsPage({super.key});

  @override
  State<PerformanceSettingsPage> createState() =>
      _PerformanceSettingsPageState();
}

class _PerformanceSettingsPageState extends State<PerformanceSettingsPage> {
  double? _maxRefreshRate;

  @override
  void initState() {
    super.initState();
    if (DisplayRefreshService.isSupported) {
      DisplayRefreshService.getMaxRefreshRate().then((rate) {
        if (mounted) setState(() => _maxRefreshRate = rate);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('性能与特效')),
      body: AnimatedBuilder(
        animation: PerformanceSettings.instance,
        builder: (context, _) {
          final perf = PerformanceSettings.instance;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              Text(
                '特效档位',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              SegmentedButton<EffectLevel>(
                segments: const [
                  ButtonSegment(value: EffectLevel.smooth, label: Text('流畅')),
                  ButtonSegment(value: EffectLevel.balanced, label: Text('均衡')),
                  ButtonSegment(value: EffectLevel.vivid, label: Text('华丽')),
                ],
                selected: {perf.effectLevel},
                onSelectionChanged: (set) => perf.setEffectLevel(set.first),
              ),
              const SizedBox(height: 6),
              Text(
                switch (perf.effectLevel) {
                  EffectLevel.smooth => '关闭大部分特效，优先保证不掉帧',
                  EffectLevel.balanced => '保留模糊与辉光，动画锁 60 帧',
                  EffectLevel.vivid => '完整特效（性能足够时推荐）',
                },
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              const Divider(height: 1),
              SwitchListTile(
                secondary: Icon(
                  Icons.speed_rounded,
                  color: theme.colorScheme.primary,
                ),
                title: const Text('动画锁定 60 帧'),
                subtitle: const Text('限制动画刷新率，更省电且不易掉帧'),
                value: perf.lock60fps,
                onChanged: (v) => perf.setLock60fps(v),
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: Icon(
                  Icons.high_quality_rounded,
                  color: theme.colorScheme.primary,
                ),
                title: const Text('120 帧高刷'),
                subtitle: Text(
                  !DisplayRefreshService.isSupported
                      ? '仅 Android 设备支持'
                      : (_maxRefreshRate ?? 0) >= 120
                      ? '开启后优先使用 ${_maxRefreshRate!.round()}Hz 刷新率，滑动与切歌动画更顺滑'
                      : _maxRefreshRate == null
                      ? '正在检测设备刷新率...'
                      : '当前设备最高 ${_maxRefreshRate!.round()}Hz，开启后优先使用最高刷新率',
                ),
                value: perf.highRefreshRate,
                onChanged: DisplayRefreshService.isSupported
                    ? (v) => perf.setHighRefreshRate(v)
                    : null,
              ),
              // 歌词视图三选一：景深滚动 / 斜排 / 十四行诗
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                child: Text(
                  '歌词视图',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 0, label: Text('景深')),
                    ButtonSegment(value: 1, label: Text('斜排')),
                    ButtonSegment(value: 2, label: Text('十四行')),
                  ],
                  selected: {perf.lyricMode},
                  onSelectionChanged: (set) => perf.setLyricMode(set.first),
                ),
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  switch (perf.lyricMode) {
                    0 => '原版滚动歌词，非当前行高斯模糊',
                    1 => '整体倾斜滚动，当前行放大发光',
                    _ => '整屏 14 行像诗页，当前行点亮',
                  },
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (perf.lyricMode != 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.rotate_left_rounded, size: 18),
                          const SizedBox(width: 8),
                          const Text('倾斜角度'),
                          const Spacer(),
                          Text('${perf.lyricTilt.toStringAsFixed(1)}°'),
                        ],
                      ),
                      Slider(
                        value: perf.lyricTilt,
                        min: -10,
                        max: 0,
                        divisions: 20,
                        onChanged: (v) => perf.setLyricTilt(v),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
