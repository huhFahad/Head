// // lib/core/sentence_splitter.dart

// class SentenceSplitter {
//   String _buffer = '';

//   List<String> processChunk(String token) {
//     _buffer += token;
//     List<String> completedSentences = [];

//     // Splits on . ? ! or newline, ensuring we keep the punctuation
//     final RegExp boundary = RegExp(r'(?<=[.!?\n])\s+');

//     final matches = boundary.allMatches(_buffer).toList();
//     if (matches.isNotEmpty) {
//       int lastMatchEnd = 0;
//       for (final match in matches) {
//         final sentence = _buffer.substring(lastMatchEnd, match.start).trim();
//         if (sentence.isNotEmpty) {
//           completedSentences.add(sentence);
//         }
//         lastMatchEnd = match.end;
//       }
//       _buffer = _buffer.substring(lastMatchEnd);
//     }

//     return completedSentences;
//   }

//   String flush() {
//     final leftover = _buffer.trim();
//     _buffer = '';
//     return leftover;
//   }
// }

// lib/core/sentence_splitter.dart

class SentenceSplitter {
  String _buffer = '';

  List<String> processChunk(String token) {
    _buffer += token;
    List<String> completedSentences = [];

    // Smarter regex: Splits on . ? ! followed by a space, ignoring abbreviations like "Mr."
    final RegExp boundary = RegExp(
      r'(?<!Mr\.|Mrs\.|Ms\.|Dr\.|Prof\.)(?<!\b[A-Z]\.)(?<=[.!?\n])\s+',
    );

    final matches = boundary.allMatches(_buffer).toList();
    if (matches.isNotEmpty) {
      int lastMatchEnd = 0;
      for (final match in matches) {
        final sentence = _buffer.substring(lastMatchEnd, match.start).trim();
        // Ignore extremely tiny strings that might glitch the TTS
        if (sentence.length > 2) {
          completedSentences.add(sentence);
        }
        lastMatchEnd = match.end;
      }
      _buffer = _buffer.substring(lastMatchEnd);
    }

    return completedSentences;
  }

  String flush() {
    final leftover = _buffer.trim();
    _buffer = '';
    return leftover.length > 2 ? leftover : '';
  }
}
