// lib/services/memory_service.dart

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class Message {
  final String role;
  final String text;
  Message(this.role, this.text);
}

class MemoryService {
  static final MemoryService instance = MemoryService._internal();
  MemoryService._internal();

  // In-memory strictly. Wiped on app restart or manual clear.
  final List<Message> _conversationHistory = [];
  final List<String> _sessionFacts = [];
  final int maxHistoryTurns = 6;

  List<String> get currentFacts => _sessionFacts;

  Future<void> init() async {
    debugPrint("🧠 [Memory] Session memory initialized in RAM.");
  }

  void clearSession() {
    _conversationHistory.clear();
    _sessionFacts.clear();
    debugPrint("🧹 [Memory] Session memory wiped clean!");
  }

  void addInteraction(String userText, String assistantReply) {
    if (userText.isEmpty || assistantReply.isEmpty) return;

    _conversationHistory.add(Message("user", userText));
    _conversationHistory.add(
      Message("model", "TRANSCRIPT: $userText\nREPLY: $assistantReply"),
    );
    if (_conversationHistory.length > maxHistoryTurns * 2) {
      _conversationHistory.removeRange(
        0,
        _conversationHistory.length - (maxHistoryTurns * 2),
      );
    }

    _extractAndSaveNewFacts(userText);
  }

  Future<String> buildPrompt() async {
    String memoryContext = "";

    if (_sessionFacts.isNotEmpty) {
      String factsList = _sessionFacts.map((f) => "- $f").join("\n");
      memoryContext =
          "\nRemembered facts about the user THIS SESSION:\n$factsList\n";
    }

    String prompt =
        "<|turn|>system\n"
        "Your name is Cento. You are a robot, nothing more or less -- do not address yourself as anything other than a robot named Cento. Keep replies concise and natural.\n"
        "$memoryContext"
        "CRITICAL RULES:\n"
        "1. Your actual response (REPLY:) must be extremely brief, MAXIMUM two sentences.\n"
        "2. ALWAYS start your response by transcribing what you heard:\n"
        "TRANSCRIPT: <transcription>\n"
        "REPLY: <response><turn|>\n";

    for (var msg in _conversationHistory) {
      prompt += "<|turn|>${msg.role}\n${msg.text}<turn|>\n";
    }

    prompt += "<|turn|>user\n<__media__><turn|>\n<|turn|>model\n";
    return prompt;
  }

  Future<void> _extractAndSaveNewFacts(String userInput) async {
    final prompt =
        "<|turn|>system\n"
        "Analyze the user's input and extract any personal facts or preferences.\n"
        "Format output strictly as a list starting with '-' (one per line). If none, respond strictly with 'NONE'.<turn|>\n"
        "<|turn|>user\nExtract facts from: \"$userInput\"<turn|>\n<|turn|>model\n";

    try {
      final response = await http.post(
        Uri.parse("http://10.71.172.190:8080/completion"),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({
          "prompt": prompt,
          "stream": false,
          "temperature": 0.0,
        }),
      );

      if (response.statusCode == 200) {
        final content = jsonDecode(response.body)['content'] as String;
        if (content.contains("NONE") || content.trim().isEmpty) return;

        for (String line in content.split("\n")) {
          line = line.trim();
          if (line.startsWith("-")) {
            String fact = line.replaceFirst("-", "").trim();
            if (fact.isNotEmpty && fact.toLowerCase() != 'none') {
              if (!_sessionFacts.contains(fact)) {
                _sessionFacts.add(fact);
                debugPrint("🧠 [Memory] New Session Fact: $fact");
              }
            }
          }
        }
      }
    } catch (e) {
      debugPrint("⚠️ Background extraction failed: $e");
    }
  }
}

// SQLITE BASED MEMORY

// import 'package:sqflite/sqflite.dart';
// import 'package:path/path.dart';
// import 'package:http/http.dart' as http;
// import 'dart:convert';

// class Message {
//   final String role;
//   final String text;
//   Message(this.role, this.text);
// }

// class MemoryService {
//   static final MemoryService instance = MemoryService._internal();
//   MemoryService._internal();

//   Database? _db;
//   final List<Message> _conversationHistory = [];
//   final int maxHistoryTurns = 6;

