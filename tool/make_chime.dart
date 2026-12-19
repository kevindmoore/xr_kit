// Writes the example app's sample sound, example/assets/chime.wav.
//
//   dart run tool/make_chime.dart
//
// A two-note chime with a short noise click at the start. The click and the
// harmonics give it broadband content, which makes it much easier to place
// by ear than a pure tone. 16-bit mono, 44.1 kHz, about 0.9 s.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

const _rate = 44100;
const _seconds = 0.9;

void main() {
  final n = (_rate * _seconds).round();
  final samples = Float64List(n);
  final noise = math.Random(7);

  void note(double startS, double freq, double gain) {
    final start = (startS * _rate).round();
    for (var i = start; i < n; i++) {
      final t = (i - start) / _rate;
      final env = math.exp(-t * 6) * math.min(1, t * 400);
      var v = 0.0;
      // Bell-like partials.
      for (final (mult, amp) in [
        (1.0, 1.0),
        (2.0, 0.5),
        (3.01, 0.25),
        (4.2, 0.12),
      ]) {
        v += amp * math.sin(2 * math.pi * freq * mult * t);
      }
      samples[i] += gain * env * v;
    }
    // 8 ms of decaying noise: the click.
    for (var i = start; i < math.min(n, start + _rate * 8 ~/ 1000); i++) {
      final t = (i - start) / _rate;
      samples[i] += 0.35 * math.exp(-t * 500) * (noise.nextDouble() * 2 - 1);
    }
  }

  note(0, 880, 0.35);
  note(0.18, 1318.5, 0.3);

  // Fade the tail so it ends at silence.
  final fade = (_rate * 0.05).round();
  for (var i = 0; i < fade; i++) {
    samples[n - 1 - i] *= i / fade;
  }

  final peak = samples.fold<double>(0, (m, v) => math.max(m, v.abs()));
  final pcm = Int16List(n);
  for (var i = 0; i < n; i++) {
    pcm[i] = (samples[i] / peak * 0.85 * 32767).round();
  }

  final data = pcm.buffer.asUint8List();
  final header = ByteData(44)
    ..setUint32(0, 0x52494646) // RIFF
    ..setUint32(4, 36 + data.length, Endian.little)
    ..setUint32(8, 0x57415645) // WAVE
    ..setUint32(12, 0x666d7420) // fmt
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little) // PCM
    ..setUint16(22, 1, Endian.little) // mono
    ..setUint32(24, _rate, Endian.little)
    ..setUint32(28, _rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little)
    ..setUint32(36, 0x64617461) // data
    ..setUint32(40, data.length, Endian.little);

  final out = File('example/assets/chime.wav')..createSync(recursive: true);
  out.writeAsBytesSync([...header.buffer.asUint8List(), ...data]);
  stdout.writeln('Wrote ${out.path} (${out.lengthSync()} bytes)');
}
