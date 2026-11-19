import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../controllers/listen_together_controller.dart';
import '../../models/room_models.dart';
import '../widgets/song_artwork.dart';
import '../widgets/toast.dart';

class ListenTogetherPage extends StatefulWidget {
  const ListenTogetherPage({super.key});

  @override
  State<ListenTogetherPage> createState() => _ListenTogetherPageState();
}

class _ListenTogetherPageState extends State<ListenTogetherPage> {
  final _nicknameController = TextEditingController();
  final _codeController = TextEditingController();
  final _chatController = TextEditingController();
  final _scrollController = ScrollController();
  ListenTogetherController? _controller;
  String? _lastNotice;
  bool _busy = false;
  int _lastMessageCount = 0;

  @override
  void initState() {
    super.initState();
    final controller = ListenTogetherController.instance;
    _controller = controller;
    if (controller != null) {
      _nicknameController.text = controller.nickname;
      controller.addListener(_onControllerChanged);
      unawaited(
        controller.init().then((_) {
          if (!mounted) return;
          setState(() {
            _nicknameController.text = controller.nickname;
          });
        }),
      );
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onControllerChanged);
    _nicknameController.dispose();
    _codeController.dispose();
    _chatController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final controller = _controller;
    final notice = controller?.notice;
    if (notice != null && notice != _lastNotice) {
      _lastNotice = notice;
      controller!.notice = null;
      Toast.info(notice);
    }
    final count = controller?.messages.length ?? 0;
    if (count > _lastMessageCount) {
      _lastMessageCount = count;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            0,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
          );
        }
      });
    } else {
      _lastMessageCount = count;
    }
    setState(() {});
  }

  Future<void> _createRoom() async {
    final controller = _controller;
    if (controller == null || _busy) return;
    await controller.setNickname(_nicknameController.text);
    setState(() => _busy = true);
    final ok = await controller.createRoom();
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) {
      Toast.error(controller.errorMessage ?? '创建房间失败，请检查网络');
    }
  }

  Future<void> _joinRoom() async {
    final controller = _controller;
    if (controller == null || _busy) return;
    final code = _codeController.text.trim().toUpperCase();
    if (code.length != 6) {
      Toast.error('请输入 6 位房间号');
      return;
    }
    await controller.setNickname(_nicknameController.text);
    setState(() => _busy = true);
    final ok = await controller.joinRoom(code);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) {
      Toast.error(controller.errorMessage ?? '加入失败，请检查房间号');
    }
  }

  Future<void> _leaveRoom() async {
    final controller = _controller;
    if (controller == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(controller.isHost ? '解散房间？' : '退出一起听？'),
        content: Text(controller.isHost ? '房间会被解散，对方将停止同步播放。' : '将停止跟随房主的播放。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(controller.isHost ? '解散' : '退出'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await controller.leaveRoom();
    }
  }

  void _copyCode(String code) {
    Clipboard.setData(ClipboardData(text: code));
    Toast.success('房间号已复制');
  }

  void _sendChat() {
    final controller = _controller;
    final text = _chatController.text.trim();
    if (controller == null || text.isEmpty) return;
    _chatController.clear();
    unawaited(controller.sendChat(text));
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('一起听')),
        body: const Center(child: Text('一起听功能未初始化')),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: controller.isActive
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('一起听'),
                  const SizedBox(width: 8),
                  Text(
                    controller.roomCode ?? '',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2,
                    ),
                  ),
                  IconButton(
                    tooltip: '复制房间号',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _copyCode(controller.roomCode ?? ''),
                    icon: const Icon(Icons.copy_rounded, size: 18),
                  ),
                ],
              )
            : const Text('一起听'),
        actions: [
          if (controller.isActive)
            IconButton(
              tooltip: controller.isHost ? '解散房间' : '退出房间',
              onPressed: _leaveRoom,
              icon: const Icon(Icons.logout_rounded),
            ),
        ],
      ),
      body: SafeArea(
        child: controller.isActive
            ? _buildRoom(context, controller)
            : _buildLobby(context, controller),
      ),
    );
  }

  Widget _buildLobby(BuildContext context, ListenTogetherController c) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        Center(
          child: Container(
            width: 78,
            height: 78,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [theme.colorScheme.primary, theme.colorScheme.tertiary],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: const Icon(
              Icons.groups_2_rounded,
              color: Colors.white,
              size: 40,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          '两个人，同一个节拍',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '房间仅支持 2 人：房主控制播放，另一位实时跟随，边听边聊。',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 22),
        Card(
          elevation: 0,
          color: theme.colorScheme.surfaceContainerHigh,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _nicknameController,
              maxLength: 16,
              decoration: const InputDecoration(
                labelText: '你的昵称',
                counterText: '',
                prefixIcon: Icon(Icons.person_outline_rounded),
              ),
              onSubmitted: (value) => c.setNickname(value),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          elevation: 0,
          color: theme.colorScheme.surfaceContainerHigh,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.add_circle_outline_rounded,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '创建房间',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '生成 6 位房间号发给好友，你将成为房主。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _createRoom,
                  icon: _busy
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.meeting_room_rounded),
                  label: const Text('创建房间'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          elevation: 0,
          color: theme.colorScheme.surfaceContainerHigh,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.login_rounded, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    Text(
                      '加入房间',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _codeController,
                  maxLength: 6,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp('[a-zA-Z0-9]')),
                    UpperCaseTextFormatter(),
                  ],
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 6,
                  ),
                  decoration: const InputDecoration(
                    labelText: '房间号',
                    counterText: '',
                    hintText: 'ABCDEF',
                    prefixIcon: Icon(Icons.tag_rounded),
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : _joinRoom,
                  icon: const Icon(Icons.arrow_forward_rounded),
                  label: const Text('加入'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          elevation: 0,
          color: theme.colorScheme.surfaceContainerHigh,
          child: Theme(
            data: theme.copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              leading: Icon(
                Icons.dns_rounded,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              title: const Text('同步服务器'),
              subtitle: Text(
                c.brokerUrl,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                TextField(
                  controller: TextEditingController(text: c.brokerUrl),
                  decoration: const InputDecoration(
                    labelText: '服务器地址',
                    helperText: '默认公共 EMQX，无需自建后端',
                    hintText: 'wss://broker.emqx.io/mqtt',
                  ),
                  onSubmitted: (value) => c.setBroker(value),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '房间号相当于口令，请只分享给要一起听的人。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (c.errorMessage != null) ...[
          const SizedBox(height: 14),
          Text(
            c.errorMessage!,
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ],
      ],
    );
  }

  Widget _buildRoom(BuildContext context, ListenTogetherController c) {
    final theme = Theme.of(context);
    return Column(
      children: [
        _buildStatusBanner(theme, c),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: _buildMembers(theme, c),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: _buildNowPlaying(theme, c),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: _buildSharedPlaylist(theme, c),
        ),
        const SizedBox(height: 8),
        Expanded(child: _buildChat(theme, c)),
        _buildChatInput(theme, c),
      ],
    );
  }

  Widget _buildStatusBanner(ThemeData theme, ListenTogetherController c) {
    if (c.status == RoomStatus.connecting) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        color: theme.colorScheme.surfaceContainerHigh,
        child: Row(
          children: [
            const SizedBox.square(
              dimension: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text('正在连接同步服务器…', style: theme.textTheme.bodySmall),
          ],
        ),
      );
    }
    if (!c.isHost && !c.hostOnline) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        color: Colors.amber.withValues(alpha: .18),
        child: Row(
          children: [
            const Icon(Icons.cloud_off_rounded, size: 16),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '房主暂时离线，恢复后会自动继续同步',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      );
    }
    final error = c.lastSyncError;
    if (error != null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        color: theme.colorScheme.errorContainer.withValues(alpha: .5),
        child: Row(
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 16,
              color: theme.colorScheme.error,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                error,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: theme.colorScheme.primaryContainer.withValues(alpha: .35),
      child: Row(
        children: [
          Icon(Icons.sync_rounded, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              c.isHost ? '你是房主，播放操作会同步给对方' : '跟随房主播放，进度会自动校准',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMembers(ThemeData theme, ListenTogetherController c) {
    final list = c.sortedMembers;
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final member = list[index];
                final isMe = member.id == c.deviceId;
                return Container(
                  padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 14,
                        backgroundColor: member.isHost
                            ? theme.colorScheme.primary
                            : theme.colorScheme.tertiary,
                        child: Text(
                          member.name.isEmpty
                              ? '?'
                              : member.name.characters.first,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 110),
                        child: Text(
                          '${member.name}${isMe ? '（我）' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                      if (member.isHost) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.workspace_premium_rounded,
                          size: 14,
                          color: theme.colorScheme.primary,
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '${list.length}/2',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  Widget _buildNowPlaying(ThemeData theme, ListenTogetherController c) {
    final song = c.snapshot?.song;
    final position = c.remotePosition();
    final text = _formatDuration(position);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (song != null)
                SongArtwork(song: song, size: 48, borderRadius: 12)
              else
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.music_note_rounded),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song?.title ?? '等待房主开始播放',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      song == null ? '建立连接后会自动同步' : '${song.artist} · $text',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                c.snapshot?.playing == true
                    ? Icons.equalizer_rounded
                    : Icons.pause_circle_outline_rounded,
                color: theme.colorScheme.primary,
              ),
            ],
          ),
          const SizedBox(height: 6),
          _buildRoomControls(theme, c),
        ],
      ),
    );
  }

  Widget _buildRoomControls(ThemeData theme, ListenTogetherController c) {
    final song = c.snapshot?.song ?? c.player.currentSong;
    final inPlaylist = song != null && c.isSongInSharedPlaylist(song);
    return Row(
      children: [
        _roomControlButton(
          theme,
          Icons.skip_previous_rounded,
          '上一首',
          () => c.requestSkip(forward: false),
        ),
        _roomControlButton(
          theme,
          Icons.ios_share_rounded,
          '分享给对方',
          () => c.shareCurrentSong(),
        ),
        _roomControlButton(
          theme,
          Icons.skip_next_rounded,
          '下一首',
          () => c.requestSkip(forward: true),
        ),
        _roomControlButton(
          theme,
          inPlaylist
              ? Icons.playlist_add_check_rounded
              : Icons.playlist_add_rounded,
          inPlaylist ? '已在歌单' : '加入歌单',
          song == null ? null : () => c.addToSharedPlaylist(song),
        ),
      ],
    );
  }

  Widget _roomControlButton(
    ThemeData theme,
    IconData icon,
    String label,
    VoidCallback? onTap,
  ) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              Icon(icon, size: 20, color: theme.colorScheme.primary),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSharedPlaylist(ThemeData theme, ListenTogetherController c) {
    final songs = c.sharedPlaylist;
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 12),
          childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          leading: Icon(
            Icons.queue_music_rounded,
            color: theme.colorScheme.primary,
          ),
          title: Text(
            songs.isEmpty ? '共享歌单' : '共享歌单（${songs.length}）',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text('双方都能加歌、点一首一起放', style: theme.textTheme.bodySmall),
          children: [
            if (songs.isEmpty)
              Padding(
                padding: const EdgeInsets.all(10),
                child: Text(
                  '还是空的——点上方「加入歌单」把正在听的歌放进来',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              ...songs.map(
                (song) => ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  leading: SongArtwork(song: song, size: 40, borderRadius: 8),
                  title: Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                  subtitle: Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                  trailing: IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => c.removeFromSharedPlaylist(song.hash),
                  ),
                  onTap: () => c.playSharedSong(song),
                ),
              ),
            if (songs.isNotEmpty)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => _saveSharedPlaylist(c),
                  icon: const Icon(Icons.save_rounded, size: 18),
                  label: const Text('保存为我的歌单'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveSharedPlaylist(ListenTogetherController c) async {
    final now = DateTime.now();
    final nameController = TextEditingController(
      text: '一起听 ${now.month}.${now.day}',
    );
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('保存为我的歌单'),
        content: TextField(
          controller: nameController,
          autofocus: true,
          maxLength: 30,
          decoration: const InputDecoration(labelText: '歌单名'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(nameController.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    nameController.dispose();
    if (name == null || name.trim().isEmpty) return;
    final error = await c.saveSharedPlaylistToLocal(name);
    if (!mounted) return;
    if (error == null) {
      Toast.success('已保存到我的歌单');
    } else {
      Toast.error(error);
    }
  }

  Widget _buildChat(ThemeData theme, ListenTogetherController c) {
    if (c.messages.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.chat_bubble_outline_rounded,
              size: 36,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: .5),
            ),
            const SizedBox(height: 8),
            Text(
              '还没有消息，打个招呼吧',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      controller: _scrollController,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      itemCount: c.messages.length,
      itemBuilder: (context, index) {
        final message = c.messages[c.messages.length - 1 - index];
        return _buildMessageBubble(theme, c, message);
      },
    );
  }

  Widget _buildMessageBubble(
    ThemeData theme,
    ListenTogetherController c,
    RoomChatMessage message,
  ) {
    final mine = message.senderId == c.deviceId;
    final bubbleColor = mine
        ? theme.colorScheme.primary
        : theme.colorScheme.surfaceContainerHigh;
    final textColor = mine
        ? theme.colorScheme.onPrimary
        : theme.colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!mine)
            CircleAvatar(
              radius: 12,
              backgroundColor: theme.colorScheme.tertiary,
              child: Text(
                message.senderName.isEmpty
                    ? '?'
                    : message.senderName.characters.first,
                style: const TextStyle(
                  fontSize: 10,
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (!mine) const SizedBox(width: 6),
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 300),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: BoxDecoration(
                color: bubbleColor,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(14),
                  topRight: const Radius.circular(14),
                  bottomLeft: Radius.circular(mine ? 14 : 4),
                  bottomRight: Radius.circular(mine ? 4 : 14),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!mine)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        message.senderName,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  if (message.sharedSong != null)
                    _buildSharedSongCard(theme, c, message, textColor)
                  else
                    Text(
                      message.text,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: textColor,
                      ),
                    ),
                  const SizedBox(height: 3),
                  Text(
                    _formatTime(message.sentAt),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: textColor.withValues(alpha: .65),
                      fontSize: 10,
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

  Widget _buildSharedSongCard(
    ThemeData theme,
    ListenTogetherController c,
    RoomChatMessage message,
    Color textColor,
  ) {
    final song = message.sharedSong!;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => unawaited(c.playSharedSong(song)),
      child: Container(
        padding: const EdgeInsets.all(8),
        margin: const EdgeInsets.only(top: 2, bottom: 4),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface.withValues(alpha: .35),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SongArtwork(song: song, size: 42, borderRadius: 8),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: textColor.withValues(alpha: .75),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.play_circle_fill_rounded, color: textColor, size: 26),
          ],
        ),
      ),
    );
  }

  Widget _buildChatInput(ThemeData theme, ListenTogetherController c) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        12,
        8,
        8,
        8 + MediaQuery.viewInsetsOf(context).bottom * 0,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        border: Border(
          top: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: .4),
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _chatController,
              minLines: 1,
              maxLines: 3,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _sendChat(),
              decoration: InputDecoration(
                hintText: c.isHost ? '和对方聊点什么…' : '和房主聊点什么…',
                filled: true,
                fillColor: theme.colorScheme.surface,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(22),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: '分享正在播放的歌',
            onPressed: () => c.shareCurrentSong(),
            icon: const Icon(Icons.queue_music_rounded, size: 22),
          ),
          IconButton.filled(
            onPressed: _sendChat,
            icon: const Icon(Icons.send_rounded, size: 20),
          ),
        ],
      ),
    );
  }

  String _formatDuration(Duration duration) {
    final total = duration.inSeconds.clamp(0, 359999);
    final minutes = (total ~/ 60).toString().padLeft(2, '0');
    final seconds = (total % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  String _formatTime(DateTime time) {
    final local = time.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }
}

class UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}

Future<void> showListenTogetherEntry(BuildContext context) async {
  final controller = ListenTogetherController.instance;
  if (controller == null) {
    Toast.error('一起听尚未初始化');
    return;
  }
  await controller.init();
  if (!context.mounted) return;
  if (controller.isActive) {
    if (!context.mounted) return;
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push(MaterialPageRoute(builder: (_) => const ListenTogetherPage()));
    return;
  }
  final codeController = TextEditingController();
  var busy = false;
  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> finish(String action) async {
            Navigator.of(dialogContext).pop(action);
          }

          Future<void> join() async {
            final code = codeController.text.trim().toUpperCase();
            if (code.length != 6) {
              Toast.error('请输入 6 位房间号');
              return;
            }
            setDialogState(() => busy = true);
            final ok = await controller.joinRoom(code);
            if (!ok) {
              if (dialogContext.mounted) {
                setDialogState(() => busy = false);
                Toast.error(controller.errorMessage ?? '加入失败，请检查网络');
              }
              return;
            }
            var verified = controller.snapshot != null || controller.hostOnline;
            for (var i = 0; i < 20 && !verified; i++) {
              await Future<void>.delayed(const Duration(milliseconds: 200));
              verified = controller.snapshot != null || controller.hostOnline;
            }
            if (!verified) {
              await controller.leaveRoom();
              if (dialogContext.mounted) {
                setDialogState(() => busy = false);
                Toast.error('没有找到这个房间，请确认房间号');
              }
              return;
            }
            if (dialogContext.mounted) {
              await finish('join');
            }
          }

          Future<void> create() async {
            setDialogState(() => busy = true);
            final ok = await controller.createRoom();
            if (!dialogContext.mounted) return;
            setDialogState(() => busy = false);
            if (ok) {
              await finish('create');
            } else {
              Toast.error(controller.errorMessage ?? '创建房间失败');
            }
          }

          return AlertDialog(
            title: const Text('一起听'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('输入对方的 6 位房间号，匹配后同步播放、实时聊天。房间仅限两人。'),
                const SizedBox(height: 14),
                TextField(
                  controller: codeController,
                  autofocus: true,
                  enabled: !busy,
                  maxLength: 6,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp('[a-zA-Z0-9]')),
                    UpperCaseTextFormatter(),
                  ],
                  onSubmitted: (_) => join(),
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 6,
                  ),
                  decoration: const InputDecoration(
                    labelText: '房间号',
                    hintText: 'ABCDEF',
                    counterText: '',
                  ),
                ),
                if (busy) ...[
                  const SizedBox(height: 10),
                  const LinearProgressIndicator(),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: busy
                    ? null
                    : () => Navigator.of(dialogContext).pop(),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: busy ? null : create,
                child: const Text('创建房间'),
              ),
              FilledButton(
                onPressed: busy ? null : join,
                child: const Text('加入'),
              ),
            ],
          );
        },
      );
    },
  );
  codeController.dispose();
  if (result != null && context.mounted) {
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push(MaterialPageRoute(builder: (_) => const ListenTogetherPage()));
  }
}
