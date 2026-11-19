import 'dart:async';
import 'dart:convert';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

typedef RoomMessageHandler = void Function(
    String topic, Map<String, dynamic> payload);

class RoomTransport {
  MqttServerClient? _client;
  StreamSubscription<List<MqttReceivedMessage<MqttMessage>>>? _subscription;
  final Set<String> _topics = <String>{};
  RoomMessageHandler? _onMessage;
  bool _closing = false;

  bool get isConnected =>
      _client?.connectionStatus?.state == MqttConnectionState.connected;

  static String normalizeUrl(String raw) {
    var value = raw.trim();
    if (value.isEmpty) {
      return 'wss://broker.emqx.io/mqtt';
    }
    if (value.startsWith('ws://') || value.startsWith('wss://')) {
      return value;
    }
    if (value.startsWith('http://')) {
      return value.replaceFirst('http://', 'ws://');
    }
    if (value.startsWith('https://')) {
      return value.replaceFirst('https://', 'wss://');
    }
    if (value.contains('/')) {
      return 'wss://$value';
    }
    return 'wss://$value/mqtt';
  }

  static int inferPort(String raw, int fallback) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return fallback;
    }
    final uri = Uri.tryParse(normalizeUrl(trimmed));
    if (uri == null || uri.port == 0) {
      return fallback;
    }
    return uri.port;
  }

  Future<bool> connect({
    required String url,
    required int port,
    required String clientId,
    required RoomMessageHandler onMessage,
    required void Function(bool connected) onConnectionChanged,
    void Function()? onReconnected,
  }) async {
    await disconnect();
    _closing = false;
    _onMessage = onMessage;
    final uri = Uri.parse(normalizeUrl(url));
    final effectivePort = uri.hasPort && uri.port != 0 ? uri.port : port;
    final client = MqttServerClient.withPort(uri.toString(), clientId, effectivePort);
    client.useWebSocket = true;
    client.websocketProtocols = MqttClientConstants.protocolsSingleDefault;
    client.autoReconnect = true;
    client.resubscribeOnAutoReconnect = true;
    client.keepAlivePeriod = 25;
    client.connectTimeoutPeriod = 12000;
    client.logging(on: false);
    client.onConnected = () => onConnectionChanged(true);
    client.onDisconnected = () => onConnectionChanged(false);
    client.onAutoReconnected = () {
      _bindUpdates();
      _resubscribe();
      onConnectionChanged(true);
      onReconnected?.call();
    };
    _client = client;
    try {
      final status = await client.connect();
      if (status?.state != MqttConnectionState.connected) {
        throw StateError('not connected');
      }
      _bindUpdates();
      return true;
    } catch (_) {
      _closing = true;
      try {
        client.disconnect();
      } catch (_) {}
      _client = null;
      return false;
    }
  }

  void _bindUpdates() {
    final client = _client;
    if (client == null) {
      return;
    }
    _subscription?.cancel();
    _subscription = client.updates?.listen((messages) {
      for (final message in messages) {
        final payload = message.payload;
        if (payload is! MqttPublishMessage) {
          continue;
        }
        try {
          final text = utf8.decode(payload.payload.message);
          final decoded = jsonDecode(text);
          if (decoded is Map) {
            _onMessage?.call(message.topic, Map<String, dynamic>.from(decoded));
          }
        } catch (_) {}
      }
    });
  }

  void _resubscribe() {
    final client = _client;
    if (client == null || !isConnected) {
      return;
    }
    for (final topic in _topics) {
      try {
        client.subscribe(topic, MqttQos.atLeastOnce);
      } catch (_) {}
    }
  }

  Future<void> subscribe(Iterable<String> topics) async {
    _topics.addAll(topics);
    _resubscribe();
  }

  void publish(String topic, Map<String, dynamic> data, {bool retain = false}) {
    final client = _client;
    if (client == null || !isConnected || _closing) {
      return;
    }
    try {
      final builder = MqttClientPayloadBuilder()..addUTF8String(jsonEncode(data));
      final payload = builder.payload;
      if (payload == null) {
        return;
      }
      client.publishMessage(topic, MqttQos.atLeastOnce, payload, retain: retain);
    } catch (_) {}
  }

  Future<void> disconnect() async {
    _closing = true;
    await _subscription?.cancel();
    _subscription = null;
    final client = _client;
    _client = null;
    if (client != null) {
      try {
        client.disconnect();
      } catch (_) {}
    }
  }
}
