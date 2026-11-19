import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:kgka_music_hl/services/room_transport.dart';

const code = '8Y75UK';
const guestId = 'pcguest77';
const guestName = '\u5c0f\u57cb';

Future<void> main() async {
  final stamp = DateTime.now().millisecondsSinceEpoch.toString();
  final base = 'kamusic/room/$code';
  final rx = <String>[];

  final t = RoomTransport();
  final ok = await t.connect(
    url: 'wss://broker.emqx.io/mqtt',
    port: 8084,
    clientId: 'pcguest-$stamp',
    onMessage: (topic, payload) {
      final kind = topic.split('/').last;
      final type = payload['type'];
      rx.add('$kind/${type ?? ''}');
      if (kind == 'state') {
        stdout.writeln('STATE song=${payload['song']?['name']} guestId=${payload['guestId']} playing=${payload['playing']}');
      }
      if (kind == 'tick') {
        stdout.writeln('TICK posMs=${payload['posMs']} hash=${payload['hash']} playing=${payload['playing']}');
      }
      if (kind == 'chat') {
        stdout.writeln('CHAT from=${payload['name']}: ${payload['text']}');
      }
      if (kind == 'ctl' && payload['type'] == 'pong') {
        stdout.writeln('PONG rtt~${DateTime.now().millisecondsSinceEpoch - (payload['t0'] as int)}ms');
      }
      if (kind == 'ctl' && payload['type'] == 'reject') {
        stdout.writeln('REJECT to=${payload['to']}');
      }
    },
    onConnectionChanged: (v) => stdout.writeln('conn=$v'),
  );
  if (!ok) {
    stderr.writeln('connect failed');
    exit(1);
  }
  await t.subscribe(['$base/#']);

  final now = DateTime.now().millisecondsSinceEpoch;
  t.publish('$base/presence', {'v': 1, 'type': 'presence', 'id': guestId, 'name': guestName, 'host': false, 'event': 'join', 'at': now});
  await Future<void>.delayed(const Duration(seconds: 2));
  t.publish('$base/ctl', {'v': 1, 'type': 'hello', 'from': guestId, 'at': now});
  t.publish('$base/chat', {'v': 1, 'type': 'chat', 'id': 'm1-$stamp', 'from': guestId, 'name': guestName, 'text': '\u4f60\u597d\uff0c\u6211\u662f\u5c0f\u57cb\uff0c\u542c\u5f97\u5230\u5417\uff1f', 'at': now});
  await Future<void>.delayed(const Duration(seconds: 4));
  t.publish('$base/chat', {'v': 1, 'type': 'chat', 'id': 'm2-$stamp', 'from': guestId, 'name': guestName, 'text': '\u8fd9\u9996\u6b4c\u597d\u542c\uff01', 'at': now + 4000});
  t.publish('$base/ctl', {'v': 1, 'type': 'ping', 'from': guestId, 't0': DateTime.now().millisecondsSinceEpoch});

  for (var i = 0; i < 3; i++) {
    await Future<void>.delayed(const Duration(seconds: 3));
    t.publish('$base/presence', {'v': 1, 'type': 'presence', 'id': guestId, 'name': guestName, 'host': false, 'event': 'beat', 'at': now});
  }

  stdout.writeln('RX kinds: ${rx.join(",")}');
  stdout.writeln('RESULT: ${rx.contains('state') && rx.contains('tick') && rx.contains('ctl') ? 'OK' : 'PARTIAL'}');
  await t.disconnect();
}
