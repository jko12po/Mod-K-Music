import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../design_tokens.dart';

import '../../models/app_version.dart';
import '../../services/app_update_service.dart';
import '../../services/github_update_service.dart';
import '../../services/music_api.dart';
import 'toast.dart';

class AppUpdateBanner extends StatelessWidget {
  const AppUpdateBanner({
    super.key,
    required this.version,
    required this.onTap,
    required this.onClose,
  });

  final AppVersionInfo version;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colorScheme.primary.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: colorScheme.primary.withValues(alpha: .2)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
          child: Row(
            children: [
              Icon(
                Icons.system_update_alt_rounded,
                color: colorScheme.primary,
                size: 20,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  '发现「祈」新版本：${version.versionName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: '关闭',
                visualDensity: VisualDensity.compact,
                onPressed: onClose,
                icon: Icon(
                  Icons.close_rounded,
                  color: colorScheme.primary,
                  size: 20,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> checkAppUpdateManually({
  required BuildContext context,
  required MusicApi api,
}) async {
  if (!AppUpdateService.isSupportedPlatform) {
    return;
  }

  Toast.info('正在检测「祈」的更新...');

  try {
    final service = AppUpdateService(api);
    final result = await service.checkAllUpdates();
    if (!context.mounted) {
      return;
    }

    await showAppUpdatesSheet(
      context: context,
      service: service,
      result: result,
    );
  } catch (error) {
    if (!context.mounted) {
      return;
    }
    Toast.error('检测更新失败：$error');
  }
}

/// 「祈」魔改版独立更新面板：登录 GitHub 后从自己的仓库发布中下载更新。
Future<void> showAppUpdatesSheet({
  required BuildContext context,
  required AppUpdateService service,
  required AppUpdateCheckResult result,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    showDragHandle: true,
    builder: (sheetContext) {
      Future<void> startUpdate(AppVersionInfo version) async {
        try {
          Toast.info('正在下载更新包...');
          await service.downloadAndInstall(version);
          if (!sheetContext.mounted) return;
          Toast.success('已开始下载，安装完成后将自动提示');
          Navigator.of(sheetContext).pop();
        } catch (error) {
          if (!sheetContext.mounted) return;
          Toast.error('开始更新失败：$error');
        }
      }

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(sheetContext).size.height * 0.82,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '检查更新',
                    style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '魔改版由「祈」独立发布，登录你的 GitHub 即可从自己的仓库下载更新',
                    style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                      color: Theme.of(
                        sheetContext,
                      ).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _GitHubLoginSection(),
                  const SizedBox(height: 12),
                  _QiUpdateCard(
                    version: result.qi,
                    error: result.qiError,
                    configured: result.qiConfigured,
                    onUpdate: () => startUpdate(result.qi!),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _GitHubLoginSection extends StatefulWidget {
  const _GitHubLoginSection();

  @override
  State<_GitHubLoginSection> createState() => _GitHubLoginSectionState();
}

class _GitHubLoginSectionState extends State<_GitHubLoginSection> {
  final _tokenController = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _tokenController.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    final token = _tokenController.text.trim();
    if (token.isEmpty) {
      Toast.info('请先填写 GitHub 令牌');
      return;
    }
    setState(() => _busy = true);
    try {
      final account = await GitHubUpdateService.instance.signInWithToken(token);
      _tokenController.clear();
      Toast.success('已登录 GitHub：${account.login}');
    } catch (error) {
      if (mounted) Toast.error('$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickRepo() async {
    setState(() => _busy = true);
    try {
      final repos = await GitHubUpdateService.instance.listRepos();
      if (!mounted) return;
      if (repos.isEmpty) {
        Toast.info('账号下没有仓库，请先创建一个用于发布更新的仓库');
        return;
      }
      final picked = await showDialog<String>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: const Text('选择更新仓库'),
          children: [
            for (final repo in repos)
              SimpleDialogOption(
                onPressed: () => Navigator.of(dialogContext).pop(repo),
                child: Text(repo),
              ),
          ],
        ),
      );
      if (picked != null) {
        await GitHubUpdateService.instance.selectRepo(picked);
        Toast.success('更新仓库已设为 $picked');
      }
    } catch (error) {
      if (mounted) Toast.error('$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: GitHubUpdateService.instance,
      builder: (context, _) {
        final account = GitHubUpdateService.instance.currentAccount;
        if (account == null) {
          return Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.code_rounded, color: colorScheme.primary),
                      const SizedBox(width: 8),
                      Text(
                        '登录你的 GitHub',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '生成带 repo 权限的个人访问令牌后粘贴登录，更新包将只从你自己的仓库获取。',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => launchUrl(
                      GitHubUpdateService.tokenSettingsUri,
                      mode: LaunchMode.externalApplication,
                    ),
                    icon: const Icon(Icons.open_in_new_rounded),
                    label: const Text('前往 GitHub 生成令牌'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _tokenController,
                    obscureText: true,
                    decoration: const InputDecoration(
                      hintText: '粘贴 GitHub Token (ghp_...)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: _busy ? null : _signIn,
                    child: Text(_busy ? '登录中...' : '登录 GitHub'),
                  ),
                ],
              ),
            ),
          );
        }
        return Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.check_circle_rounded, color: colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '已登录：${account.login}',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => GitHubUpdateService.instance.signOut(),
                      child: const Text('退出'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  account.hasRepo
                      ? '更新仓库：${account.repo}'
                      : '尚未选择更新仓库，发布 Releases 后请选择对应仓库',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : _pickRepo,
                  icon: const Icon(Icons.inventory_2_outlined),
                  label: Text(account.hasRepo ? '更换更新仓库' : '选择更新仓库'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _QiUpdateCard extends StatelessWidget {
  const _QiUpdateCard({
    required this.version,
    required this.error,
    required this.configured,
    required this.onUpdate,
  });

  final AppVersionInfo? version;
  final Object? error;
  final bool configured;
  final VoidCallback onUpdate;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded, color: colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  '「祈」魔改版更新',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (version case final v?) ...[
              Text(
                '发现新版本 v${v.versionName}（${v.versionCode}）',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 180),
                child: SingleChildScrollView(
                  child: _MarkdownContent(
                    data: v.updateContent.trim().isEmpty
                        ? '暂无更新说明'
                        : v.updateContent,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: onUpdate,
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('立即更新'),
                ),
              ),
            ] else if (!configured) ...[
              Text(
                '请先登录 GitHub 并选择用于发布更新的仓库。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ] else if (error case final e?) ...[
              Text(
                '检测失败：$e',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.error,
                ),
              ),
            ] else
              Text(
                '当前已是最新版本',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MarkdownContent extends StatelessWidget {
  const _MarkdownContent({required this.data});

  final String data;

  @override
  Widget build(BuildContext context) {
    final lines = data.replaceAll('\r\n', '\n').split('\n');
    final children = <Widget>[];
    var inCodeBlock = false;
    final codeLines = <String>[];

    for (final rawLine in lines) {
      final line = rawLine.trimRight();
      if (line.trimLeft().startsWith('```')) {
        if (inCodeBlock) {
          children.add(_CodeBlock(text: codeLines.join('\n')));
          codeLines.clear();
        }
        inCodeBlock = !inCodeBlock;
        continue;
      }

      if (inCodeBlock) {
        codeLines.add(line);
        continue;
      }

      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        children.add(const SizedBox(height: 8));
      } else if (trimmed.startsWith('#')) {
        children.add(_Heading(line: trimmed));
      } else if (RegExp(r'^[-*+]\s+').hasMatch(trimmed)) {
        children.add(_BulletLine(text: trimmed.substring(2).trim()));
      } else if (RegExp(r'^\d+\.\s+').hasMatch(trimmed)) {
        final text = trimmed.replaceFirst(RegExp(r'^\d+\.\s+'), '');
        children.add(_BulletLine(text: text, ordered: true));
      } else {
        children.add(_Paragraph(text: trimmed));
      }
    }

    if (codeLines.isNotEmpty) {
      children.add(_CodeBlock(text: codeLines.join('\n')));
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading({required this.line});

  final String line;

  @override
  Widget build(BuildContext context) {
    final level = RegExp(r'^#+').firstMatch(line)?.group(0)?.length ?? 1;
    final text = line.replaceFirst(RegExp(r'^#+\s*'), '');
    final fontSize = switch (level) {
      1 => 18.0,
      2 => 16.0,
      _ => 14.5,
    };

    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 5),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _Paragraph extends StatelessWidget {
  const _Paragraph({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: RichText(
        text: _inlineSpan(
          context,
          text,
          Theme.of(context).textTheme.bodyMedium,
        ),
      ),
    );
  }
}

class _BulletLine extends StatelessWidget {
  const _BulletLine({required this.text, this.ordered = false});

  final String text;
  final bool ordered;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 18,
            child: Text(
              ordered ? '1.' : '•',
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          Expanded(
            child: RichText(
              text: _inlineSpan(
                context,
                text,
                Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CodeBlock extends StatelessWidget {
  const _CodeBlock({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          fontFamily: 'monospace',
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

TextSpan _inlineSpan(BuildContext context, String text, TextStyle? baseStyle) {
  final colorScheme = Theme.of(context).colorScheme;
  final spans = <TextSpan>[];
  final pattern = RegExp(r'(\*\*[^*]+\*\*|`[^`]+`)');
  var cursor = 0;

  for (final match in pattern.allMatches(text)) {
    if (match.start > cursor) {
      spans.add(TextSpan(text: text.substring(cursor, match.start)));
    }

    final token = match.group(0) ?? '';
    if (token.startsWith('**')) {
      spans.add(
        TextSpan(
          text: token.substring(2, token.length - 2),
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
      );
    } else {
      spans.add(
        TextSpan(
          text: token.substring(1, token.length - 1),
          style: TextStyle(
            color: colorScheme.primary,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }
    cursor = match.end;
  }

  if (cursor < text.length) {
    spans.add(TextSpan(text: text.substring(cursor)));
  }

  return TextSpan(
    style: baseStyle?.copyWith(color: colorScheme.onSurface, height: 1.45),
    children: spans,
  );
}
