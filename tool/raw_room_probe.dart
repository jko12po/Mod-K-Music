import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

const base = 'kamusic/room/8Y75UK';

Future<void> main() async {
  final stamp = DateTime.now().millisecondsSinceEpoch.toString();
  final client = MqttServerClient.withPort('wss://broker.emqx.io/mqtt', 'proberaw-$stamp', 8084);
  client.useWebSocket = true;
  client.websocketProtocols = MqttClientConstants.protocolsSingleDefault;
  client.logging(on: false);
  client.keepAlivePeriod = 25;

  client.onConnected = () {
    stdout.writeln('connected');
    client.subscribe('$base/#', MqttQos.atLeastOnce);
    client.updates!.listen((messages) {
      for (final m in messages) {
        final p = m.payload;
        if (p is MqttPublishMessage) {
          final txt = utf8.decode(p.payload.message);
          stdout.writeln('RX ${m.topic} ${txt.substring(0, txt.length > 90 ? 90 : txt.length)}');
        }
      }
    });
    final now = DateTime.now().millisecondsSinceEpoch;
    void pub(String topic, Map<String, dynamic> data) {
      client.publishMessage(topic, MqttQos.atLeastOnce,
          (MqttClientPayloadBuilder()..addString(jsonEncode(data))).payload!);
    }
    pub('$base/presence', {'v': 1, 'type': 'presence', 'id': 'rawguest9', 'name': 'RawGuest', 'host': false, 'event': 'join', 'at': now});
    pub('$base/chat', {'v': 1, 'type': 'chat', 'id': 'raw-$stamp', 'from': 'rawguest9', 'name': 'RawGuest', 'text': 'raw chat test 123', 'at': now});
    pub('$base/ctl', {'v': 1, 'type': 'hello', 'from': 'rawguest9', 'at': now});
  };

  await client.connect();
  await Future<void>.delayed(const Duration(seconds: 8));
  client.disconnect();
}
