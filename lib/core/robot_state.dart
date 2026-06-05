// lib/core/robot_state.dart

import 'package:flutter/foundation.dart';

enum RobotActivity {
  idle, // Waiting, mic is open
  listening, // User is actively speaking
  finalizing, // User has finished speaking, capture is closing out
  thinking, // Jetson is processing/generating response
  synthesizing, // TTS is being generated
  speaking, // TTS is actively playing audio
}

class RobotBrain {
  static final RobotBrain instance = RobotBrain._internal();
  RobotBrain._internal();

  final ValueNotifier<RobotActivity> activity = ValueNotifier(
    RobotActivity.idle,
  );

  final ValueNotifier<bool> isMuted = ValueNotifier(true);

  void setIdle() => activity.value = RobotActivity.idle;
  void setListening() => activity.value = RobotActivity.listening;
  void setFinalizing() => activity.value = RobotActivity.finalizing;
  void setThinking() => activity.value = RobotActivity.thinking;
  void setSynthesizing() => activity.value = RobotActivity.synthesizing;
  void setSpeaking() => activity.value = RobotActivity.speaking;

  final ValueNotifier<String> userTranscript = ValueNotifier("");
  final ValueNotifier<String> agentReply = ValueNotifier("");
}
