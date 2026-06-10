// // lib/services/playback_service.dart

// import 'package:flutter/foundation.dart';
// import 'package:flutter_tts/flutter_tts.dart';
// import 'package:head/core/robot_state.dart';

// class PlaybackService {
//   static final PlaybackService instance = PlaybackService._internal();
//   PlaybackService._internal();

//   final FlutterTts _flutterTts = FlutterTts();

//   final Map<int, String> _queue = {};
//   int _nextPlayIdx = 0;
//   bool _isPlaying = false;
//   bool _isGenerationDone = false;

//   Future<void> init() async {
//     // Configure FlutterTts
//     await _flutterTts.setSharedInstance(true);
//     // await _flutterTts.setLanguage("en_US-lessac-low");
//     await _flutterTts.setSpeechRate(0.6); // Adjust for natural speed
//     await _flutterTts.setVolume(1.0);
//     await _flutterTts.setPitch(1.0);

//     // Forces OS to wait until the sentence is completely spoken before returning
//     await _flutterTts.awaitSpeakCompletion(true);
//   }

//   void enqueueSentence(int index, String text) {
//     debugPrint("📦 [Playback] enqueue text $index: $text");
//     _queue[index] = text;
//     _checkAndPlay();
//   }

//   void onGenerationDone() {
//     debugPrint("🏁 [Playback] generation complete signaled");
//     _isGenerationDone = true;
//     _checkAndPlay();
//   }

//   Future<void> resetForNewTurn() async {
//     debugPrint("🧼 [Playback] resetting queue for new turn");
//     await _flutterTts.stop();
//     _queue.clear();
//     _nextPlayIdx = 0;
//     _isPlaying = false;
//     _isGenerationDone = false;
//     RobotBrain.instance.currentSubtitle.value = "";
//   }

//   void _checkAndPlay() {
//     if (_isPlaying) return;

//     if (_queue.containsKey(_nextPlayIdx)) {
//       _playNext();
//     } else if (_isGenerationDone && _queue.isEmpty) {
//       _isPlaying = false;
//       RobotBrain.instance.setIdle();
//       RobotBrain.instance.currentSubtitle.value = "";
//     }
//   }

//   Future<void> _playNext() async {
//     if (_queue.containsKey(_nextPlayIdx)) {
//       _isPlaying = true;
//       RobotBrain.instance.setSpeaking();

//       final text = _queue.remove(_nextPlayIdx)!;
//       debugPrint("🔊 [Playback] playing sentence $_nextPlayIdx");
//       _nextPlayIdx++;

//       // Update Subtitles
//       RobotBrain.instance.currentSubtitle.value = text;

//       // Speak text! (Will pause here until audio naturally finishes)
//       await _flutterTts.speak(text);

//       _isPlaying = false;
//       _playNext(); // Recursively check for the next sentence
//     } else {
//       _isPlaying = false;
//       if (_isGenerationDone) {
//         RobotBrain.instance.setIdle();
//         RobotBrain.instance.currentSubtitle.value = "";
//       }
//     }
//   }

//   void stopAndClear() {
//     _flutterTts.stop();
//     _queue.clear();
//     _nextPlayIdx = 0;
//     _isPlaying = false;
//     _isGenerationDone = false;
//     RobotBrain.instance.setIdle();
//     RobotBrain.instance.currentSubtitle.value = "";
//   }
// }

// lib/services/playback_service.dart

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:head/core/robot_state.dart';

class PlaybackService {
  static final PlaybackService instance = PlaybackService._internal();
  PlaybackService._internal();

  final FlutterTts _flutterTts = FlutterTts();

  final Map<int, String> _queue = {};
  int _nextPlayIdx = 0;
  bool _isPlaying = false;
  bool _isGenerationDone = false;

  // --- Wait for 1 sentences to prevent network gaps ---
  final int _prebufferLimit = 1;

  Future<void> init() async {
    await _flutterTts.setSharedInstance(true);
    // await _flutterTts.setLanguage("en-US");
    await _flutterTts.setSpeechRate(0.5);
    await _flutterTts.setVolume(1.0);
    await _flutterTts.setPitch(1.2);
    _flutterTts.setStartHandler(() {
      RobotBrain.instance.markFirstResponse();
    });
    await _flutterTts.awaitSpeakCompletion(true);
  }

  void enqueueSentence(int index, String text) {
    debugPrint("📦 [Playback] enqueue text $index: $text");
    _queue[index] = text;
    _checkAndPlay();
  }

  void onGenerationDone() {
    debugPrint("🏁 [Playback] generation complete signaled");
    _isGenerationDone = true;
    _checkAndPlay();
  }

  Future<void> resetForNewTurn() async {
    await _flutterTts.stop();
    _queue.clear();
    _nextPlayIdx = 0;
    _isPlaying = false;
    _isGenerationDone = false;
    RobotBrain.instance.currentSubtitle.value = "";
  }

  void _checkAndPlay() {
    if (_isPlaying) return;

    if (_queue.containsKey(_nextPlayIdx)) {
      // Start playing if we hit the limit, OR if LLaMA is completely done,
      // OR if we already started playing (index > 0)
      bool meetsLimit = _queue.length >= _prebufferLimit;
      if (meetsLimit || _isGenerationDone || _nextPlayIdx > 0) {
        _playNext();
      }
    } else if (_isGenerationDone && _queue.isEmpty) {
      _isPlaying = false;
      RobotBrain.instance.setIdle();
      RobotBrain.instance.currentSubtitle.value = "";
    }
  }

  Future<void> _playNext() async {
    if (_queue.containsKey(_nextPlayIdx)) {
      _isPlaying = true;
      RobotBrain.instance.setSpeaking();

      final rawText = _queue.remove(_nextPlayIdx)!;
      _nextPlayIdx++;

      // --- BULLETPROOF TTS CLEANUP ---
      // 1. Remove all asterisks and markdown symbols
      var cleanText = rawText.replaceAll(RegExp(r'[*_~]'), '');
      // 2. Remove emojis (basic emoji regex range)
      cleanText = cleanText.replaceAll(RegExp(r'[\u{1F300}-\u{1F9FF}\u{2600}-\u{26FF}\u{2700}-\u{27BF}]', unicode: true), '');
      // 3. Remove periods after single-letter initials before names
      cleanText = cleanText.replaceAllMapped(
        RegExp(r'\b([A-Z])\.(?=\s+[A-Z])'),
        (match) => match.group(1)!,
      );
      
      debugPrint("🔊 [Playback] playing sentence $_nextPlayIdx: $cleanText");

      RobotBrain.instance.currentSubtitle.value = cleanText;

      await _flutterTts.speak(cleanText);

      _isPlaying = false;
      _playNext(); // Recursively play next
    } else {
      _isPlaying = false;
      if (_isGenerationDone) {
        RobotBrain.instance.setIdle();
        RobotBrain.instance.currentSubtitle.value = "";
      }
    }
  }

  void stopAndClear() {
    _flutterTts.stop();
    _queue.clear();
    _nextPlayIdx = 0;
    _isPlaying = false;
    _isGenerationDone = false;
    RobotBrain.instance.setIdle();
    RobotBrain.instance.currentSubtitle.value = "";
  }
}
