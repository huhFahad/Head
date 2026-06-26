// robot_state.dart

import 'package:flutter/material.dart'; // Needed for TextEditingController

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
  final ValueNotifier<bool> showSubtitles = ValueNotifier(true);

  // --- NEW: Web Search Toggle ---
  final ValueNotifier<bool> webSearchEnabled = ValueNotifier(true);

  // --- NEW: Context Hint Controller ---
  final TextEditingController contextHintController = TextEditingController();

  final ValueNotifier<String> currentSubtitle = ValueNotifier("");
  final ValueNotifier<String> latencyMetric = ValueNotifier("");
  DateTime? _requestStartTime;

  void markRequestStart() {
    _requestStartTime = DateTime.now();
    latencyMetric.value = "";
  }

  void markFirstResponse() {
    if (_requestStartTime != null) {
      final diff = DateTime.now().difference(_requestStartTime!);
      final secs = diff.inMilliseconds / 1000.0;
      latencyMetric.value = "Response in ${secs.toStringAsFixed(2)}s";
      _requestStartTime = null;
    }
  }

  void setIdle() {
    activity.value = RobotActivity.idle;
    currentSubtitle.value = "";
  }

  void setListening() => activity.value = RobotActivity.listening;
  void setFinalizing() => activity.value = RobotActivity.finalizing;
  void setThinking() => activity.value = RobotActivity.thinking;
  void setSynthesizing() => activity.value = RobotActivity.synthesizing;
  void setSpeaking() => activity.value = RobotActivity.speaking;
}