//   Future<void> init() async {
//     String dbPath = join(await getDatabasesPath(), 'long_term_memory.db');
//     _db = await openDatabase(
//       dbPath,
//       version: 1,
//       onCreate: (db, version) async {
//         await db.execute("""
//           CREATE TABLE user_facts (
//             id INTEGER PRIMARY KEY AUTOINCREMENT,
//             fact TEXT NOT NULL UNIQUE,
//             created_at DATETIME DEFAULT CURRENT_TIMESTAMP
//           )
//         """);
//       },
//     );
//   }

//   void addInteraction(String userText, String assistantReply) {
//     if (userText.isEmpty || assistantReply.isEmpty) return;

//     _conversationHistory.add(Message("user", userText));
//     _conversationHistory.add(
//       Message("model", "TRANSCRIPT: $userText\nREPLY: $assistantReply"),
//     );

//     if (_conversationHistory.length > maxHistoryTurns * 2) {
//       _conversationHistory.removeRange(
//         0,
//         _conversationHistory.length - (maxHistoryTurns * 2),
//       );
//     }

//     _extractAndSaveNewFacts(userText);
//   }

//   Future<String> buildPrompt() async {
//     List<String> storedFacts = await _retrieveAllFacts();
//     String memoryContext = "";

//     if (storedFacts.isNotEmpty) {
//       String factsList = storedFacts.map((f) => "- $f").join("\n");
//       memoryContext =
//           "\nRemembered facts/preferences about the user:\n$factsList\n";
//     }

//     // REMOVED "<bos>" prefix to let LLaMA's tokenizer add it natively
//     String prompt =
//         "<|turn|>system\n"
//         "You are an on-device voice assistant. Keep replies concise and natural.\n"
//         "$memoryContext"
//         "CRITICAL RULES:\n"
//         "1. Your actual response (REPLY:) must be extremely brief, MAXIMUM two sentences.\n"
//         "2. ALWAYS start your response by transcribing what you heard:\n"
//         "TRANSCRIPT: <transcription>\n"
//         "REPLY: <response><turn|>\n";

//     for (var msg in _conversationHistory) {
//       prompt += "<|turn|>${msg.role}\n${msg.text}<turn|>\n";
//     }

//     prompt += "<|turn|>user\n<__media__><turn|>\n<|turn|>model\n";
//     return prompt;
//   }

//   Future<List<String>> _retrieveAllFacts() async {
//     if (_db == null) return [];
//     final List<Map<String, dynamic>> maps = await _db!.query(
//       'user_facts',
//       orderBy: 'created_at DESC',
//       limit: 30,
//     );
//     return List<String>.from(maps.map((m) => m['fact'] as String));
//   }

//   Future<void> _saveFact(String fact) async {
//     try {
//       await _db?.insert('user_facts', {
//         'fact': fact,
//       }, conflictAlgorithm: ConflictAlgorithm.ignore);
//       debugPrint("🧠 [Memory DB] Saved fact: $fact");
//     } catch (e) {
//       debugPrint("⚠️ Failed to save fact: $e");
//     }
//   }

//   Future<void> _extractAndSaveNewFacts(String userInput) async {
//     // REMOVED "<bos>" prefix here as well
//     final prompt =
//         "<|turn|>system\n"
//         "Analyze the user's input and extract any permanent personal facts, preferences, or settings.\n"
//         "Format output strictly as a list starting with '-' (one per line). If none, respond strictly with 'NONE'.<turn|>\n"
//         "<|turn|>user\nExtract facts from: \"$userInput\"<turn|>\n<|turn|>model\n";

//     try {
//       final response = await http.post(
//         Uri.parse("http://10.71.172.190:8080/completion"),
//         headers: {"Content-Type": "application/json"},
//         body: jsonEncode({
//           "prompt": prompt,
//           "stream": false,
//           "temperature": 0.0,
//         }),
//       );

//       if (response.statusCode == 200) {
//         final content = jsonDecode(response.body)['content'] as String;
//         if (content.contains("NONE") || content.trim().isEmpty) return;

//         for (String line in content.split("\n")) {
//           line = line.trim();
//           if (line.startsWith("-")) {
//             String fact = line.replaceFirst("-", "").trim();
//             if (fact.isNotEmpty && fact.toLowerCase() != 'none') {
//               await _saveFact(fact);
//             }
//           }
//         }
//       }
//     } catch (e) {
//       debugPrint("⚠️ Background extraction failed: $e");
//     }
//   }
// }
