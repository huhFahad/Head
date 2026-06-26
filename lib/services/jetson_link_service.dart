// lib/services/jetson_link_service.dart

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:head/core/robot_state.dart';
import 'package:head/services/memory_service.dart';
import 'package:head/services/playback_service.dart';

class JetsonLinkService {
  static final JetsonLinkService instance = JetsonLinkService._internal();
  JetsonLinkService._internal();

  final String serverIp = "10.71.172.190";

  // 🔑 CONSOLIDATION: Everything now runs on 8090! Port 8000 is retired.
  final String serverPort = "8090";

  String _mediaMarker = "<__media__>";
  WebSocketChannel? _channel;

  Future<void> fetchActiveMediaMarker() async {
    try {
      // Proxied props route on our combined server
      final response = await http.get(
        Uri.parse("http://$serverIp:$serverPort/props"),
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _mediaMarker = data['media_marker'] ?? "<__media__>";
      }
    } catch (e) {
      debugPrint("⚠️ Marker fetch failed. Using fallback: $_mediaMarker");
    }
  }

  void connectWebSocket() {
    final wsUrl = Uri.parse('ws://$serverIp:$serverPort/ws');
    debugPrint("🔌 Connecting to WebSocket: $wsUrl");
    _channel = WebSocketChannel.connect(wsUrl);

    _channel!.stream.listen(
      (message) {
        final data = jsonDecode(message);

        if (data['type'] == 'sentence') {
          int index = data['index'];
          String text = data['text'];
          Uint8List audioBytes = base64Decode(data['audio_b64']);
          PlaybackService.instance.enqueueAudio(index, text, audioBytes);
        } else if (data['type'] == 'transcript') {
          debugPrint("🎯 [Heard]: ${data['text']}");
          // ⏱️ Stops your UI stopwatch the millisecond the Jetson replies!
          // RobotBrain.instance.markFirstResponse();
        } else if (data['type'] == 'done') {
          PlaybackService.instance.onGenerationDone();

          String transcript = data['transcript'];
          String reply = data['reply'];
          if (reply.isNotEmpty) {
            MemoryService.instance.addInteraction(transcript, reply);
          } else {
            RobotBrain.instance.setIdle();
          }
        }
      },
      onDone: () {
        debugPrint("⚠️ WebSocket Disconnected.");
        _channel = null; // 🔑 Clear connection so it reconnects on next turn
      },
      onError: (e) {
        debugPrint("⚠️ WebSocket Error: $e");
        _channel = null; // 🔑 Clear connection so it reconnects on next turn
      },
    );
  }

  Future<void> sendAudio(String base64Wav) async {
    if (_channel == null) connectWebSocket();

    await fetchActiveMediaMarker();

    await PlaybackService.instance.resetForNewTurn();
    RobotBrain.instance.markRequestStart();

    // Pass the UI toggles to the prompt!
    String promptString = MemoryService.instance.buildPrompt(
      RobotBrain.instance.webSearchEnabled.value,
      RobotBrain.instance.contextHintController.text,
    );
    promptString = promptString.replaceAll("<__media__>", _mediaMarker);

    final payload = {
      "action": "speech_audio",
      "audio_b64": base64Wav,
      "prompt_string": promptString,
    };

    _channel!.sink.add(jsonEncode(payload));
  }

  void triggerInterrupt() {
    _channel?.sink.add(jsonEncode({"action": "interrupt"}));
  }

  Future<void> cancelActiveRequest() async {
    triggerInterrupt();
  }
}
