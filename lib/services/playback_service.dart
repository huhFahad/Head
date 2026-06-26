// lib/services/playback_service.dart

import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:head/core/robot_state.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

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
  StreamSubscription<PlayerState>? _playerStateSubscription;

  int _nextPlayIdx = 0;
  bool _isPlaying = false;
  bool _isGenerationDone = false;
  final double _speechRate = 0.8;
  double _pitch = 1.2;

  int _pendingWrites = 0;
  final int _prebufferLimit = 1;

  // ⏱️ TRUE SPOKEN LATENCY: Flag to make sure we only capture latency once per turn
  bool _firstAudioFramePlayed = false; 

  Future<void> init() async {
    final session = await AudioSession.instance;
    await session.configure(AudioSessionConfiguration.speech());
    await _player.setSpeed(_speechRate);
    await _player.setPitch(_pitch);

    _playerStateSubscription ??= _player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        _isPlaying = false;
        _playNext();
      }

      // ⏱️ TRUE SPOKEN LATENCY:
      // Stops the stopwatch only when the hardware is actively ready and playing the very first sentence!
      if (state.playing && 
          state.processingState == ProcessingState.ready && 
          !_firstAudioFramePlayed && 
          _nextPlayIdx == 1) { // _nextPlayIdx is incremented to 1 immediately inside _playNext()
        
        _firstAudioFramePlayed = true;
        RobotBrain.instance.markFirstResponse();
        debugPrint("🔊 [Latency] Physical audio rendering started on physical speaker!");
      }
    });
  }

  Future<void> setPitch(double pitch) async {
    _pitch = pitch;
    await _player.setPitch(pitch);
  }

  Future<void> enqueueAudio(
    int index,
    String text,
    Uint8List audioBytes,
  ) async {
    debugPrint("📦 [Playback] Enqueue sentence $index started");
    _pendingWrites++;

    try {
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/sentence_$index.wav');
      await file.writeAsBytes(audioBytes);
      _queue[index] = QueuedSentence(file.path, text);
    } finally {
      _pendingWrites--;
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
    _firstAudioFramePlayed = false; // ⏱️ Reset latency flag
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
    } else if (_isGenerationDone && _queue.isEmpty && _pendingWrites == 0) {
      _isPlaying = false;
      RobotBrain.instance.setIdle();
      RobotBrain.instance.currentSubtitle.value = "";
      _cleanupTempFiles();
    }
  }

  Future<void> _playNext() async {
    if (!_queue.containsKey(_nextPlayIdx)) {
      _isPlaying = false;
      if (_isGenerationDone && _pendingWrites == 0) {
        RobotBrain.instance.setIdle();
        RobotBrain.instance.currentSubtitle.value = "";
        _cleanupTempFiles();
      }
      return;
    }

    _isPlaying = true;
    RobotBrain.instance.setSpeaking();

    // ⏱️ REMOVED: markFirstResponse() was removed from here because 
    // the file hasn't been loaded into memory or rendered to the speaker yet!

    final item = _queue.remove(_nextPlayIdx)!;
    _nextPlayIdx++;

    RobotBrain.instance.currentSubtitle.value = item.text;
    debugPrint(
      "🔊 [Playback] playing sentence ${_nextPlayIdx - 1}: ${item.text}",
    );

    await _player.setFilePath(item.filePath);
    unawaited(_player.play());
  }

  void stopAndClear() {
    unawaited(_player.stop());
    _queue.clear();
    _nextPlayIdx = 0;
    _isPlaying = false;
    _isGenerationDone = false;
    _pendingWrites = 0;
    _firstAudioFramePlayed = false;
    RobotBrain.instance.setIdle();
    RobotBrain.instance.currentSubtitle.value = "";
  }

  Future<void> _cleanupTempFiles() async {
    try {
      final tempDir = await getTemporaryDirectory();
      final dir = Directory(tempDir.path);
      final entities = await dir.list().toList();
      for (final entity in entities) {
        if (entity is File &&
            entity.path.contains('sentence_') &&
            entity.path.endsWith('.wav')) {
          await entity.delete();
        }
      }
    } catch (_) {}
  }
}