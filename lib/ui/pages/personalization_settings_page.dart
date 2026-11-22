import 'dart:io';

import 'package:flutter/material.dart';
import '../design_tokens.dart';

import '../../controllers/theme_controller.dart';
import '../../services/performance_settings.dart';
import '../../services/splash_settings.dart';
import '../widgets/toast.dart';

/// 个性化设置页面：全局皮肤配色 + 自定义背景图。
class PersonalizationSettingsPage extends StatefulWidget {
  const PersonalizationSettingsPage({super.key, required this.themeController});

  final ThemeController themeController;

  @override
  State<PersonalizationSettingsPage> createState() =>
      _PersonalizationSettingsPageState();
}

class _PersonalizationSettingsPageState
    extends State<PersonalizationSettingsPage> {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('个性化')),
      body: AnimatedBuilder(
        animation: widget.themeController,
        builder: (context, _) {
          final tc = widget.themeController;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              // ===== 外观模式 =====
              _SectionHeader(title: '外观模式'),
              const SizedBox(height: 8),
              _SettingsCard(
                children: [
                  _ThemeModeSelector(
                    currentMode: tc.themeMode,
                    onChanged: (mode) => tc.setThemeMode(mode),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              // ===== 性能与特效 =====
              _SectionHeader(title: '性能与特效'),
              const SizedBox(height: 8),
              AnimatedBuilder(
                animation: PerformanceSettings.instance,
                builder: (context, _) {
                  final perf = PerformanceSettings.instance;
                  return _SettingsCard(
                    children: [
                      _EffectLevelSelector(
                        current: perf.effectLevel,
                        onChanged: (level) => perf.setEffectLevel(level),
                      ),
                      _SettingsSwitchTile(
                        icon: Icons.speed_rounded,
                        title: '动画锁定 60 帧',
                        subtitle: '限制动画刷新率，更省电且不易掉帧',
                        value: perf.lock60fps,
                        onChanged: (v) => perf.setLock60fps(v),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 24),
              // ===== 开屏 =====
              _SectionHeader(title: '开屏'),
              const SizedBox(height: 8),
              AnimatedBuilder(
                animation: SplashSettings.instance,
                builder: (context, _) {
                  final splash = SplashSettings.instance;
                  return _SettingsCard(
                    children: [
                      _SettingsSwitchTile(
                        icon: Icons.flutter_dash_rounded,
                        title: '显示开屏动画',
                        subtitle: '启动时展示 Logo 动画',
                        value: splash.enabled,
                        onChanged: (v) => splash.setEnabled(v),
                      ),
                      _SettingsTile(
                        icon: Icons.wallpaper_rounded,
                        title: '开屏壁纸',
                        subtitle: splash.hasWallpaper
                            ? '已设置（点可更换）'
                            : '未设置（默认渐变）',
                        onTap: () async {
                          final ok = await splash.pickAndSetWallpaper();
                          if (ok && mounted) Toast.success('开屏壁纸已设置');
                        },
                      ),
                      if (splash.hasWallpaper)
                        _SettingsTile(
                          icon: Icons.delete_outline_rounded,
                          title: '移除开屏壁纸',
                          subtitle: '恢复默认渐变背景',
                          onTap: () => splash.setWallpaper(null),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                        child: TextField(
                          controller: TextEditingController(
                            text: splash.signature,
                          ),
                          maxLength: 30,
                          decoration: const InputDecoration(
                            labelText: '开屏签名',
                            hintText: '一句话，显示在 Logo 下方',
                            counterText: '',
                            prefixIcon: Icon(Icons.edit_rounded),
                          ),
                          onSubmitted: (value) => splash.setSignature(value),
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 24),
              // ===== 配色方案 =====
              _SectionHeader(title: '配色方案'),
              const SizedBox(height: 8),
              _SettingsCard(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                    child: Wrap(
                      spacing: 14,
                      runSpacing: 14,
                      children: ThemeController.presetColors.map((preset) {
                        final selected = tc.seedColor == preset.color;
                        return _ColorDot(
                          color: preset.color,
                          label: preset.name,
                          selected: selected,
                          onTap: () => tc.setSeedColor(preset.color),
                        );
                      }).toList(),
                    ),
                  ),
                  if (tc.hasCustomSeedColor) ...[
                    const _SettingsDivider(),
                    _SettingsTile(
                      icon: Icons.refresh_rounded,
                      iconColor: colorScheme.primary,
                      title: '恢复默认配色',
                      onTap: () => tc.setSeedColor(const Color(0xFF1478FF)),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 24),
              // ===== 自定义背景图 =====
              _SectionHeader(title: '全局背景图'),
              const SizedBox(height: 8),
              _SettingsCard(
                children: [
                  _SettingsSwitchTile(
                    icon: Icons.image_rounded,
                    iconColor: colorScheme.primary,
                    title: '启用自定义背景',
                    subtitle: '在所有页面上方显示自定义背景图',
                    value: tc.backgroundEnabled,
                    onChanged: tc.backgroundImagePath == null
                        ? null
                        : (value) => tc.setBackgroundEnabled(value),
                  ),
                  const _SettingsDivider(),
                  _SettingsTile(
                    icon: Icons.photo_library_rounded,
                    iconColor: colorScheme.primary,
                    title: '选择背景图',
                    subtitle: tc.backgroundImagePath == null
                        ? '点击从相册选择图片'
                        : '已选择背景图',
                    onTap: () => _pickImage(),
                  ),
                  if (tc.backgroundImagePath != null) ...[
                    const _SettingsDivider(),
                    _SettingsTile(
                      icon: Icons.visibility_rounded,
                      iconColor: colorScheme.primary,
                      title: '背景预览',
                      subtitle: '点击查看当前背景效果',
                      onTap: () =>
                          _showPreview(context, tc.backgroundImagePath!),
                    ),
                    const _SettingsDivider(),
                    _BackgroundOpacitySlider(
                      value: tc.backgroundOpacity,
                      onChanged: (v) => tc.setBackgroundOpacity(v),
                    ),
                    const _SettingsDivider(),
                    _SettingsTile(
                      icon: Icons.delete_outline_rounded,
                      iconColor: colorScheme.error,
                      title: '移除背景图',
                      titleColor: colorScheme.error,
                      onTap: () => _confirmRemove(context),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 24),
              // ===== 背景预览区域 =====
              if (tc.backgroundImagePath != null) ...[
                _SectionHeader(title: '当前背景预览'),
                const SizedBox(height: 8),
                _BackgroundPreviewCard(imagePath: tc.backgroundImagePath!),
              ],
            ],
          );
        },
      ),
    );
  }

  Future<void> _pickImage() async {
    try {
      final success = await widget.themeController.pickAndSetBackgroundImage();
      if (!mounted) return;
      if (success) {
        Toast.success('背景图已设置');
      }
    } catch (error) {
      if (!mounted) return;
      Toast.error('选择图片失败：$error');
    }
  }

  void _showPreview(BuildContext context, String path) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _FullBackgroundPreview(
          imagePath: path,
          opacity: widget.themeController.backgroundOpacity,
        ),
        fullscreenDialog: true,
      ),
    );
  }

  Future<void> _confirmRemove(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('移除背景图'),
        content: const Text('确定要移除自定义背景图吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.themeController.clearBackgroundImage();
      if (mounted) Toast.success('已移除背景图');
    }
  }
}

// ===== 颜色选择圆点 =====

class _ColorDot extends StatelessWidget {
  const _ColorDot({
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: selected
                  ? Border.all(
                      color: Theme.of(context).colorScheme.onSurface,
                      width: 3,
                    )
                  : null,
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: .35),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: selected
                ? const Icon(Icons.check_rounded, color: Colors.white, size: 24)
                : null,
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

// ===== 背景透明度滑块 =====

class _BackgroundOpacitySlider extends StatefulWidget {
  const _BackgroundOpacitySlider({
    required this.value,
    required this.onChanged,
  });

  final double value;
  final ValueChanged<double> onChanged;

  @override
  State<_BackgroundOpacitySlider> createState() =>
      _BackgroundOpacitySliderState();
}

class _BackgroundOpacitySliderState extends State<_BackgroundOpacitySlider> {
  late double _current;

  @override
  void initState() {
    super.initState();
    _current = widget.value;
  }

  @override
  void didUpdateWidget(covariant _BackgroundOpacitySlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _current = widget.value;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 32,
            child: Icon(
              Icons.opacity_rounded,
              size: 22,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '背景透明度',
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${(_current * 100).round()}%',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colorScheme.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Slider(
                  value: _current,
                  min: 0.0,
                  max: 0.8,
                  divisions: 80,
                  label: '${(_current * 100).round()}%',
                  onChanged: (v) => setState(() => _current = v),
                  onChangeEnd: widget.onChanged,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ===== 背景预览卡片 =====

class _BackgroundPreviewCard extends StatelessWidget {
  const _BackgroundPreviewCard({required this.imagePath});

  final String imagePath;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: SizedBox(
        height: 160,
        child: Stack(
          children: [
            Positioned.fill(
              child: Image.file(
                File(imagePath),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Container(
                  color: colorScheme.surfaceContainerHighest,
                  child: const Center(
                    child: Icon(Icons.broken_image_rounded, size: 40),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: ColoredBox(
                color: (isDark ? const Color(0xFF06070A) : Colors.white)
                    .withValues(alpha: 1 - 0.15),
              ),
            ),
            Positioned(
              left: 16,
              bottom: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.primary,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Text(
                  '预览效果（透明度 15%）',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colorScheme.onPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ===== 全屏背景预览 =====

class _FullBackgroundPreview extends StatelessWidget {
  const _FullBackgroundPreview({
    required this.imagePath,
    required this.opacity,
  });

  final String imagePath;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(title: const Text('背景预览')),
      body: Stack(
        children: [
          Positioned.fill(
            child: Image.file(
              File(imagePath),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  Container(color: colorScheme.surfaceContainerHighest),
            ),
          ),
          Positioned.fill(
            child: ColoredBox(
              color: (isDark ? const Color(0xFF06070A) : Colors.white)
                  .withValues(alpha: 1 - opacity),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '背景透明度 ${(opacity * 100).round()}%',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '这是实际使用时的背景效果。内容卡片会叠加在背景图上方，透明度越高背景图越明显。',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ===== Shared widgets (mirrors settings_page.dart style) =====

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: Column(children: children),
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.title,
    this.iconColor,
    this.titleColor,
    this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final Color? iconColor;
  final String title;
  final Color? titleColor;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            SizedBox(
              width: 32,
              child: Icon(
                icon,
                size: 22,
                color: iconColor ?? colorScheme.primary,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: titleColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (onTap != null)
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: colorScheme.outline,
              ),
          ],
        ),
      ),
    );
  }
}

class _SettingsSwitchTile extends StatelessWidget {
  const _SettingsSwitchTile({
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.iconColor,
    this.subtitle,
  });

  final IconData icon;
  final Color? iconColor;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 32,
            child: Icon(
              icon,
              size: 22,
              color: iconColor ?? colorScheme.primary,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _SettingsDivider extends StatelessWidget {
  const _SettingsDivider();

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      indent: 62,
      color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: .4),
    );
  }
}

class _EffectLevelSelector extends StatelessWidget {
  const _EffectLevelSelector({required this.current, required this.onChanged});

  final EffectLevel current;
  final ValueChanged<EffectLevel> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_awesome_rounded,
                size: 20,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 10),
              Text(
                '特效档位',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SegmentedButton<EffectLevel>(
            segments: const [
              ButtonSegment(value: EffectLevel.smooth, label: Text('流畅')),
              ButtonSegment(value: EffectLevel.balanced, label: Text('均衡')),
              ButtonSegment(value: EffectLevel.vivid, label: Text('华丽')),
            ],
            selected: {current},
            onSelectionChanged: (set) => onChanged(set.first),
          ),
          const SizedBox(height: 6),
          Text(
            switch (current) {
              EffectLevel.smooth => '关闭大部分特效，优先保证不掉帧',
              EffectLevel.balanced => '保留模糊与辉光，动画锁 60 帧',
              EffectLevel.vivid => '完整特效（性能足够时推荐）',
            },
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemeModeSelector extends StatelessWidget {
  const _ThemeModeSelector({
    required this.currentMode,
    required this.onChanged,
  });

  final ThemeMode currentMode;
  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final modes = [
      (ThemeMode.system, '跟随系统', Icons.brightness_auto_rounded),
      (ThemeMode.light, '浅色模式', Icons.light_mode_rounded),
      (ThemeMode.dark, '深色模式', Icons.dark_mode_rounded),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          for (var i = 0; i < modes.length; i++) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(
              child: _ThemeModeOption(
                mode: modes[i].$1,
                label: modes[i].$2,
                icon: modes[i].$3,
                selected: currentMode == modes[i].$1,
                onTap: () => onChanged(modes[i].$1),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ThemeModeOption extends StatelessWidget {
  const _ThemeModeOption({
    required this.mode,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final ThemeMode mode;
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? colorScheme.primaryContainer
          : colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(
              color: selected ? colorScheme.primary : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 26,
                color: selected
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 8),
              Text(
                label,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: selected ? colorScheme.primary : colorScheme.onSurface,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
