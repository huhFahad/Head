// lib/services/tts_service.dart

import 'package:flutter/foundation.dart';
import 'package:head/services/playback_service.dart';

class TTSService {
  static final TTSService instance = TTSService._internal();
  TTSService._internal();

  bool _cancelRequested = false;

  Future<void> init() async {
    debugPrint("✅ TTS Wrapper Ready (Using flutter_tts)");
  }

  Future<void> synthesizeSentence(
    int index,
    String text, {
    String lang = 'en',
  }) async {
    if (_cancelRequested) return;

    // No generation time required! Instantly pass the string to the playback queue.
    PlaybackService.instance.enqueueSentence(index, text);
  }

  void cancelCurrentTurn() {
    _cancelRequested = true;
  }

  void resetCancellation() {
    _cancelRequested = false;
  }
}
