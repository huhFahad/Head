// lib/core/robot_state.dart

import 'package:flutter/foundation.dart';

enum RobotActivity {
  idle,
  listening,
  finalizing,
  thinking,
  synthesizing,
  speaking,
}

class RobotBrain {
  static final RobotBrain instance = RobotBrain._internal();
  RobotBrain._internal();

  final ValueNotifier<RobotActivity> activity = ValueNotifier(
    RobotActivity.idle,
  );

  final ValueNotifier<bool> isMuted = ValueNotifier(true);
  final ValueNotifier<bool> interruptOn = ValueNotifier(false);

  final ValueNotifier<bool> showSubtitles = ValueNotifier(
    true,
  ); // Default to ON
  final ValueNotifier<String> currentSubtitle = ValueNotifier("");

  void setIdle() {
    activity.value = RobotActivity.idle;
    currentSubtitle.value = ""; // Clear subtitle when idle
  }

  void setListening() => activity.value = RobotActivity.listening;
  void setFinalizing() => activity.value = RobotActivity.finalizing;
  void setThinking() => activity.value = RobotActivity.thinking;
  void setSynthesizing() => activity.value = RobotActivity.synthesizing;
  void setSpeaking() => activity.value = RobotActivity.speaking;

  final ValueNotifier<String> userTranscript = ValueNotifier("");
  final ValueNotifier<String> agentReply = ValueNotifier("");
}
