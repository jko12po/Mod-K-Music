import 'package:flutter/material.dart';

import '../../services/splash_settings.dart';
import '../design_tokens.dart';
import '../widgets/toast.dart';

/// 开屏设置：独立二级页面，保持主设置页简洁。
class SplashSettingsPage extends StatefulWidget {
  const SplashSettingsPage({super.key});

  @override
  State<SplashSettingsPage> createState() => _SplashSettingsPageState();
}

class _SplashSettingsPageState extends State<SplashSettingsPage> {
  late final TextEditingController _signatureController;

  @override
  void initState() {
    super.initState();
    _signatureController = TextEditingController(
      text: SplashSettings.instance.signature,
    );
  }

  @override
  void dispose() {
    _signatureController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('开屏设置')),
      body: AnimatedBuilder(
        animation: SplashSettings.instance,
        builder: (context, _) {
          final splash = SplashSettings.instance;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              SwitchListTile(
                secondary: Icon(
                  Icons.flutter_dash_rounded,
                  color: theme.colorScheme.primary,
                ),
                title: const Text('显示开屏动画'),
                subtitle: const Text('启动时展示 Logo 淡入'),
                value: splash.enabled,
                onChanged: (v) => splash.setEnabled(v),
              ),
              const Divider(height: 1),
              ListTile(
                leading: Icon(
                  Icons.wallpaper_rounded,
                  color: theme.colorScheme.primary,
                ),
                title: const Text('开屏壁纸'),
                subtitle: Text(splash.hasWallpaper ? '已设置，点击更换' : '未设置（默认渐变）'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  final ok = await splash.pickAndSetWallpaper();
                  if (ok && mounted) Toast.success('开屏壁纸已设置');
                },
              ),
              if (splash.hasWallpaper)
                ListTile(
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    color: theme.colorScheme.error,
                  ),
                  title: const Text('移除开屏壁纸'),
                  onTap: () => splash.setWallpaper(null),
                ),
              const SizedBox(height: 20),
              Text(
                '开屏签名',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '独立显示在开屏底部居中，带辉光，与壁纸无关',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _signatureController,
                maxLength: 30,
                decoration: const InputDecoration(
                  hintText: '一句话，居中显示在开屏底部',
                  counterText: '',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.edit_rounded),
                ),
                onChanged: (value) => splash.setSignature(value),
              ),
            ],
          );
        },
      ),
    );
  }
}
