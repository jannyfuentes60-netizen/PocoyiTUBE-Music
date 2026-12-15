import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';

void main() {
  test('OPUS/MP3/M4A/AAC/OGG con pérdida aunque haya bitDepth', () {
    for (final format in ['opus', 'mp3', 'aac', 'ogg', 'vorbis']) {
      expect(
        AudioFormatInfo.isLosslessFormat(format, format, 16),
        isFalse,
        reason: format,
      );
    }
    expect(AudioFormatInfo.isLosslessFormat('m4a', 'aac', 16), isFalse);
    expect(AudioFormatInfo.isLosslessFormat('m4a', null, null), isFalse);
  });

  test('solo FLAC/WAV/ALAC sin pérdida', () {
    expect(AudioFormatInfo.isLosslessFormat('flac', 'flac', 16), isTrue);
    expect(AudioFormatInfo.isLosslessFormat('wav', null, 16), isTrue);
    expect(AudioFormatInfo.isLosslessFormat('m4a', 'alac', 16), isTrue);
    expect(AudioFormatInfo.isLosslessFormat('m4a', null, 16), isTrue);
  });

  test('etiqueta OPUS lleva kbps, no bits', () {
    const info = AudioFormatInfo(
      format: 'opus',
      sampleRateHz: 48000,
      bitDepth: 16,
      bitrateKbps: 160,
    );
    expect(info.qualityLabel, 'OPUS  ·  48 kHz  ·  160 kbps');
    expect(info.lossless, isFalse);
  });
}
