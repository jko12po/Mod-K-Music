import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';
import '../models/room_models.dart';
import '../services/room_transport.dart';
import 'auth_controller.dart';
import 'player_controller.dart';

enum RoomStatus { idle, connecting, connected, error }

class ListenTogetherController extends ChangeNotifier {
  ListenTogetherController({required this.player, required this.auth});

  static ListenTogetherController? _instance;

  static ListenTogetherController? get instance => _instance;

  static void install(ListenTogetherController controller) {
    _instance = controller;
  }

  static void uninstall() {
    _instance = null;
  }

  final PlayerController player;
  final AuthController auth;

  RoomStatus status = RoomStatus.idle;
  String? errorMessage;
  String? roomCode;
  bool isHost = false;
  String hostId = '';
  String hostName = '';
  bool hostOnline = false;
  String guestId = '';
  String? lastSyncError;
  String? notice;

  RoomPlaybackSnapshot? snapshot;
  final List<RoomMember> members = [];
  final List<RoomChatMessage> messages = [];
  final List<Song> sharedPlaylist = [];

  RoomTransport? _transport;
  final Map<String, RoomMember> _memberMap = {};
  final Map<String, DateTime> _memberLastSeen = {};
  final Set<String> _chatIds = {};
  final Set<String> _playlistHashes = {};
  int _playlistRev = 0;
  int _lastHostSyncRev = 0;
  Timer? _hostTickTimer;
  Timer? _hostStateTimer;
  Timer? _guestSyncTimer;
  Timer? _presenceTimer;
  Timer? _pruneTimer;
  Timer? _pingTimer;
  Timer? _joinTimeout;
  Timer? _publishDebounce;
  DateTime? _lastHostMessageAt;
  DateTime? _lastHelloAt;
  Map<String, dynamic>? _latestTick;
  int _clockOffsetMs = 0;
  int _seq = 0;
  bool _initialized = false;
  bool _disposed = false;
  bool _applyingRemote = false;
  bool _snapshotDirty = false;
  DateTime _suppressUntil = DateTime.fromMillisecondsSinceEpoch(0);
  String? _lastSeenHash;
  bool? _lastSeenPlaying;
  int _lastSeekRevision = 0;

  String _deviceId = '';
  String _nickname = '';
  String _brokerUrl = 'wss://broker.emqx.io/mqtt';
  int _brokerPort = 8084;

  String _stateTopic = '';
  String _tickTopic = '';
  String _chatTopic = '';
  String _presenceTopic = '';
  String _ctlTopic = '';
  String _playlistTopic = '';

  bool get isActive => roomCode != null && status != RoomStatus.idle;
  bool get isFull => guestId.isNotEmpty;
  String get nickname => _nickname;
  String get brokerUrl => _brokerUrl;
  int get brokerPort => _brokerPort;
  String get deviceId => _deviceId;

  List<RoomMember> get sortedMembers {
    final list = List<RoomMember>.from(members);
    list.sort((a, b) {
      if (a.isHost != b.isHost) return a.isHost ? -1 : 1;
      return a.joinedAt.compareTo(b.joinedAt);
    });
    return list;
  }

  Duration remotePosition() {
    final nowHost = DateTime.now().millisecondsSinceEpoch + _clockOffsetMs;
    final tick = _latestTick;
    if (tick != null) {
      final pos = (tick['posMs'] as num?)?.toInt() ?? 0;
      final playing = tick['playing'] == true;
      final sentAt = (tick['sentAt'] as num?)?.toInt() ?? nowHost;
      final elapsed = playing ? (nowHost - sentAt).clamp(0, 7200000) : 0;
      return Duration(milliseconds: pos + elapsed);
    }
    final snap = snapshot;
    if (snap == null) return Duration.zero;
    final sentAt = snap.sentAt?.millisecondsSinceEpoch ?? nowHost;
    final elapsed = snap.playing ? (nowHost - sentAt).clamp(0, 7200000) : 0;
    return snap.position + Duration(milliseconds: elapsed);
  }

  Future<void> init() async {
    if (_initialized) return;
    final prefs = await SharedPreferences.getInstance();
    _deviceId = prefs.getString('listenTogether.deviceId') ?? '';
    if (_deviceId.isEmpty) {
      _deviceId = _randomToken(12);
      await prefs.setString('listenTogether.deviceId', _deviceId);
    }
    _nickname = (prefs.getString('listenTogether.nickname') ?? '').trim();
    if (_nickname.isEmpty) {
      _nickname = _resolveLoginName();
    }
    _brokerUrl = prefs.getString('listenTogether.broker') ?? _brokerUrl;
    _brokerPort = prefs.getInt('listenTogether.port') ?? _brokerPort;
    _initialized = true;
    _safeNotify();
  }

