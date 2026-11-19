import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

Future<void> main() async {
  final stamp = DateTime.now().millisecondsSinceEpoch.toString();
  final topic = 'kamusic/probe/raw/$stamp';

  final client = MqttServerClient.withPort('wss://broker.emqx.io/mqtt', 'raw-$stamp', 8084);
  client.useWebSocket = true;
  client.websocketProtocols = MqttClientConstants.protocolsSingleDefault;
  client.logging(on: false);
  client.keepAlivePeriod = 25;

  final received = <String>[];
  client.onConnected = () {
    stdout.writeln('connected');
    client.subscribe(topic, MqttQos.atLeastOnce);
    client.updates!.listen((messages) {
      for (final m in messages) {
        final p = m.payload;
        if (p is MqttPublishMessage) {
          received.add(utf8.decode(p.payload.message));
          stdout.writeln('received: ${received.last}');
        }
      }
    });
    client.publishMessage(
      topic,
      MqttQos.atLeastOnce,
      (MqttClientPayloadBuilder()..addString('{"kind":"probe"}')).payload!,
    );
  };

  final status = await client.connect();
  stdout.writeln('connect status: ${status?.state}');

  await Future<void>.delayed(const Duration(seconds: 5));
  stdout.writeln('received count: ${received.length}');
  client.disconnect();
  if (received.isEmpty) {
    exit(2);
  }
}

