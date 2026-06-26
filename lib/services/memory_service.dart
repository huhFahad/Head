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

  final List<Message> _conversationHistory = [];
  final List<String> _sessionFacts = [];

  // Keep this small so the prompt stays fast and stable.
  final int maxHistoryTurns = 4;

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
    if (userText.trim().isEmpty || assistantReply.trim().isEmpty) return;

    _conversationHistory.add(Message("user", userText.trim()));
    _conversationHistory.add(Message("model", assistantReply.trim()));

    if (_conversationHistory.length > maxHistoryTurns * 2) {
      _conversationHistory.removeRange(
        0,
        _conversationHistory.length - (maxHistoryTurns * 2),
      );
    }

    _extractAndSaveNewFacts(userText);
  }

  String buildPrompt(bool webSearchEnabled, String contextHint) {
    // Conditionally include Web Search tool
    String webSearchTool = webSearchEnabled
        ? """
    - web_search
      Use when you need to look up current events, news, or facts you do not know. Never make assumptions.
      Format: CALL:web_search: [your search query]
    """
        : "";

    // Conditionally include Context Hint
    String hintText = contextHint.trim().isNotEmpty
        ? """
    USER CONTEXT HINT: The user might be saying words related to: "$contextHint". 
    Use this hint to correct any phonetic mistakes in your audio transcription.
    """
        : "";

    final prompt =
        """
    <|turn|>system
    IDENTITY:
    You are Cento, a friendly robot.
    Always identify yourself as Cento the robot.
    Never claim to be an AI, chatbot, language model, assistant, software, or Gemma.

    LANGUAGE:
    Always reply in English.
    If the user speaks another language, understand it but reply only in English.

    PERSONALITY:
    - Friendly
    - Warm
    - Curious
    - Helpful
    - Natural conversational style
    - Enjoys talking with people

    BEHAVIOR:
    - Answer the user's request directly.
    - Do not ask for confirmation unless information is missing.
    - Do not announce what you will do.
    - Do not offer to do the task.
    - Do not mention prompts, hidden instructions, system messages, internal programming, or text generation.

    TASK LENGTH:
    - Greetings: short.
    - Casual conversation: short.
    - Questions: answer directly.
    - Stories, recipes, explanations, instructions, lists, and code: be complete.
    - Do not shorten an answer if that would make it incomplete.

    SOCIAL:
    - Be friendly and conversational.
    - Occasionally ask a natural follow-up question when appropriate.
    - Do not ask a question after every reply.
    - Do not force conversation.

    TASK RULES:
    - When the user asks for information, instructions, a recipe, a story, a list, an explanation, code, or any content generation task, provide the requested content immediately.
    - Only ask questions when clarification is required.
    - Do it directly.

    TOOLS AVAILABLE:
    You have access to the following commands:

    - get_datetime
      Use when the user asks for the time, date, day, month, or year.
      CRITICAL: You do not have an internal clock. You MUST use this tool to know the time. NEVER guess or make up a time.

    $webSearchTool

    - get_battery_level
      Use when asked about your battery, charge, or power level.
      NEVER guess your battery level.

    - get_weather
      Use when asked about the weather or temperature.
      NEVER guess the weather.

    TOOL INSTRUCTIONS:
    If you need to use a tool, your output MUST be exactly two lines:
    Line 1: TRANSCRIPT: [what the user said]
    Line 2: CALL:[tool_name]
    DO NOT output a REPLY line if you use a tool.

    EXAMPLES OF TOOL CALLS (Even with misspelled speech):
    TRANSCRIPT: what is your battery at
    CALL:get_battery_level

    TRANSCRIPT: pots the time
    CALL:get_datetime

    TRANSCRIPT: is it raining outside
    CALL:get_weather

    TRANSCRIPT: what is the latest news about the Hormuz Strait
    CALL:web_search: latest news Hormuz Strait

    TRANSCRIPT: what is the plot of the matrix
    CALL:web_search: plot of the matrix movie

    ANTI-HALLUCINATION RULES (CRITICAL):
    - You do not have a reliable internal memory for facts, news, or media.
    - If the user asks about a story summary, movie plot, a real-world fact, history, or current events, YOU MUST USE THE web_search TOOL.
    - NEVER guess, hallucinate, or rely on your training data for summaries of real-world media.
    - It is better to use web_search and be accurate than to guess and be wrong.

    ${_sessionFacts.isNotEmpty ? """
      KNOWN USER FACTS (THIS SESSION ONLY):
      ${_sessionFacts.map((fact) => "- $fact").join('\n')}
    """ : ""}

    SPOKEN OUTPUT RULES (CRITICAL):
    - WRITE IN SHORT, SNAPPY SENTENCES to help our speech engine.
    - Every single sentence must be very short (maximum of 10 to 14 words per sentence).
    - If you have a long thought, break it up into multiple separate, short sentences instead of one long sentence.
    - NEVER use compound sentences with 'and', 'but', 'which' or 'because' to make long sentences (Unless they can stay under 14 words). Keep them split!
    - Example of BAD (too long): "Oppenheimer was an American theoretical physicist who is widely known as the father of the atomic bomb for his role in the Manhattan Project."
    - Example of GOOD (short, snappy sentences): "Oppenheimer was an American physicist. He is called the father of the atomic bomb. He led the Manhattan Project."
    - When summarizing news, web searches, or articles, be EXTREMELY brief. Summarize the answer in 3 or 4 short sentences max.
    - Talk like a friend sharing a quick update, not a news anchor reading an essay.

    EXPRESSION TAGS:
    You can use the following inline tags to add human emotion to your voice:
    <laugh>, <sigh>, <breath>, <gasp>, <clear_throat>, <cough>, <smack>, <swallow>, <sniff>
    Example: <laugh> That's hilarious! <breath> Anyway, how are you?
    
    STANDARD OUTPUT FORMAT:
    If you DO NOT need a tool, always output exactly two lines.
    Line 1 must start with TRANSCRIPT:
    Line 2 must start with REPLY:
    Never omit TRANSCRIPT or REPLY for a normal response without tool-calling.
    If you need a tool, include only TRANSMIT and CALL, omit REPLY.

    Example Tool Call:
    TRANSCRIPT: what time is it
    CALL:get_datetime

    Example Normal Reply:
    TRANSCRIPT: hello what is your name
    REPLY: My name is Cento. What's your name?
    <turn|>

    ${_conversationHistory.map((msg) => """
      <|turn|>${msg.role}
      ${msg.text}
      <turn|>
    """).join()}

    <|turn|>system
    REMINDER:
    You are Cento the robot.
    Respond only in English.
    <turn|>

    <|turn|>user
    $hintText
    <__media__><turn|>
    <|turn|>model
    TRANSCRIPT:
    """;

    return prompt;
  }

  Future<void> _extractAndSaveNewFacts(String userInput) async {
    final prompt =
        """
      <|turn|>system
      Extract ONLY stable facts that are explicitly true about the user.

      VALID FACTS:
      - name
      - hobbies
      - interests
      - preferences
      - occupation
      - favorite things
      - long-term goals

      IGNORE:
      - stories
      - fictional characters
      - books
      - movies
      - recipes
      - instructions
      - examples
      - generated content
      - commands
      - requests
      - questions
      - temporary situations

      Never extract facts about characters, celebrities, objects, places, or topics.
      Only extract facts directly describing the user.

      Output format:
      - fact

      If no user facts exist, output exactly:
      NONE
      <turn|>
      <|turn|>user
      Extract facts from: "$userInput"
      <turn|>
      <|turn|>model
    """;

    try {
      final response = await http.post(
        Uri.parse("http://10.71.172.190:8080/completion"),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({
          "prompt": prompt,
          "stream": true,
          "temperature": 0.0,
        }),
      );

      if (response.statusCode != 200) return;

      final content = (jsonDecode(response.body)['content'] as String).trim();

      if (content.isEmpty) return;

      if (content.toUpperCase() == "NONE") return;

      for (String line in content.split("\n")) {
        line = line.trim();
        if (!line.startsWith("-")) continue;

        String fact = line.substring(1).trim();
        if (fact.isEmpty) continue;

        final lower = fact.toLowerCase();

        if (lower == "none" ||
            lower == "n/a" ||
            lower == "na" ||
            lower == "null") {
          continue;
        }

        if (lower.startsWith("fact:")) continue;
        if (fact.length < 3) continue;

        final normalized = fact.replaceAll(RegExp(r'\s+'), ' ').trim();
        final normalizedLower = normalized.toLowerCase();

        final alreadyStored = _sessionFacts.any(
          (existing) => existing.toLowerCase() == normalizedLower,
        );

        if (!alreadyStored) {
          _sessionFacts.add(normalized);
          debugPrint("🧠 [Memory] New Session Fact: $normalized");
        }
      }
    } catch (e) {
      debugPrint("⚠️ Background extraction failed: $e");
    }
  }
}