  String _resolveLoginName() {
    final profile = auth.profile?.nickname;
    if (profile != null && profile.trim().isNotEmpty) return profile.trim();
    final session = auth.session?.nickname;
    if (session != null && session.trim().isNotEmpty) return session.trim();
    return '\u542c\u53cb${_deviceId.substring(max(0, _deviceId.length - 4))}';
  }

  Future<void> setNickname(String value) async {
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed == _nickname) return;
    _nickname = trimmed;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('listenTogether.nickname', trimmed);
    if (isActive) {
      _publishPresence(event: 'beat');
    }
    _safeNotify();
  }

  Future<void> setBroker(String value) async {
    final url = RoomTransport.normalizeUrl(value);
    if (url == _brokerUrl) return;
    _brokerUrl = url;
    _brokerPort = RoomTransport.inferPort(value, 8084);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('listenTogether.broker', _brokerUrl);
    await prefs.setInt('listenTogether.port', _brokerPort);
    _safeNotify();
  }

  Future<bool> createRoom() async {
    await init();
    await _resetRoom(silent: true);
    final code = _randomCode();
    roomCode = code;
    isHost = true;
    hostId = _deviceId;
    hostName = _nickname;
    hostOnline = true;
    guestId = '';
    status = RoomStatus.connecting;
    errorMessage = null;
    lastSyncError = null;
    notice = null;
    _memberMap.clear();
    _memberLastSeen.clear();
    _memberMap[_deviceId] = RoomMember(
      id: _deviceId,
      name: _nickname,
      joinedAt: DateTime.now(),
      isHost: true,
    );
    _memberLastSeen[_deviceId] = DateTime.now();
    _syncMemberList();
    _safeNotify();
    final ok = await _openTransport(code);
    if (!ok) {
      status = RoomStatus.error;
      errorMessage =
          '\u65e0\u6cd5\u8fde\u63a5\u540c\u6b65\u670d\u52a1\u5668\uff0c\u8bf7\u68c0\u67e5\u7f51\u7edc\u6216\u66f4\u6362\u670d\u52a1\u5668\u5730\u5740';
      _safeNotify();
      return false;
    }
    status = RoomStatus.connected;
    _bindHostPlayer();
    _startHostLoops();
    _publishPresence(event: 'join');
    _publishState(force: true);
    _publishTick();
    _safeNotify();
    return true;
  }

  Future<bool> joinRoom(String code) async {
    await init();
    final normalized = code.trim().toUpperCase();
    if (normalized.length != 6) {
      return false;
    }
    await _resetRoom(silent: true);
    roomCode = normalized;
    isHost = false;
    hostId = '';
    hostName = '';
    hostOnline = false;
    guestId = '';
    status = RoomStatus.connecting;
    errorMessage = null;
    lastSyncError = null;
    notice = null;
    _memberMap.clear();
    _memberLastSeen.clear();
    _memberMap[_deviceId] = RoomMember(
      id: _deviceId,
      name: _nickname,
      joinedAt: DateTime.now(),
    );
    _memberLastSeen[_deviceId] = DateTime.now();
    _syncMemberList();
    _safeNotify();
    final ok = await _openTransport(normalized);
    if (!ok) {
      status = RoomStatus.error;
      errorMessage =
          '\u65e0\u6cd5\u8fde\u63a5\u540c\u6b65\u670d\u52a1\u5668\uff0c\u8bf7\u68c0\u67e5\u7f51\u7edc\u6216\u66f4\u6362\u670d\u52a1\u5668\u5730\u5740';
      _safeNotify();
      return false;
    }
    status = RoomStatus.connected;
    _startGuestLoops();
    _publishPresence(event: 'join');
    _requestSnapshot();
    _joinTimeout?.cancel();
    _joinTimeout = Timer(const Duration(seconds: 8), () {
      if (!isActive || isHost || _disposed) return;
      if (snapshot == null && !hostOnline) {
        notice =
            '\u623f\u95f4\u4e0d\u5b58\u5728\u3001\u623f\u4e3b\u4e0d\u5728\u7ebf\u6216\u623f\u95f4\u5df2\u6ee1';
        unawaited(_resetRoom());
      }
    });
    _safeNotify();
    return true;
  }

  Future<void> leaveRoom() async {
    if (roomCode == null) return;
    _publishPresence(event: 'leave');
    if (isHost) {
      _transport?.publish(_ctlTopic, {
        'v': 1,
        'type': 'dissolve',
        'from': _deviceId,
        'at': DateTime.now().millisecondsSinceEpoch,
      });
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    notice = null;
    await _resetRoom();
  }

  Future<void> sendChat(String text) async {
    final value = text.trim();
    if (value.isEmpty || !isActive || status != RoomStatus.connected) return;
    final message = RoomChatMessage(
      id: '${_deviceId}_${DateTime.now().microsecondsSinceEpoch}',
      senderId: _deviceId,
      senderName: _nickname,
      text: value.length > 500 ? value.substring(0, 500) : value,
      sentAt: DateTime.now(),
    );
    _chatIds.add(message.id);
    _appendMessage(message);
    _transport?.publish(_chatTopic, message.toJson());
  }

  /// 双向切歌：房主直接播放，房客发请求由房主代播后自动同步。
  Future<void> requestPlaySong(Song song, {List<Song>? queue}) async {
    if (!isActive || status != RoomStatus.connected) return;
    if (isHost) {
      await player.playSong(song, queue: queue, userInitiated: true);
      return;
    }
    _transport?.publish(_ctlTopic, {
      'v': 1,
      'type': 'request_play',
      'from': _deviceId,
      'song': song.toCache(),
      if (queue != null && queue.isNotEmpty)
        'queue': queue.map((s) => s.toCache()).toList(),
      'at': DateTime.now().millisecondsSinceEpoch,
    });
    notice = '已请求播放《${song.title}》，等房主确认';
    _safeNotify();
  }

  /// 上一首/下一首：房客的请求转给房主执行，效果双方同步切歌。
  Future<void> requestSkip({bool forward = true}) async {
    if (!isActive || status != RoomStatus.connected) return;
    if (isHost) {
      if (forward) {
        await player.next();
      } else {
        await player.previous();
      }
      return;
    }
    _transport?.publish(_ctlTopic, {
      'v': 1,
      'type': 'request_skip',
      'from': _deviceId,
      'forward': forward,
      'at': DateTime.now().millisecondsSinceEpoch,
    });
    notice = '已请求${forward ? '下一首' : '上一首'}';
    _safeNotify();
  }

  /// 分享正在播放的歌到聊天（双方都可用）。
  Future<void> shareCurrentSong() async {
    final song = player.currentSong;
    if (song == null) {
      notice = '当前没有正在播放的歌曲';
      _safeNotify();
      return;
    }
    await shareSong(song);
  }

  /// 以歌曲卡片形式把歌分享到房间聊天。
  Future<void> shareSong(Song song) async {
    if (!isActive || status != RoomStatus.connected) return;
    final message = RoomChatMessage(
      id: '${_deviceId}_${DateTime.now().microsecondsSinceEpoch}',
      senderId: _deviceId,
      senderName: _nickname,
      text: '分享了歌曲《${song.title}》',
      sentAt: DateTime.now(),
      sharedSong: song,
    );
    _chatIds.add(message.id);
    _appendMessage(message);
    _transport?.publish(_chatTopic, message.toJson());
  }

  /// 点聊天里的歌曲卡片或共享歌单项：双方都能发起播放。
  Future<void> playSharedSong(Song song) async {
    List<Song>? queue;
    if (_playlistHashes.contains(song.hash) && sharedPlaylist.isNotEmpty) {
      queue = List<Song>.from(sharedPlaylist);
    }
    await requestPlaySong(song, queue: queue);
  }

  bool isSongInSharedPlaylist(Song song) => _playlistHashes.contains(song.hash);

  Future<void> addToSharedPlaylist(Song song) async {
    if (!isActive) return;
    if (!_playlistHashes.add(song.hash)) {
      notice = '已经在共享歌单里了';
      _safeNotify();
      return;
    }
    sharedPlaylist.add(song);
    _publishPlaylistEvent({
      'v': 1,
      'type': 'playlist',
      'action': 'add',
      'from': _deviceId,
      'song': song.toCache(),
      'at': DateTime.now().millisecondsSinceEpoch,
    });
    notice = '已加入共享歌单';
    _safeNotify();
  }

  Future<void> removeFromSharedPlaylist(String hash) async {
    if (!isActive || hash.isEmpty) return;
    _removeLocalSharedSong(hash);
    _publishPlaylistEvent({
      'v': 1,
      'type': 'playlist',
      'action': 'remove',
      'from': _deviceId,
      'hash': hash,
      'at': DateTime.now().millisecondsSinceEpoch,
    });
    _safeNotify();
  }

  /// 把共享歌单保存为我的歌单（需已登录酷狗账号）。
  Future<String?> saveSharedPlaylistToLocal(String name) async {
    if (sharedPlaylist.isEmpty) return '共享歌单还是空的';
    if (!auth.isLoggedIn) return '请先在 App 里登录酷狗账号';
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '歌单名不能为空';
    try {
      final created = await auth.createPlaylistWithSongs(
        trimmed,
        List<Song>.from(sharedPlaylist),
      );
      if (created == null) return auth.errorMessage ?? '创建歌单失败，请稍后再试';
      return null;
    } catch (error) {
      return '保存失败：$error';
    }
  }

  void _removeLocalSharedSong(String hash) {
    if (_playlistHashes.remove(hash)) {
      sharedPlaylist.removeWhere((song) => song.hash == hash);
    }
  }

  void _publishPlaylistEvent(Map<String, dynamic> payload) {
    _transport?.publish(_playlistTopic, payload);
    if (isHost) {
      _publishSharedPlaylistSync();
    }
  }

  /// 房主维护权威列表：每次变更后广播 retained 全量快照。
  void _publishSharedPlaylistSync() {
    if (!isHost || !isActive) return;
    _transport?.publish(_playlistTopic, {
      'v': 1,
      'type': 'playlist',
      'action': 'sync',
      'from': _deviceId,
      'rev': ++_playlistRev,
      'songs': sharedPlaylist.map((s) => s.toCache()).toList(),
      'at': DateTime.now().millisecondsSinceEpoch,
    }, retain: true);
  }

  void _handlePlaylistMessage(Map<String, dynamic> payload) {
    if (!isActive) return;
    final sender = payload['from'] as String? ?? '';
    if (sender == _deviceId) return;
    final action = payload['action'] as String? ?? '';
    switch (action) {
      case 'add':
        final song = _songFromPayload(payload['song']);
        if (song == null) return;
        if (_playlistHashes.add(song.hash)) {
          sharedPlaylist.add(song);
          _safeNotify();
        }
        if (isHost) _publishSharedPlaylistSync();
        break;
      case 'remove':
        final hash = payload['hash'] as String? ?? '';
        if (hash.isEmpty) return;
        final had = _playlistHashes.contains(hash);
        _removeLocalSharedSong(hash);
        if (had) _safeNotify();
        if (isHost) _publishSharedPlaylistSync();
        break;
      case 'sync':
        if (isHost) return;
        if (hostId.isNotEmpty && sender.isNotEmpty && sender != hostId) return;
        final rev = (payload['rev'] as num?)?.toInt() ?? 0;
        if (rev != 0 && rev <= _lastHostSyncRev) return;
        _lastHostSyncRev = rev;
        final songs = <Song>[];
        final raw = payload['songs'];
        if (raw is List) {
          for (final item in raw) {
            final song = _songFromPayload(item);
            if (song != null) songs.add(song);
          }
        }
        _playlistHashes
          ..clear()
          ..addAll(songs.map((s) => s.hash));
        sharedPlaylist
          ..clear()
          ..addAll(songs);
        _safeNotify();
        break;
      default:
        break;
    }
  }

  Song? _songFromPayload(Object? raw) {
    if (raw is! Map) return null;
    try {
      return Song.fromCache(Map<String, dynamic>.from(raw));
    } catch (_) {
      return null;
    }
  }

  Future<bool> _openTransport(String code) async {
    final transport = RoomTransport();
    _transport = transport;
    final prefix = 'kamusic/room/$code';
    _stateTopic = '$prefix/state';
    _tickTopic = '$prefix/tick';
    _chatTopic = '$prefix/chat';
    _presenceTopic = '$prefix/presence';
    _ctlTopic = '$prefix/ctl';
    _playlistTopic = '$prefix/playlist';
    final clientId =
        'kam_${_deviceId}_${DateTime.now().millisecondsSinceEpoch % 100000}';
    final ok = await transport.connect(
      url: _brokerUrl,
      port: _brokerPort,
      clientId: clientId,
      onMessage: _handleMessage,
      onConnectionChanged: (connected) {
        if (!isActive) return;
        if (connected) {
          status = RoomStatus.connected;
          _safeNotify();
        }
      },
      onReconnected: _onReconnected,
    );
    if (!ok) {
      await transport.disconnect();
      _transport = null;
      return false;
    }
    await transport.subscribe([
      _stateTopic,
      _tickTopic,
      _chatTopic,
      _presenceTopic,
      _ctlTopic,
      _playlistTopic,
    ]);
    return true;
  }

  void _onReconnected() {
    if (!isActive) return;
    status = RoomStatus.connected;
    _publishPresence(event: 'beat');
    if (isHost) {
      _publishState(force: true);
      _publishTick();
    } else {
      _requestSnapshot();
    }
    _safeNotify();
  }

  void _handleMessage(String topic, Map<String, dynamic> payload) {
    if (!isActive) return;
    final type = payload['type'];
    if (topic == _chatTopic || type == 'chat') {
      _handleChat(payload);
      return;
    }
    if (topic == _presenceTopic || type == 'presence') {
      _handlePresence(payload);
      return;
    }
    if (topic == _playlistTopic || type == 'playlist') {
      _handlePlaylistMessage(payload);
      return;
    }
    if (topic == _ctlTopic) {
      _handleControl(payload);
      return;
    }
    if (topic == _stateTopic) {
      _handleState(payload);
      return;
    }
    if (topic == _tickTopic) {
      _handleTick(payload);
    }
  }

  void _handleChat(Map<String, dynamic> payload) {
    final message = RoomChatMessage.fromJson(payload);
    if (message.text.isEmpty || message.senderId == _deviceId) return;
    if (message.id.isNotEmpty && _chatIds.contains(message.id)) return;
    if (message.id.isNotEmpty) _chatIds.add(message.id);
    _appendMessage(message);
  }

  void _handlePresence(Map<String, dynamic> payload) {
    final id = payload['id'] as String?;
    if (id == null || id.isEmpty) return;
    final event = payload['event'] as String? ?? 'beat';
    if (isHost && id != _deviceId) {
      if (guestId.isEmpty) {
        if (event == 'join') {
          guestId = id;
          _publishState();
        }
      } else if (guestId != id) {
        if (event == 'join') _rejectGuest(id);
        return;
      }
    }
    if (!isHost &&
        id != _deviceId &&
        payload['host'] != true &&
        (hostId.isEmpty || id != hostId)) {
      return;
    }
    if (event == 'leave') {
      _memberMap.remove(id);
      _memberLastSeen.remove(id);
      if (isHost && id == guestId) {
        guestId = '';
        _publishState();
      }
      _syncMemberList();
      return;
    }
    final name = (payload['name'] as String?)?.trim() ?? '';
    final at = (payload['at'] as num?)?.toInt() ?? 0;
    final existing = _memberMap[id];
    final isHostMember =
        payload['host'] == true || (hostId.isNotEmpty && id == hostId);
    _memberLastSeen[id] = DateTime.now();
    _memberMap[id] = RoomMember(
      id: id,
      name: name.isEmpty ? (existing?.name ?? '\u542c\u53cb') : name,
      joinedAt:
          existing?.joinedAt ??
          DateTime.fromMillisecondsSinceEpoch(
            at == 0 ? DateTime.now().millisecondsSinceEpoch : at,
          ),
      isHost: isHostMember,
    );
    if (isHostMember) {
      hostId = id;
      if (name.isNotEmpty) hostName = name;
      if (!isHost) hostOnline = true;
    }
    _syncMemberList();
    if (isHost && id != _deviceId && event == 'join') {
      _publishPresence(event: 'beat');
      Future<void>.delayed(const Duration(milliseconds: 350), () {
        if (!_disposed && isActive && isHost) _publishState();
      });
    }
  }

  void _handleControl(Map<String, dynamic> payload) {
    final type = payload['type'];
    if (type == 'reject') {
      if (isHost) return;
      if (payload['to'] != _deviceId) return;
      notice =
          '\u623f\u95f4\u4e0d\u5b58\u5728\u3001\u623f\u4e3b\u4e0d\u5728\u7ebf\u6216\u623f\u95f4\u5df2\u6ee1';
      unawaited(_resetRoom());
      return;
    }
    if (type == 'hello') {
      if (!isHost) return;
      final from = payload['from'] as String?;
      if (from == null || from.isEmpty) return;
      if (guestId.isEmpty) {
        guestId = from;
        _publishState();
      } else if (guestId == from) {
        _publishState();
      } else {
        _rejectGuest(from);
      }
      return;
    }
    if (type == 'ping') {
      if (isHost) {
        _transport?.publish(_ctlTopic, {
          'v': 1,
          'type': 'pong',
          'to': payload['from'],
          't0': payload['t0'],
          'th': DateTime.now().millisecondsSinceEpoch,
        });
      }
      return;
    }
    if (type == 'pong') {
      final t0 = (payload['t0'] as num?)?.toInt();
      final th = (payload['th'] as num?)?.toInt();
      if (t0 == null || th == null || isHost) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      final rtt = now - t0;
      if (rtt < 0 || rtt > 10000) return;
      final offset = th + (rtt ~/ 2) - now;
      _clockOffsetMs = ((_clockOffsetMs * 3) + offset) ~/ 4;
      return;
    }
    if (type == 'request_play') {
      if (!isHost) return;
      final song = _songFromPayload(payload['song']);
      if (song == null) return;
      List<Song>? queue;
      final rawQueue = payload['queue'];
      if (rawQueue is List && rawQueue.isNotEmpty) {
        final list = <Song>[];
        for (final item in rawQueue) {
          final itemSong = _songFromPayload(item);
          if (itemSong != null) list.add(itemSong);
        }
        if (list.isNotEmpty) queue = list;
      }
      unawaited(player.playSong(song, queue: queue, userInitiated: false));
      return;
    }
    if (type == 'request_skip') {
      if (!isHost) return;
      final forward = payload['forward'] != false;
      unawaited(forward ? player.next() : player.previous());
      return;
    }
    if (type == 'dissolve') {
      if (isHost) return;
      final from = payload['from'] as String?;
      if (from != null && hostId.isNotEmpty && from != hostId) return;
      notice =
          '\u623f\u95f4\u4e0d\u5b58\u5728\u3001\u623f\u4e3b\u4e0d\u5728\u7ebf\u6216\u623f\u95f4\u5df2\u6ee1';
      unawaited(_resetRoom());
    }
  }

  void _handleState(Map<String, dynamic> payload) {
    if (isHost) return;
    RoomPlaybackSnapshot snap;
    try {
      snap = RoomPlaybackSnapshot.fromJson(payload);
    } catch (_) {
      return;
    }
    if (snap.song == null) return;
    _joinTimeout?.cancel();
    if (snap.guestId.isNotEmpty && snap.guestId != _deviceId) {
      notice =
          '\u623f\u95f4\u4e0d\u5b58\u5728\u3001\u623f\u4e3b\u4e0d\u5728\u7ebf\u6216\u623f\u95f4\u5df2\u6ee1';
      unawaited(_resetRoom());
      return;
    }
    snapshot = snap;
    hostId = snap.hostId;
    hostName = snap.hostName;
    hostOnline = true;
    _lastHostMessageAt = DateTime.now();
    _latestTick = null;
    _safeNotify();
    unawaited(_applySnapshot(snap));
  }

  void _handleTick(Map<String, dynamic> payload) {
    if (isHost) return;
    final hash = payload['hash'] as String? ?? '';
    if (hash.isEmpty) return;
    final sender = payload['hostId'] as String?;
    if (hostId.isNotEmpty && sender != null && sender != hostId) return;
    _latestTick = payload;
    hostOnline = true;
    _joinTimeout?.cancel();
    _lastHostMessageAt = DateTime.now();
    final localHash = player.currentSong?.hash ?? '';
    if (localHash != hash) {
      _requestSnapshot();
    }
    _safeNotify();
  }

  void _requestSnapshot() {
    final now = DateTime.now();
    if (_lastHelloAt != null &&
        now.difference(_lastHelloAt!) < const Duration(seconds: 4)) {
      return;
    }
    _lastHelloAt = now;
    _transport?.publish(_ctlTopic, {
      'v': 1,
      'type': 'hello',
      'from': _deviceId,
      'at': now.millisecondsSinceEpoch,
    });
  }

  void _rejectGuest(String id) {
    _transport?.publish(_ctlTopic, {
      'v': 1,
      'type': 'reject',
      'to': id,
      'from': _deviceId,
      'at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> _applySnapshot(RoomPlaybackSnapshot snap) async {
    if (_disposed || isHost || snap.song == null) return;
    if (_applyingRemote) {
      _snapshotDirty = true;
      return;
    }
    _applyingRemote = true;
    try {
      final song = snap.song!;
      final sameSong = player.currentSong?.hash == song.hash;
      _suppressUntil = DateTime.now().add(const Duration(milliseconds: 1500));
      if (!sameSong) {
        final queue = snap.queue.isEmpty ? <Song>[song] : snap.queue;
        await player.playSong(song, queue: queue, userInitiated: false);
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      final target = remotePosition();
      if ((player.position - target).abs() >
          const Duration(milliseconds: 450)) {
        await player.seek(target);
      }
      if (snap.playing) {
        if (!player.isPlaying && !player.isPreparing) {
          await player.play();
        }
      } else if (player.isPlaying) {
        await player.pause();
      }
      lastSyncError = null;
    } catch (error) {
      lastSyncError = '\u540c\u6b65\u64ad\u653e\u5931\u8d25\uff1a`$error';
    } finally {
      _applyingRemote = false;
      _safeNotify();
      if (_snapshotDirty) {
        _snapshotDirty = false;
        final latest = snapshot;
        if (latest != null) {
          unawaited(_applySnapshot(latest));
        }
      }
    }
  }

  Future<void> _enforceSync() async {
    if (_disposed || isHost || status != RoomStatus.connected) return;
    if (DateTime.now().isBefore(_suppressUntil) || _applyingRemote) return;
    final snap = snapshot;
    if (snap?.song == null) return;
    final last = _lastHostMessageAt;
    if (last == null ||
        DateTime.now().difference(last) > const Duration(seconds: 22)) {
      if (hostOnline) {
        hostOnline = false;
        _safeNotify();
      }
      return;
    }
    final tick = _latestTick;
    final remoteHash = (tick?['hash'] as String?)?.isNotEmpty == true
        ? tick!['hash'] as String
        : snap!.song!.hash;
    if ((player.currentSong?.hash ?? '') != remoteHash) {
      _requestSnapshot();
      return;
    }
    final target = remotePosition();
    final drift = target - player.position;
    final remotePlaying =
        tick?['playing'] == true || (tick == null && snap!.playing);
    if (drift.abs() > const Duration(milliseconds: 400) &&
        !player.isPreparing) {
      _suppressUntil = DateTime.now().add(const Duration(milliseconds: 250));
      try {
        await player.seek(target);
      } catch (_) {}
      return;
    }
    if (remotePlaying) {
      if (!player.isPlaying && !player.isPreparing) {
        _suppressUntil = DateTime.now().add(const Duration(milliseconds: 250));
        try {
          await player.play();
        } catch (_) {}
      }
    } else if (player.isPlaying) {
      _suppressUntil = DateTime.now().add(const Duration(milliseconds: 250));
      try {
        await player.pause();
      } catch (_) {}
    }
  }

  void _bindHostPlayer() {
    player.removeListener(_onPlayerChanged);
    player.addListener(_onPlayerChanged);
    _lastSeenHash = player.currentSong?.hash;
    _lastSeenPlaying = player.isPlaying;
    _lastSeekRevision = player.seekRevision;
  }

  void _onPlayerChanged() {
    if (!isHost || !isActive || _disposed) return;
    final hash = player.currentSong?.hash;
    if (hash != _lastSeenHash) {
      _lastSeenHash = hash;
      _schedulePublish(full: true);
    }
    if (player.isPlaying != _lastSeenPlaying) {
      _lastSeenPlaying = player.isPlaying;
      _schedulePublish();
    }
    if (player.seekRevision != _lastSeekRevision) {
      _lastSeekRevision = player.seekRevision;
      _schedulePublish();
    }
  }

  void _schedulePublish({bool full = false}) {
    _publishDebounce?.cancel();
    if (full) {
      if (!isHost || !isActive || _disposed) return;
      _publishState();
      _publishTick();
      return;
    }
    _publishDebounce = Timer(const Duration(milliseconds: 150), () {
      if (!isHost || !isActive || _disposed) return;
      _publishTick();
    });
  }

  void _startHostLoops() {
    _hostTickTimer?.cancel();
    _hostStateTimer?.cancel();
    _presenceTimer?.cancel();
    _pruneTimer?.cancel();
    _hostTickTimer = Timer.periodic(
      const Duration(milliseconds: 2000),
      (_) => _publishTick(),
    );
    _hostStateTimer = Timer.periodic(
      const Duration(milliseconds: 18000),
      (_) => _publishState(),
    );
    _presenceTimer = Timer.periodic(
      const Duration(milliseconds: 8000),
      (_) => _publishPresence(event: 'beat'),
    );
    _pruneTimer = Timer.periodic(
      const Duration(seconds: 12),
      (_) => _pruneMembers(),
    );
  }

  void _startGuestLoops() {
    _guestSyncTimer?.cancel();
    _presenceTimer?.cancel();
    _pruneTimer?.cancel();
    _pingTimer?.cancel();
    _guestSyncTimer = Timer.periodic(
      const Duration(milliseconds: 800),
      (_) => unawaited(_enforceSync()),
    );
    _presenceTimer = Timer.periodic(
      const Duration(milliseconds: 8000),
      (_) => _publishPresence(event: 'beat'),
    );
    _pruneTimer = Timer.periodic(
      const Duration(seconds: 12),
      (_) => _pruneMembers(),
    );
    _pingTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!isActive || isHost) return;
      _transport?.publish(_ctlTopic, {
        'v': 1,
        'type': 'ping',
        'from': _deviceId,
        't0': DateTime.now().millisecondsSinceEpoch,
      });
    });
  }

  void _publishState({bool force = false}) {
    if (!isHost || !isActive) return;
    final snap = RoomPlaybackSnapshot(
      song: player.currentSong,
      queue: player.queue,
      index: player.currentIndex,
      position: player.position,
      playing: player.isPlaying,
      sentAt: DateTime.now(),
      seq: ++_seq,
      hostId: _deviceId,
      hostName: _nickname,
      guestId: guestId,
    );
    snapshot = snap;
    _transport?.publish(_stateTopic, snap.toJson(), retain: true);
  }

  void _publishTick() {
    if (!isHost || !isActive) return;
    final song = player.currentSong;
    _transport?.publish(_tickTopic, {
      'v': 1,
      'type': 'tick',
      'hostId': _deviceId,
      'hash': song?.hash ?? '',
      'posMs': player.position.inMilliseconds,
      'playing': player.isPlaying,
      'sentAt': DateTime.now().millisecondsSinceEpoch,
      'seq': ++_seq,
    });
  }

  void _publishPresence({String event = 'beat'}) {
    if (!isActive) return;
    _transport?.publish(_presenceTopic, {
      'v': 1,
      'type': 'presence',
      'id': _deviceId,
      'name': _nickname,
      'event': event,
      'host': isHost,
      'at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  void _pruneMembers() {
    if (!isActive) return;
    final cutoff = DateTime.now().subtract(const Duration(seconds: 40));
    final removed = <String>[];
    _memberMap.removeWhere((id, member) {
      if (id == _deviceId) return false;
      final seen = _memberLastSeen[id];
      final stale = seen == null || seen.isBefore(cutoff);
      if (stale) removed.add(id);
      return stale;
    });
    _memberLastSeen.removeWhere(
      (id, seen) => id != _deviceId && seen.isBefore(cutoff),
    );
    if (isHost && removed.contains(guestId)) {
      guestId = '';
      _publishState();
    }
    _syncMemberList();
  }

  void _syncMemberList() {
    members
      ..clear()
      ..addAll(_memberMap.values);
    _safeNotify();
  }

  void _appendMessage(RoomChatMessage message) {
    messages.add(message);
    if (messages.length > 200) {
      messages.removeRange(0, messages.length - 200);
    }
    _safeNotify();
  }

  Future<void> _resetRoom({bool silent = false}) async {
    _hostTickTimer?.cancel();
    _hostStateTimer?.cancel();
    _guestSyncTimer?.cancel();
    _presenceTimer?.cancel();
    _pruneTimer?.cancel();
    _pingTimer?.cancel();
    _joinTimeout?.cancel();
    _publishDebounce?.cancel();
    player.removeListener(_onPlayerChanged);
    final transport = _transport;
    _transport = null;
    if (transport != null) {
      await transport.disconnect();
    }
    roomCode = null;
    isHost = false;
    hostId = '';
    hostName = '';
    hostOnline = false;
    guestId = '';
    status = RoomStatus.idle;
    errorMessage = null;
    lastSyncError = null;
    snapshot = null;
    messages.clear();
    _chatIds.clear();
    sharedPlaylist.clear();
    _playlistHashes.clear();
    _playlistRev = 0;
    _lastHostSyncRev = 0;
    members.clear();
    _memberMap.clear();
    _memberLastSeen.clear();
    _latestTick = null;
    _lastHostMessageAt = null;
    _lastHelloAt = null;
    _clockOffsetMs = 0;
    _applyingRemote = false;
    _snapshotDirty = false;
    if (!silent) _safeNotify();
  }

  void _safeNotify() {
    if (_disposed) return;
    notifyListeners();
  }

  static const _codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  String _randomCode() {
    final random = Random.secure();
    return List.generate(
      6,
      (_) => _codeAlphabet[random.nextInt(_codeAlphabet.length)],
    ).join();
  }

  String _randomToken(int length) {
    final random = Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(
      length,
      (_) => chars[random.nextInt(chars.length)],
    ).join();
  }

  @override
  void dispose() {
    if (isActive) {
      unawaited(leaveRoom());
    } else {
      unawaited(_resetRoom(silent: true));
    }
    _disposed = true;
    super.dispose();
  }
}
