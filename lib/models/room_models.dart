import 'music_models.dart';

class RoomMember {
  RoomMember({
    required this.id,
    required this.name,
    required this.joinedAt,
    this.isHost = false,
  });

  final String id;
  final String name;
  final DateTime joinedAt;
  final bool isHost;
}

class RoomChatMessage {
  const RoomChatMessage({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.text,
    required this.sentAt,
    this.system = false,
    this.sharedSong,
  });

  final String id;
  final String senderId;
  final String senderName;
  final String text;
  final DateTime sentAt;
  final bool system;
  final Song? sharedSong;

  Map<String, dynamic> toJson() => {
    'v': 1,
    'type': 'chat',
    'id': id,
    'from': senderId,
    'name': senderName,
    'text': text,
    'at': sentAt.millisecondsSinceEpoch,
    if (sharedSong != null) 'song': sharedSong!.toCache(),
  };

  factory RoomChatMessage.fromJson(Map<String, dynamic> json) {
    Song? sharedSong;
    final rawSong = json['song'];
    if (rawSong is Map) {
      try {
        sharedSong = Song.fromCache(Map<String, dynamic>.from(rawSong));
      } catch (_) {}
    }
    return RoomChatMessage(
      id: _str(json['id']) ?? '',
      senderId: _str(json['from']) ?? '',
      senderName: _str(json['name']) ?? '鍚弸',
      text: _str(json['text']) ?? '',
      sentAt: DateTime.fromMillisecondsSinceEpoch(_int(json['at']) ?? 0),
      sharedSong: sharedSong,
    );
  }
}

class RoomPlaybackSnapshot {
  const RoomPlaybackSnapshot({
    this.song,
    this.queue = const [],
    this.index = 0,
    this.position = Duration.zero,
    this.playing = false,
    this.sentAt,
    this.seq = 0,
    this.hostId = '',
    this.hostName = '',
    this.guestId = '',
  });

  final Song? song;
  final List<Song> queue;
  final int index;
  final Duration position;
  final bool playing;
  final DateTime? sentAt;
  final int seq;
  final String hostId;
  final String hostName;
  final String guestId;

  Map<String, dynamic> toJson() => {
    'v': 1,
    'type': 'state',
    'song': song?.toCache(),
    'queue': queue.map((s) => s.toCache()).toList(),
    'index': index,
    'posMs': position.inMilliseconds,
    'playing': playing,
    'sentAt': (sentAt ?? DateTime.now()).millisecondsSinceEpoch,
    'seq': seq,
    'hostId': hostId,
    'hostName': hostName,
    'guestId': guestId,
  };

  factory RoomPlaybackSnapshot.fromJson(Map<String, dynamic> json) {
    final rawSong = json['song'];
    final rawQueue = json['queue'];
    final queue = <Song>[];
    if (rawQueue is List) {
      for (final item in rawQueue) {
        if (item is Map) {
          try {
            queue.add(Song.fromCache(Map<String, dynamic>.from(item)));
          } catch (_) {}
        }
      }
    }
    Song? song;
    if (rawSong is Map) {
      try {
        song = Song.fromCache(Map<String, dynamic>.from(rawSong));
      } catch (_) {}
    }
    return RoomPlaybackSnapshot(
      song: song,
      queue: queue,
      index: _int(json['index']) ?? 0,
      position: Duration(milliseconds: _int(json['posMs']) ?? 0),
      playing: json['playing'] == true,
      sentAt: DateTime.fromMillisecondsSinceEpoch(_int(json['sentAt']) ?? 0),
      seq: _int(json['seq']) ?? 0,
      hostId: _str(json['hostId']) ?? '',
      hostName: _str(json['hostName']) ?? '',
      guestId: _str(json['guestId']) ?? '',
    );
  }
}

String? _str(Object? value) => value is String ? value : null;

int? _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}
