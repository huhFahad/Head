// lib/utils/audio_utils.dart

import 'dart:convert';
import 'dart:typed_data';

class AudioUtils {
  /// Converts a List of Float32 audio samples [-1.0, 1.0] to a standard 16-bit WAV Uint8List.
  static Uint8List createWavBytes({
    required List<double> floatSamples,
    required int sampleRate,
    int numChannels = 1,
  }) {
    final int bitsPerSample = 16;
    final int dataSize = floatSamples.length * 2; // 2 bytes per 16-bit sample
    final ByteData buffer = ByteData(44 + dataSize);
    int offset = 0;

    // --- RIFF Header ---
    for (int byte in [0x52, 0x49, 0x46, 0x46]) {
      // "RIFF"
      buffer.setUint8(offset++, byte);
    }
    buffer.setUint32(offset, 36 + dataSize, Endian.little);
    offset += 4;

    // --- WAVE Format ---
    for (int byte in [0x57, 0x41, 0x56, 0x45]) {
      // "WAVE"
      buffer.setUint8(offset++, byte);
    }
    for (int byte in [0x66, 0x6D, 0x74, 0x20]) {
      // "fmt "
      buffer.setUint8(offset++, byte);
    }
    buffer.setUint32(offset, 16, Endian.little); // Subchunk1Size (16 for PCM)
    offset += 4;
    buffer.setUint16(offset, 1, Endian.little); // AudioFormat (1 = PCM)
    offset += 2;
    buffer.setUint16(offset, numChannels, Endian.little);
    offset += 2;
    buffer.setUint32(offset, sampleRate, Endian.little);
    offset += 4;
    buffer.setUint32(
      offset,
      sampleRate * numChannels * 2,
      Endian.little,
    ); // ByteRate
    offset += 4;
    buffer.setUint16(offset, numChannels * 2, Endian.little); // BlockAlign
    offset += 2;
    buffer.setUint16(offset, bitsPerSample, Endian.little);
    offset += 2;

    // --- Data Chunk ---
    for (int byte in [0x64, 0x61, 0x74, 0x61]) {
      // "data"
      buffer.setUint8(offset++, byte);
    }
    buffer.setUint32(offset, dataSize, Endian.little);
    offset += 4;

    // --- Audio Samples (Float32 -> Int16) ---
    for (int i = 0; i < floatSamples.length; i++) {
      // Clamp to prevent clipping/overflow, then scale to 16-bit int
      int sample = (floatSamples[i].clamp(-1.0, 1.0) * 32767).round();
      buffer.setInt16(offset + i * 2, sample, Endian.little);
    }

    return buffer.buffer.asUint8List();
  }

  /// Wraps mic float frames to WAV and converts to Base64 for the Jetson.
  static String floatsToWavBase64(List<double> frames, int sampleRate) {
    Uint8List wavBytes = createWavBytes(
      floatSamples: frames,
      sampleRate: sampleRate,
    );
    return base64Encode(wavBytes);
  }
}
