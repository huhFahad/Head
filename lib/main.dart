// lib/main.dart

import 'dart:async';
import 'package:flutter/material.dart';
// import 'package:flutter/foundation.dart';
import 'package:head/services/tts_service.dart';
import 'package:head/services/playback_service.dart';
import 'package:head/services/jetson_link_service.dart';
import 'package:head/services/vad_input_service.dart';
import 'package:head/services/memory_service.dart';
import 'package:head/core/robot_state.dart';

void main() async {
  // if (kReleaseMode) {
  //   debugPrint = (String? message, {int? wrapWidth}) {};
  // }

  WidgetsFlutterBinding.ensureInitialized();

  debugPrint("Booting Robot Pipeline...");

  await MemoryService.instance.init();
  await TTSService.instance.init();

  // Await standard player audio context setup!
  await PlaybackService.instance.init();

  await JetsonLinkService.instance.fetchActiveMediaMarker();

  debugPrint("Robot Pipeline Active.");

  runApp(const RobotApp());
}

class RobotApp extends StatelessWidget {
  const RobotApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Robot Face',
      theme: ThemeData.dark(),
      home: const RobotFaceScreen(),
    );
  }
}

// --- THIS IS YOUR UI LAYER ---
// When you finish your Rive animations, you will drop them right here.
class RobotFaceScreen extends StatefulWidget {
  const RobotFaceScreen({super.key});

  @override
  State<RobotFaceScreen> createState() => _RobotFaceScreenState();
}

class _RobotFaceScreenState extends State<RobotFaceScreen> {
  bool _sessionClearedVisible = false;
  Timer? _sessionClearedTimer;

  @override
  void dispose() {
    _sessionClearedTimer?.cancel();
    super.dispose();
  }

  Future<void> _clearSession() async {
    MemoryService.instance.clearSession();
    TTSService.instance.cancelCurrentTurn();
    await PlaybackService.instance.resetForNewTurn();
    await JetsonLinkService.instance.cancelActiveRequest();
    await VadInputService.instance.stopListening();

    if (!mounted) return;
    setState(() {
      _sessionClearedVisible = true;
    });

    _sessionClearedTimer?.cancel();
    _sessionClearedTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(() {
        _sessionClearedVisible = false;
      });
    });

    RobotBrain.instance.setIdle();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // 1. Central Face/Activity Widget
          Center(
            child: ValueListenableBuilder<bool>(
              valueListenable: RobotBrain.instance.isMuted,
              builder: (context, isMuted, child) {
                return ValueListenableBuilder<RobotActivity>(
                  valueListenable: RobotBrain.instance.activity,
                  builder: (context, activity, child) {
                    IconData icon;
                    Color color;
                    String text;

                    if (isMuted && activity == RobotActivity.idle) {
                      icon = Icons.mic_off;
                      color = Colors.redAccent;
                      text = "Microphone Muted";
                    } else {
                      switch (activity) {
                        case RobotActivity.idle:
                          icon = Icons.face;
                          color = Colors.grey;
                          text = "Idle / Waiting";
                          break;
                        case RobotActivity.listening:
                          icon = Icons.mic;
                          color = Colors.green;
                          text = "Listening to you...";
                          break;
                        case RobotActivity.finalizing:
                          icon = Icons.hourglass_bottom;
                          color = Colors.amber;
                          text = "Wrapping up your speech...";
                          break;
                        case RobotActivity.thinking:
                          icon = Icons.memory;
                          color = Colors.orange;
                          text = "Processing on Jetson...";
                          break;
                        case RobotActivity.synthesizing:
                          icon = Icons.graphic_eq;
                          color = Colors.purple;
                          text = "Synthesizing reply...";
                          break;
                        case RobotActivity.speaking:
                          icon = Icons.volume_up;
                          color = Colors.blue;
                          text = "Speaking...";
                          break;
                      }
                    }

                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon, size: 100, color: color),
                        const SizedBox(height: 20),
                        Text(
                          text,
                          style: TextStyle(
                            fontSize: 24,
                            color: color,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),

          // 2. Control overlay in the top corner
          Positioned(
            top: 40,
            left: 20,
            right: 20,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  "Robot Controller",
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                Row(
                  children: [
                    // --- NEW SESSION BUTTON ---
                    Container(
                      margin: const EdgeInsets.only(right: 10),
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blue.withValues(alpha: 0.3),
                          foregroundColor: Colors.blueAccent,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                        onPressed: () async {
                          await _clearSession();
                        },
                        icon: const Icon(Icons.cleaning_services),
                        label: const Text("New Session"),
                      ),
                    ),

                    // --- MANUALLY MUTE TOGGLE BUTTON ---
                    ValueListenableBuilder<bool>(
                      valueListenable: RobotBrain.instance.isMuted,
                      builder: (context, isMuted, child) {
                        return Container(
                          margin: const EdgeInsets.only(right: 10),
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: isMuted
                                  ? Colors.red.withValues(alpha: 0.3)
                                  : Colors.white10,
                              foregroundColor: isMuted
                                  ? Colors.redAccent
                                  : Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                              ),
                            ),
                            onPressed: () {
                              RobotBrain.instance.isMuted.value = !isMuted;
                              if (isMuted) {
                                VadInputService.instance.startListening();
                              } else {
                                VadInputService.instance.stopListening();
                              }
                            },
                            icon: Icon(isMuted ? Icons.mic_off : Icons.mic),
                            label: Text(isMuted ? "Muted" : "Mute Mic"),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),

          Positioned(
            top: 92,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _sessionClearedVisible ? 1 : 0,
                duration: const Duration(milliseconds: 180),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.green.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.greenAccent, width: 1),
                    ),
                    child: const Text(
                      "Session cleared",
                      style: TextStyle(
                        color: Colors.greenAccent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
