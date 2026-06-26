// lib/main.dart

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:head/services/playback_service.dart';
import 'package:head/services/jetson_link_service.dart';
import 'package:head/services/vad_input_service.dart';
import 'package:head/services/memory_service.dart';
import 'package:head/core/robot_state.dart';

bool RELEASE = false;

void main() async {
  if (kReleaseMode && RELEASE) {
    debugPrint = (String? message, {int? wrapWidth}) {};
  }

  WidgetsFlutterBinding.ensureInitialized();

  debugPrint("Booting Robot Pipeline...");

  await MemoryService.instance.init();
  await PlaybackService.instance.init();
  await JetsonLinkService.instance.fetchActiveMediaMarker();

  JetsonLinkService.instance.connectWebSocket();

  await VadInputService.instance.startListening();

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

  void _showMemoryDialog(BuildContext context) {
    final facts = MemoryService.instance.currentFacts;

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: Colors.grey[900],
          title: const Row(
            children: [
              Icon(Icons.memory, color: Colors.orange),
              SizedBox(width: 10),
              Text("Session Memory", style: TextStyle(color: Colors.white)),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: facts.isEmpty
                ? const Text(
                    "No facts learned yet this session.",
                    style: TextStyle(color: Colors.white70),
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: facts.length,
                    itemBuilder: (context, index) {
                      return ListTile(
                        leading: const Icon(
                          Icons.check,
                          color: Colors.greenAccent,
                          size: 20,
                        ),
                        title: Text(
                          facts[index],
                          style: const TextStyle(color: Colors.white),
                        ),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text(
                "Close",
                style: TextStyle(color: Colors.blueAccent),
              ),
            ),
          ],
        );
      },
    );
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
                // --- Long Press to open memory ---
                GestureDetector(
                  onLongPress: () => _showMemoryDialog(context),
                  child: Container(
                    padding: const EdgeInsets.all(8.0),
                    color: Colors
                        .transparent, // Ensures the whole area is clickable
                    child: const Text(
                      "Robot Controller",
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),

                Row(
                  children: [
                    // --- WEB SEARCH TOGGLE ---
                    Container(
                      margin: const EdgeInsets.only(right: 10),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white10,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.travel_explore,
                            color: Colors.cyanAccent,
                            size: 20,
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            "Web Search",
                            style: TextStyle(color: Colors.white, fontSize: 14),
                          ),
                          ValueListenableBuilder<bool>(
                            valueListenable:
                                RobotBrain.instance.webSearchEnabled,
                            builder: (context, enabled, child) {
                              return Switch(
                                value: enabled,
                                activeColor: Colors.cyanAccent,
                                onChanged: (val) =>
                                    RobotBrain.instance.webSearchEnabled.value =
                                        val,
                              );
                            },
                          ),
                        ],
                      ),
                    ),

                    // Subtitles Toggle
                    ValueListenableBuilder<bool>(
                      valueListenable: RobotBrain.instance.showSubtitles,
                      builder: (context, showSubs, child) {
                        return Container(
                          margin: const EdgeInsets.only(right: 10),
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: showSubs
                                  ? Colors.white.withValues(alpha: 0.2)
                                  : Colors.white10,
                              foregroundColor: Colors.white,
                              elevation: 0,
                            ),
                            onPressed: () {
                              RobotBrain.instance.showSubtitles.value =
                                  !showSubs;
                            },
                            icon: Icon(
                              showSubs ? Icons.subtitles : Icons.subtitles_off,
                            ),
                            label: Text(showSubs ? "Subs ON" : "Subs OFF"),
                          ),
                        );
                      },
                    ),

                    // New Session
                    Container(
                      margin: const EdgeInsets.only(right: 10),
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blue.withValues(alpha: 0.3),
                          foregroundColor: Colors.blueAccent,
                          elevation: 0,
                        ),
                        onPressed: () async => await _clearSession(),
                        icon: const Icon(Icons.cleaning_services),
                        label: const Text("New Session"),
                      ),
                    ),

                    // Mute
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
            bottom: 120, // Places it just above the subtitle box
            left: MediaQuery.of(context).size.width * 0.25,
            right: MediaQuery.of(context).size.width * 0.25,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: Colors.white24),
              ),
              child: TextField(
                controller: RobotBrain.instance.contextHintController,
                style: const TextStyle(color: Colors.white, fontSize: 16),
                textAlign: TextAlign.center,
                decoration: const InputDecoration(
                  hintText:
                      "Type a hard word to help Cento hear (e.g. 'Gemma', 'Trivandrum')...",
                  hintStyle: TextStyle(color: Colors.white38),
                  border: InputBorder.none,
                ),
                onSubmitted: (_) {
                  // Hide keyboard when user presses enter
                  FocusScope.of(context).unfocus();
                },
              ),
            ),
          ),

          // 3. Subtitle Display Overlay (Bottom)
          Positioned(
            bottom: 60,
            left: 40,
            right: 40,
            child: ValueListenableBuilder<bool>(
              valueListenable: RobotBrain.instance.showSubtitles,
              builder: (context, showSubs, child) {
                if (!showSubs) return const SizedBox.shrink();

                return ValueListenableBuilder<String>(
                  valueListenable: RobotBrain.instance.currentSubtitle,
                  builder: (context, subtitle, child) {
                    return AnimatedOpacity(
                      opacity: subtitle.isNotEmpty ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 200),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 16,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          subtitle,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            height: 1.3,
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),

          // --- Latency Metric Display (Bottom Right) ---
          Positioned(
            bottom: 15,
            right: 20,
            child: ValueListenableBuilder<String>(
              valueListenable: RobotBrain.instance.latencyMetric,
              builder: (context, metric, child) {
                if (metric.isEmpty) return const SizedBox.shrink();
                return Text(
                  metric,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontStyle: FontStyle.italic,
                  ),
                );
              },
            ),
          ),

          // 4. Session Cleared Notification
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
