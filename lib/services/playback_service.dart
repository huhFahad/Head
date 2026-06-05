// // lib/services/playback_service.dart

// import 'package:flutter/foundation.dart';
// import 'package:audioplayers/audioplayers.dart';
// import 'package:supertonic_flutter/supertonic_flutter.dart';
// import 'package:head/core/robot_state.dart';

// class PlaybackService {
//   static final PlaybackService instance = PlaybackService._internal();
//   PlaybackService._internal();

//   final TTSAudioPlayer _player = TTSAudioPlayer();

//   final Map<int, TTSResult> _queue = {};
//   int _nextPlayIdx = 0;
//   bool _isPlaying = false;
//   bool _isGenerationDone = false;
//   int _pendingSyntheses = 0;

//   // Set to 2 so the robot starts speaking immediately after the second sentence!
//   final int _prebufferLimit = 2;

//   Future<void> init() async {
//     _player.playerStateStream.listen((state) {
//       if (state == PlayerState.completed) {
//         _playNext();
//       }
//     });
//   }

//   void enqueueResult(int index, TTSResult result) {
//     debugPrint("📦 [Playback] enqueue sentence $index");
//     _queue[index] = result;
//     _checkAndPlay();
//   }

//   void onGenerationDone() {
//     debugPrint("🏁 [Playback] generation complete signaled");
//     _isGenerationDone = true;
//     _checkAndPlay();
//   }

//   void markSynthesisStarted(int index) {
//     _pendingSyntheses++;
//     debugPrint(
//       "🧪 [Playback] synthesis started for sentence $index (pending=$_pendingSyntheses)",
//     );
//     RobotBrain.instance.setSynthesizing();
//   }

//   void markSynthesisFinished(int index) {
//     if (_pendingSyntheses > 0) {
//       _pendingSyntheses--;
//     }
//     debugPrint(
//       "🧪 [Playback] synthesis finished for sentence $index (pending=$_pendingSyntheses)",
//     );
//     _checkAndPlay();
//   }

//   Future<void> resetForNewTurn() async {
//     debugPrint("🧼 [Playback] resetting queue for new turn");
//     await _player.stop();
//     _queue.clear();
//     _nextPlayIdx = 0;
//     _isPlaying = false;
//     _isGenerationDone = false;
//     _pendingSyntheses = 0;
//   }

//   void _checkAndPlay() {
//     if (_isPlaying) return;

//     if (_queue.containsKey(_nextPlayIdx)) {
//       bool meetsLimit = _queue.length >= _prebufferLimit;
//       debugPrint(
//         "⏯️ [Playback] next=$_nextPlayIdx queue=${_queue.length} prebuffer=$_prebufferLimit done=$_isGenerationDone playNow=${meetsLimit || _isGenerationDone}",
//       );
//       if (meetsLimit || _isGenerationDone) {
//         _playNext();
//       }
//     } else if (_isGenerationDone && _queue.isEmpty && _pendingSyntheses == 0) {
//       // Everything played
//       _isPlaying = false;
//       RobotBrain.instance.setIdle();
//     }
//   }

//   Future<void> _playNext() async {
//     if (_queue.containsKey(_nextPlayIdx)) {
//       _isPlaying = true;
//       RobotBrain.instance.setSpeaking();

//       final result = _queue.remove(_nextPlayIdx)!;
//       debugPrint("🔊 [Playback] playing sentence $_nextPlayIdx");
//       _nextPlayIdx++;

//       await _player.play(result);
//     } else {
//       _isPlaying = false;
//       if (_isGenerationDone && _pendingSyntheses == 0) {
//         RobotBrain.instance.setIdle();
//       }
//     }
//   }
// }

// lib/services/playback_service.dart

// lib/services/playback_service.dart

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:supertonic_flutter/supertonic_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:head/core/robot_state.dart';

// Helper class to bind text to its audio file
class QueuedSentence {
  final String filePath;
  final String text;
  QueuedSentence(this.filePath, this.text);
}

class PlaybackService {
  static final PlaybackService instance = PlaybackService._internal();
  PlaybackService._internal();

  final AudioPlayer _player = AudioPlayer();

  final Map<int, QueuedSentence> _queue = {};
  int _nextPlayIdx = 0;
  bool _isPlaying = false;
  bool _isGenerationDone = false;
  int _pendingSyntheses = 0;

  final int _prebufferLimit = 1;

  Future<void> init() async {
    await _player.setAudioContext(
      AudioContext(
        android: AudioContextAndroid(
          isSpeakerphoneOn: true,
          audioMode: AndroidAudioMode.normal,
          stayAwake: true,
          contentType: AndroidContentType.speech,
          usageType: AndroidUsageType.assistant,
          audioFocus: AndroidAudioFocus.gain,
        ),
      ),
    );

    _player.onPlayerComplete.listen((_) {
      _playNext();
    });
  }

  // --- CHANGED: Now accepts the 'text' parameter ---
  Future<void> enqueueResult(int index, TTSResult result, String text) async {
    debugPrint("📦 [Playback] enqueue sentence $index");

    final tempDir = await getTemporaryDirectory();
    final file = File('${tempDir.path}/sentence_$index.wav');
    await file.writeAsBytes(result.toWavBytes());

    _queue[index] = QueuedSentence(file.path, text);
    _checkAndPlay();
  }

  void onGenerationDone() {
    _isGenerationDone = true;
    _checkAndPlay();
  }

  void markSynthesisStarted(int index) {
    _pendingSyntheses++;
    RobotBrain.instance.setSynthesizing();
  }

  void markSynthesisFinished(int index) {
    if (_pendingSyntheses > 0) _pendingSyntheses--;
    _checkAndPlay();
  }

  Future<void> resetForNewTurn() async {
    await _player.stop();
    _queue.clear();
    _nextPlayIdx = 0;
    _isPlaying = false;
    _isGenerationDone = false;
    _pendingSyntheses = 0;
    RobotBrain.instance.currentSubtitle.value = ""; // Clear subtitle
    _cleanupTempFiles();
  }

  void _checkAndPlay() {
    if (_isPlaying) return;

    if (_queue.containsKey(_nextPlayIdx)) {
      bool meetsLimit = _queue.length >= _prebufferLimit;
      if (meetsLimit || _isGenerationDone) {
        _playNext();
      }
    } else if (_isGenerationDone && _queue.isEmpty && _pendingSyntheses == 0) {
      _isPlaying = false;
      RobotBrain.instance.setIdle();
      _cleanupTempFiles();
    }
  }

  Future<void> _playNext() async {
    if (_queue.containsKey(_nextPlayIdx)) {
      _isPlaying = true;
      RobotBrain.instance.setSpeaking();

      final item = _queue.remove(_nextPlayIdx)!;
      debugPrint("🔊 [Playback] playing sentence $_nextPlayIdx");
      _nextPlayIdx++;

      // --- NEW: Update the subtitle UI right as audio starts ---
      RobotBrain.instance.currentSubtitle.value = item.text;

      await _player.play(DeviceFileSource(item.filePath));
    } else {
      _isPlaying = false;
      if (_isGenerationDone && _pendingSyntheses == 0) {
        RobotBrain.instance.setIdle();
        _cleanupTempFiles();
      }
    }
  }

  Future<void> _cleanupTempFiles() async {
    try {
      final tempDir = await getTemporaryDirectory();
      final dir = Directory(tempDir.path);
      final entities = await dir.list().toList();
      for (var entity in entities) {
        if (entity is File &&
            entity.path.contains('sentence_') &&
            entity.path.endsWith('.wav')) {
          await entity.delete();
        }
      }
    } catch (_) {}
  }
}
