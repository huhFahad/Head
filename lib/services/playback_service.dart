// lib/services/playback_service.dart

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'package:head/core/robot_state.dart';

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

  // --- NEW: Track async disk writes to prevent Race Conditions ---
  int _pendingWrites = 0;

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

  Future<void> enqueueAudio(
    int index,
    String text,
    Uint8List audioBytes,
  ) async {
    debugPrint("📦 [Playback] Enqueue sentence $index started");
    _pendingWrites++; // Lock cleanup

    try {
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/sentence_$index.wav');
      await file.writeAsBytes(audioBytes);

      _queue[index] = QueuedSentence(file.path, text);
    } finally {
      _pendingWrites--; // Release lock
      _checkAndPlay();
    }
  }

  void onGenerationDone() {
    _isGenerationDone = true;
    _checkAndPlay();
  }

  Future<void> resetForNewTurn() async {
    await _player.stop();
    _queue.clear();
    _nextPlayIdx = 0;
    _isPlaying = false;
    _isGenerationDone = false;
    _pendingWrites = 0;
    RobotBrain.instance.currentSubtitle.value = "";
    _cleanupTempFiles();
  }

  void _checkAndPlay() {
    if (_isPlaying) return;

    if (_queue.containsKey(_nextPlayIdx)) {
      if (_queue.length >= _prebufferLimit ||
          _isGenerationDone ||
          _nextPlayIdx > 0) {
        _playNext();
      }
      // --- CHANGED: Ensure no async writes are pending before declaring playback done ---
    } else if (_isGenerationDone && _queue.isEmpty && _pendingWrites == 0) {
      _isPlaying = false;
      RobotBrain.instance.setIdle();
      RobotBrain.instance.currentSubtitle.value = "";
      _cleanupTempFiles();
    }
  }

  Future<void> _playNext() async {
    if (_queue.containsKey(_nextPlayIdx)) {
      _isPlaying = true;
      RobotBrain.instance.setSpeaking();

      if (_nextPlayIdx == 0) RobotBrain.instance.markFirstResponse();

      final item = _queue.remove(_nextPlayIdx)!;
      _nextPlayIdx++;

      RobotBrain.instance.currentSubtitle.value = item.text;
      await _player.play(DeviceFileSource(item.filePath));
    } else {
      _isPlaying = false;
      if (_isGenerationDone && _pendingWrites == 0) {
        RobotBrain.instance.setIdle();
        RobotBrain.instance.currentSubtitle.value = "";
        _cleanupTempFiles();
      }
    }
  }

  void stopAndClear() {
    _player.stop();
    _queue.clear();
    _nextPlayIdx = 0;
    _isPlaying = false;
    _isGenerationDone = false;
    _pendingWrites = 0;
    RobotBrain.instance.setIdle();
    RobotBrain.instance.currentSubtitle.value = "";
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
