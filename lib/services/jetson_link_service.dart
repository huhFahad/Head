// lib/services/jetson_link_service.dart

import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:head/core/robot_state.dart';
import 'package:head/core/sentence_splitter.dart';
import 'package:head/services/tts_service.dart';
import 'package:head/services/memory_service.dart';
import 'package:head/services/playback_service.dart';

class JetsonLinkService {
  static final JetsonLinkService instance = JetsonLinkService._internal();
  JetsonLinkService._internal();

  final String serverIp = "10.71.172.190";
  final String port = "8000";

  String _mediaMarker = "<__media__>";
  http.Client? _activeClient;
  StreamSubscription? _activeSubscription;
  Timer? _generationTimeout;
  final SentenceSplitter _splitter = SentenceSplitter();
  int _sentenceIndex = 0;

  Future<void> fetchActiveMediaMarker() async {
    try {
      final response = await http.get(
        Uri.parse("http://$serverIp:$port/props"),
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        _mediaMarker = data['media_marker'] ?? "<__media__>";
      }
    } catch (e) {
      debugPrint("⚠️ Marker fetch failed, using fallback.");
    }
  }

  Future<void> sendAudio(String base64Wav) async {
    _generationTimeout?.cancel();
    _sentenceIndex = 0;
    await PlaybackService.instance.resetForNewTurn();
    _activeClient = http.Client();
    final stopwatch = Stopwatch()..start();

    String promptString = await MemoryService.instance.buildPrompt();
    promptString = promptString.replaceAll("<__media__>", _mediaMarker);

    RobotBrain.instance.markRequestStart();

    debugPrint(
      "📨 [Jetson] sendAudio prompt=${promptString.length} chars wav=${base64Wav.length} b64 chars",
    );

    final payload = {
      "prompt": {
        "prompt_string": promptString,
        "multimodal_data": [base64Wav],
      },
      "stream": false,
      "cache_prompt": false,

      "temperature": 0.2,
      "top_p": 0.8,

      "stop": ["<|turn|>"],
    };

    final request = http.Request(
      "POST",
      Uri.parse("http://$serverIp:$port/completion"),
    );
    request.headers['Content-Type'] = 'application/json';
    request.body = jsonEncode(payload);

    try {
      debugPrint("🌐 [Jetson] POST /completion -> $serverIp:$port");
      final response = await _activeClient!.send(request);
      debugPrint(
        "📡 [Jetson] status=${response.statusCode} after ${stopwatch.elapsedMilliseconds}ms",
      );
      if (response.statusCode != 200) {
        debugPrint("⚠️ [Jetson] non-200 response, returning idle");
        RobotBrain.instance.setIdle();
        _cleanup();
        return;
      }

      _generationTimeout = Timer(const Duration(seconds: 90), () {
        debugPrint("⏰ Jetson response timeout; returning to idle.");
        RobotBrain.instance.setIdle();
        _cleanup();
      });

      bool replyStarted = false;
      String tokenBuffer = "";
      String assistantReply = "";
      String transcriptText = "";
      final StringBuffer rawResponse = StringBuffer();

      _activeSubscription = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
            (line) {
              rawResponse.writeln(line);
              final trimmed = line.trim();
              if (trimmed.isEmpty) return;
              debugPrint(
                "📥 [Jetson] line(${trimmed.length}): ${trimmed.length > 180 ? '${trimmed.substring(0, 180)}…' : trimmed}",
              );

              try {
                final payloadText = trimmed.startsWith("data: ")
                    ? trimmed.substring(6).trim()
                    : trimmed;
                final decoded = jsonDecode(payloadText);
                final token = decoded is Map<String, dynamic>
                    ? (decoded['content'] ?? decoded['text'])
                    : decoded;
                final tokenString = token?.toString();
                if (tokenString == null || tokenString.isEmpty) return;

                tokenBuffer += tokenString;
                debugPrint(
                  "🧩 [Jetson] buffers token=${tokenBuffer.length} reply=${assistantReply.length}",
                );

                if (!replyStarted) {
                  final lowerBuffer = tokenBuffer.toLowerCase();
                  if (lowerBuffer.contains("reply:")) {
                    replyStarted = true;
                    final splitIdx = lowerBuffer.indexOf("reply:");
                    transcriptText = tokenBuffer
                        .substring(0, splitIdx)
                        .replaceAll(
                          RegExp(r'transcript:', caseSensitive: false),
                          '',
                        )
                        .trim();
                    final rawReply = tokenBuffer.substring(splitIdx + 6);
                    assistantReply = rawReply;
                    debugPrint("🎯 [Jetson] transcript: $transcriptText");
                    debugPrint(
                      "🗣️ [Jetson] reply started: ${rawReply.length > 180 ? '${rawReply.substring(0, 180)}…' : rawReply}",
                    );
                    _dispatchChunk(rawReply);
                  }
                } else {
                  assistantReply += tokenString;
                  debugPrint(
                    "🗣️ [Jetson] reply token: ${tokenString.length > 180 ? '${tokenString.substring(0, 180)}…' : tokenString}",
                  );
                  _dispatchChunk(tokenString);
                }
              } catch (e) {
                debugPrint("⚠️ [Jetson] parse error: $e");
              }
            },
            onDone: () {
              debugPrint(
                "✅ [Jetson] stream done after ${stopwatch.elapsedMilliseconds}ms",
              );
              // debugPrint("🧾 [Jetson] raw response start");
              // debugPrint(rawResponse.toString());
              // debugPrint("🧾 [Jetson] raw response end");
              _generationTimeout?.cancel();
              String finalSentence = _splitter.flush();
              if (finalSentence.isNotEmpty) {
                debugPrint("🧾 [Jetson] flush sentence: $finalSentence");
                TTSService.instance.synthesizeSentence(
                  _sentenceIndex,
                  finalSentence,
                );
              }

              // Tell the queue LLaMA is done
              debugPrint("🏁 [Jetson] generation done -> playback queue");
              PlaybackService.instance.onGenerationDone();

              final cleanReply = assistantReply.trim();
              if (cleanReply.isNotEmpty) {
                debugPrint(
                  "💾 [Jetson] save interaction transcript=${transcriptText.length} reply=${cleanReply.length}",
                );
                MemoryService.instance.addInteraction(
                  transcriptText,
                  cleanReply,
                );
              } else {
                debugPrint("ℹ️ [Jetson] empty reply -> idle");
                RobotBrain.instance.setIdle();
              }
              _cleanup();
            },
            onError: (e) {
              debugPrint("⚠️ [Jetson] stream error: $e");
              _generationTimeout?.cancel();
              RobotBrain.instance.setIdle();
              _cleanup();
            },
          );
    } catch (e) {
      debugPrint("⚠️ [Jetson] request failed before stream: $e");
      _generationTimeout?.cancel();
      RobotBrain.instance.setIdle();
      _cleanup();
    }
  }

  void _dispatchChunk(String token) {
    List<String> readySentences = _splitter.processChunk(token);
    if (readySentences.isNotEmpty) {
      debugPrint("✂️ [Jetson] sentences ready: ${readySentences.length}");
    }
    for (String sentence in readySentences) {
      debugPrint("➡️ [Jetson] queue sentence $_sentenceIndex: $sentence");
      TTSService.instance.synthesizeSentence(_sentenceIndex, sentence);
      _sentenceIndex++;
    }
  }

  void _cleanup() {
    _generationTimeout?.cancel();
    _generationTimeout = null;
    _activeSubscription?.cancel();
    _activeClient?.close();
    _activeSubscription = null;
    _activeClient = null;
  }

  Future<void> cancelActiveRequest() async {
    debugPrint("🧹 [Jetson] cancelActiveRequest()");
    _cleanup();
    _sentenceIndex = 0;
  }
}
