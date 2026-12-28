import 'dart:math' as math;
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';

class ArcadeAudio {
  static final AudioPlayer _player = AudioPlayer()
    ..setReleaseMode(ReleaseMode.stop);

  static Uint8List _makeTone(List<double> freqs, double noteSec, double vol) {
    const int rate = 22050;
    final int samplesPerNote = (rate * noteSec).round();
    final int totalSamples = samplesPerNote * freqs.length;
    final int dataBytes = totalSamples * 2;
    final ByteData b = ByteData(44 + dataBytes);

    void str(int o, String s) {
      for (int i = 0; i < s.length; i++) {
        b.setUint8(o + i, s.codeUnitAt(i));
      }
    }

    str(0, 'RIFF');
    b.setUint32(4, 36 + dataBytes, Endian.little);
    str(8, 'WAVEfmt ');
    b.setUint32(16, 16, Endian.little);
    b.setUint16(20, 1, Endian.little);
    b.setUint16(22, 1, Endian.little);
    b.setUint32(24, rate, Endian.little);
    b.setUint32(28, rate * 2, Endian.little);
    b.setUint16(32, 2, Endian.little);
    b.setUint16(34, 16, Endian.little);
    str(36, 'data');
    b.setUint32(40, dataBytes, Endian.little);

    int offset = 44;
    for (int n = 0; n < freqs.length; n++) {
      final double f = freqs[n];
      for (int i = 0; i < samplesPerNote; i++) {
        final double env = 1.0 - (i / samplesPerNote);
        final double val = math.sin(2 * math.pi * f * (i / rate)) * env * vol;
        b.setInt16(offset, (val * 32767).round().clamp(-32768, 32767), Endian.little);
        offset += 2;
      }
    }
    return b.buffer.asUint8List();
  }

  static Future<void> _play(List<double> freqs, double sec, double vol) async {
    try {
      await _player.stop();
      await _player.play(BytesSource(_makeTone(freqs, sec, vol)));
    } catch (_) {}
  }

  static void tap() => _play([620], 0.045, 0.35);
  static void place() => _play([320, 480], 0.045, 0.45);
  static void clear(int lines) => lines >= 2
      ? _play([523, 659, 784, 1046], 0.065, 0.55)
      : _play([523, 659, 784], 0.06, 0.5);
  static void over() => _play([392, 349, 311, 261], 0.12, 0.5);
}
