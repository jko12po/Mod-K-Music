import 'package:flutter/material.dart';

import '../../services/performance_settings.dart';
import '../design_tokens.dart';
import '../widgets/toast.dart';

/// 性能与特效：独立二级页面，主设置页只留入口。
class PerformanceSettingsPage extends StatefulWidget {
  const PerformanceSettingsPage({super.key});

  @override
  State<PerformanceSettingsPage> createState() =>
      _PerformanceSettingsPageState();
}

class _PerformanceSettingsPageState extends State<PerformanceSettingsPage> {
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
              SwitchListTile(
                secondary: Icon(
                  Icons.text_rotation_none_rounded,
                  color: theme.colorScheme.primary,
                ),
                title: const Text('斜排歌词'),
                subtitle: const Text('歌词整体倾斜排列，当前行放大发光'),
                value: perf.slantedLyrics,
                onChanged: (v) => perf.setSlantedLyrics(v),
              ),
              if (perf.slantedLyrics)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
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
                        label: '${perf.lyricTilt.toStringAsFixed(1)}°',
                        onChanged: (v) => perf.setLyricTilt(v),
                      ),
                      Text(
                        '参考：CurrentMusicX ≈ -2°，椒盐音乐 ≈ -7°',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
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
