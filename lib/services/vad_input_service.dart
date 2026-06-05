// lib/services/vad_input_service.dart

import 'package:flutter/foundation.dart';
import 'package:vad/vad.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:head/core/robot_state.dart';
import 'package:head/utils/audio_utils.dart';
import 'package:head/services/tts_service.dart';
import 'package:head/services/jetson_link_service.dart';

class VadInputService {
  static final VadInputService instance = VadInputService._internal();
  VadInputService._internal();

  late VadHandler _vadHandler;
  bool _isInitialized = false;
  bool _isListening = false;
  bool _speechInProgress = false;

  Future<void> init() async {
    await Permission.microphone.request();

    _vadHandler = VadHandler.create(isDebug: false);

    _vadHandler.onSpeechStart.listen((_) {
      debugPrint("🎤 Speech started");
      _speechInProgress = true;
      RobotBrain.instance.setListening();
    });

    _vadHandler.onRealSpeechStart.listen((_) {
      debugPrint("🎙️ Real speech confirmed");
    });

    _vadHandler.onSpeechEnd.listen((List<double> samples) {
      debugPrint("🛑 Speech ended. Captured ${samples.length} samples.");
      _speechInProgress = false;

      const minCaptureSeconds = 0.65;
      final captureSeconds = samples.length / 16000.0;
      if (captureSeconds < minCaptureSeconds) {
        debugPrint(
          "⚠️ Ignored short capture (${captureSeconds.toStringAsFixed(2)}s < ${minCaptureSeconds.toStringAsFixed(2)}s)",
        );
        RobotBrain.instance.setIdle();
        return;
      }

      RobotBrain.instance.setThinking();

      String b64Wav = AudioUtils.floatsToWavBase64(samples, 16000);
      TTSService.instance.resetCancellation();
      JetsonLinkService.instance.sendAudio(b64Wav);
    });

    _vadHandler.onVADMisfire.listen((_) {
      debugPrint("⚠️ VAD Misfire (audio too short)");
      _speechInProgress = false;
    });

    _isInitialized = true;
    _setupStateListeners();
  }

  void _setupStateListeners() {
    // 1. Listen to robot activity (standard mode mic management)
    RobotBrain.instance.activity.addListener(() async {
      final activity = RobotBrain.instance.activity.value;
      final isMuted = RobotBrain.instance.isMuted.value;

      if (!isMuted) {
        if (activity == RobotActivity.idle) {
          debugPrint("🔄 Robot is Idle. Turning Mic ON...");
          await startListening();
        } else if (activity == RobotActivity.thinking ||
            activity == RobotActivity.synthesizing ||
            activity == RobotActivity.speaking) {
          debugPrint(
            "🔇 Robot is active (${activity.name}). Turning Mic OFF...",
          );
          await stopListening();
        }
      }
    });

    // 2. Listen to manual Mute toggle
    RobotBrain.instance.isMuted.addListener(() async {
      final isMuted = RobotBrain.instance.isMuted.value;
      if (isMuted) {
        debugPrint("🔇 Manual Mute: Turning Mic OFF...");
        if (_speechInProgress) {
          debugPrint("⏳ Forcing current speech to end now.");
          RobotBrain.instance.setFinalizing();
        }

        await stopListening();
        RobotBrain.instance.setIdle();
      } else {
        debugPrint("🎙️ Manual Unmute: Attempting to resume Mic...");
        await startListening();
      }
    });
  }

  Future<void> startListening() async {
    if (!_isInitialized) await init();
    if (_isListening) return;

    if (RobotBrain.instance.isMuted.value) {
      debugPrint("⚠️ Mic start rejected: Manual Mute is active.");
      return;
    }

    _isListening = true;
    await _vadHandler.startListening(
      model: 'v5',
      positiveSpeechThreshold: 0.64,
      negativeSpeechThreshold: 0.42,
      frameSamples: 512,
      preSpeechPadFrames: 4,
      redemptionFrames: 30,
      endSpeechPadFrames: 4,
      minSpeechFrames: 4,
      submitUserSpeechOnPause: true,
      recordConfig: const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        bitRate: 16,
        numChannels: 1,
        echoCancel: true,
        noiseSuppress: true,
        autoGain: false,
      ),
    );
  }

  Future<void> stopListening() async {
    if (!_isListening) return;
    _isListening = false;
    await _vadHandler.stopListening();
  }
}
