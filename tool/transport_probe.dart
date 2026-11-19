import 'dart:async';
import 'dart:io';

import 'package:kgka_music_hl/services/room_transport.dart';

Future<void> main() async {
  final code = DateTime.now().millisecondsSinceEpoch % 900000 + 100000;
  final base = 'kamusic/probe/$code';
  final topic = '$base/sync';
  final stamp = DateTime.now().millisecondsSinceEpoch.toString();

  final hostMessages = <String>[];
  final guestMessages = <String>[];

  final host = RoomTransport();
  final guest = RoomTransport();

  final hostOk = await host.connect(
    url: 'wss://broker.emqx.io/mqtt',
    port: 8084,
    clientId: 'probe-host-$stamp',
    onMessage: (t, p) => hostMessages.add('$t ${p['kind']}'),
    onConnectionChanged: (v) => stdout.writeln('host connection: $v'),
  );
  if (!hostOk) {
    stderr.writeln('host connect failed');
    exit(1);
  }
  await host.subscribe(['$base/#']);

  final guestOk = await guest.connect(
    url: 'wss://broker.emqx.io/mqtt',
    port: 8084,
    clientId: 'probe-guest-$stamp',
    onMessage: (t, p) => guestMessages.add('$t ${p['kind']}'),
    onConnectionChanged: (v) => stdout.writeln('guest connection: $v'),
  );
  if (!guestOk) {
    stderr.writeln('guest connect failed');
    exit(1);
  }
  await guest.subscribe([topic]);

  await Future<void>.delayed(const Duration(seconds: 1));
  guest.publish(topic, {'kind': 'presence', 'from': 'guest', 'room': code});
  host.publish(topic, {'kind': 'chat', 'from': 'host', 'text': 'hello from host'}, retain: true);
  host.publish(topic, {'kind': 'state', 'from': 'host', 'room': code}, retain: true);
  guest.publish(topic, {'kind': 'control', 'from': 'guest', 'action': 'pause'});

  await Future<void>.delayed(const Duration(seconds: 4));

  stdout.writeln('HOST RX: $hostMessages');
  stdout.writeln('GUEST RX: $guestMessages');

  await guest.disconnect();
  await host.disconnect();

  if (hostMessages.length >= 2 && guestMessages.length >= 2) {
    stdout.writeln('PROBE RESULT: OK');
  } else {
    stdout.writeln('PROBE RESULT: PARTIAL');
    exit(2);
  }
}
