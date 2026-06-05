// // lib/services/tts_service.dart

// import 'package:flutter/foundation.dart';
// import 'package:supertonic_flutter/supertonic_flutter.dart';
// import 'package:head/services/playback_service.dart';

// class TTSService {
//   static final TTSService instance = TTSService._internal();
//   TTSService._internal();

//   final SupertonicTTS _tts = SupertonicTTS();
//   bool _isReady = false;
//   bool _cancelRequested = false;

//   Future<void> init() async {
//     await _tts.initialize();
//     _isReady = true;
//   }

//   Future<void> synthesizeSentence(
//     int index,
//     String text, {
//     String lang = 'en',
//   }) async {
//     if (!_isReady || _cancelRequested) return;

//     try {
//       PlaybackService.instance.markSynthesisStarted(index);
//       debugPrint(
//         "🎙️ [TTS] synthesize index=$index text=${text.length} chars lang=$lang",
//       );
//       debugPrint(
//         "🗣️ [TTS] text: ${text.length > 180 ? '${text.substring(0, 180)}…' : text}",
//       );
//       final result = await _tts.synthesize(
//         text,
//         language: lang,
//         voiceStyle: 'F2',
//         config: TTSConfig(speechSpeed: 1.04, denoisingSteps: 8),
//       );

//       if (!_cancelRequested) {
//         // Hand individual sentence to the playback queue
//         debugPrint("➡️ [TTS] queueing sentence $index for playback");
//         PlaybackService.instance.enqueueResult(index, result);
//       }
//     } catch (e) {
//       debugPrint("⚠️ TTS failed: $e");
//     } finally {
//       PlaybackService.instance.markSynthesisFinished(index);
//     }
//   }

//   void cancelCurrentTurn() {
//     _cancelRequested = true;
//   }

//   void resetCancellation() {
//     _cancelRequested = false;
//   }
// }

// lib/services/tts_service.dart

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supertonic_flutter/supertonic_flutter.dart';
import 'package:head/services/playback_service.dart';

class TTSService {
  static final TTSService instance = TTSService._internal();
  TTSService._internal();

  final SupertonicTTS _tts = SupertonicTTS();
  bool _isReady = false;
  bool _cancelRequested = false;

  // A lock to prevent Supertonic from crashing/starving the CPU by running multiple inferences at once
  Future<void>? _activeTask;

  Future<void> init() async {
    await _tts.initialize();
    _isReady = true;
  }

  Future<void> synthesizeSentence(
    int index,
    String text, {
    String lang = 'en',
  }) async {
    if (!_isReady || _cancelRequested) return;

    // Wait for any currently running synthesis to finish before starting this one!
    while (_activeTask != null) {
      await _activeTask;
    }

    // Lock acquired
    final completer = Completer<void>();
    _activeTask = completer.future;

    try {
      PlaybackService.instance.markSynthesisStarted(index);
      debugPrint("🎙️ [TTS] synthesize index=$index text=${text.length} chars");

      final result = await _tts.synthesize(
        text,
        language: lang,
        voiceStyle: 'F2',
        config: TTSConfig(speechSpeed: 1.04, denoisingSteps: 8),
      );

      if (!_cancelRequested) {
        debugPrint("➡️ [TTS] queueing sentence $index for playback");
        // Pass the actual text to the queue along with the audio result!
        await PlaybackService.instance.enqueueResult(index, result, text);
      }
    } catch (e) {
      debugPrint("⚠️ TTS failed: $e");
    } finally {
      PlaybackService.instance.markSynthesisFinished(index);

      // Release lock so the next queued sentence can process
      completer.complete();
      _activeTask = null;
    }
  }

  void cancelCurrentTurn() {
    _cancelRequested = true;
  }

  void resetCancellation() {
    _cancelRequested = false;
  }
}
