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
  final String port = "8000";       // LLaMA API
  final String wsPort = "8090";     // Python WebSocket Server

  String _mediaMarker = "<__media__>";
  WebSocketChannel? _channel;

  Future<void> fetchActiveMediaMarker() async {
    try {
      final response = await http.get(Uri.parse("http://$serverIp:$port/props"));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _mediaMarker = data['media_marker'] ?? "<__media__>";
      }
    } catch (e) {
      debugPrint("⚠️ Marker fetch failed.");
    }
  }

  void connectWebSocket() {
    final wsUrl = Uri.parse('ws://$serverIp:$wsPort/ws');
    _channel = WebSocketChannel.connect(wsUrl);

    _channel!.stream.listen((message) {
      final data = jsonDecode(message);

      if (data['type'] == 'sentence') {
        int index = data['index'];
        String text = data['text'];
        Uint8List audioBytes = base64Decode(data['audio_b64']);
        PlaybackService.instance.enqueueAudio(index, text, audioBytes);
      } 
      else if (data['type'] == 'transcript') {
        debugPrint("🎯 [Heard]: ${data['text']}");
      }
      else if (data['type'] == 'done') {
        PlaybackService.instance.onGenerationDone();
        
        String transcript = data['transcript'];
        String reply = data['reply'];
        if (reply.isNotEmpty) {
          MemoryService.instance.addInteraction(transcript, reply);
        } else {
          RobotBrain.instance.setIdle();
        }
      }
    }, onDone: () {
      debugPrint("⚠️ WebSocket Disconnected.");
    }, onError: (e) {
      debugPrint("⚠️ WebSocket Error: $e");
    });
  }

  Future<void> sendAudio(String base64Wav) async {
    if (_channel == null) connectWebSocket();

    await PlaybackService.instance.resetForNewTurn();
    RobotBrain.instance.markRequestStart();

    String promptString = await MemoryService.instance.buildPrompt();
    promptString = promptString.replaceAll("<__media__>", _mediaMarker);

    final payload = {
      "action": "speech_audio",
      "audio_b64": base64Wav,
      "prompt_string": promptString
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