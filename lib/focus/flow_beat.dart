// Edge+: the Deep-Focus beat, made on the phone like the sleep sounds
// (lib/sleep_audio/noise.dart). No download, no licence, works offline.
//
// Liquid drum & bass at 174 BPM: a two-step kick/snare, soft hats, a round sub
// bass and a warm pad on four minor chords. Driving, but nothing to follow:
// no melody and no vocals, which is what pulls attention away from work.
// 32 bars (about 44 s), the second half with rolling 16th hats so the loop
// breathes; it ends on a chord change, so the seam sounds like one.
//
// ponytail: one fixed loop. If it grows stale, add a second pattern (seed or
// chord set) rather than a sequencer.

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../sleep_audio/noise.dart' show cachedWav, pcm16Wav;

const _rate = 22050;
const kFlowBpm = 174;
const _bars = 32;

/// Samples per 16th note (fractional; each hit is placed by rounding).
const double _step = _rate * 60 / kFlowBpm / 4;

/// Am9, Fmaj7, Cmaj7, Em7 as MIDI notes, bass root first. Four bars each.
const _chords = [
  [33, 57, 60, 64, 67, 71],
  [29, 57, 60, 64, 65, 69],
  [36, 55, 60, 64, 67, 71],
  [28, 55, 59, 62, 64, 67],
];

double _hz(int midi) => 440 * math.pow(2, (midi - 69) / 12).toDouble();

/// Mono samples of the whole loop, roughly in -1..1.
Float64List flowBeatSamples({int seed = 11}) {
  final steps = _bars * 16;
  final n = (steps * _step).round();
  final out = Float64List(n);
  final kickEnv = Float64List(n); // for the pad's sidechain duck
  final r = math.Random(seed);
  double w() => r.nextDouble() * 2 - 1;
  int at(int s) => (s * _step).round();

  void kick(int s0) {
    var ph = 0.0;
    final len = (0.32 * _rate).round();
    for (var k = 0; k < len && s0 + k < n; k++) {
      final t = k / _rate;
      ph += 2 * math.pi * (48 + 110 * math.exp(-t * 32)) / _rate;
      final env = math.exp(-t * 9);
      out[s0 + k] += 0.95 * env * math.sin(ph) + (k < 40 ? 0.15 * w() : 0);
      kickEnv[s0 + k] = math.max(kickEnv[s0 + k], env);
    }
  }

  void snare(int s0, double amp) {
    final len = (0.22 * _rate).round();
    var prev = 0.0;
    for (var k = 0; k < len && s0 + k < n; k++) {
      final t = k / _rate;
      final x = w();
      final hp = x - prev; // bright noise
      prev = x;
      out[s0 + k] += amp *
          (0.45 * math.exp(-t * 28) * math.sin(2 * math.pi * 185 * t) +
              0.55 * math.exp(-t * 17) * hp);
    }
  }

  void hat(int s0, double amp) {
    final len = (0.05 * _rate).round();
    var prev = 0.0;
    for (var k = 0; k < len && s0 + k < n; k++) {
      final x = w();
      out[s0 + k] += amp * math.exp(-k / _rate * 70) * (x - prev);
      prev = x;
    }
  }

  // ── drums ──
  for (var bar = 0; bar < _bars; bar++) {
    final b = bar * 16;
    kick(at(b));
    kick(at(b + 10));
    snare(at(b + 4), 0.85);
    snare(at(b + 12), 0.85);
    if (bar % 2 == 1) snare(at(b + 7), 0.18); // ghost
    if (bar % 4 == 3) snare(at(b + 15), 0.22);
    for (final s in const [2, 6, 10, 14]) {
      hat(at(b + s), 0.5);
    }
    if (bar >= _bars ~/ 2) {
      for (var s = 1; s < 16; s += 2) {
        hat(at(b + s), 0.2);
      }
    }
  }

  // ── sub bass and pad, one chord per four bars ──
  final chordLen = 4 * 16 * _step;
  final fade = (0.25 * _rate).round();
  var bassPh = 0.0;
  var lp = 0.0;
  for (var i = 0; i < n; i++) {
    final ci = (i / chordLen).floor();
    final chord = _chords[ci % _chords.length];
    final inChord = i - (ci * chordLen).round();
    final chordSamples = chordLen.round();
    final edge = math.min(inChord, chordSamples - inChord);
    final chordEnv = edge >= fade ? 1.0 : edge / fade;

    // Bass: rests for two 16ths before the second kick, short ramps so the
    // gate never clicks.
    final stepIn = (i / _step) % 16;
    final gate = stepIn >= 8 && stepIn < 10 ? 0.0 : 1.0;
    final since = stepIn < 8 ? stepIn : stepIn - 10;
    final until = stepIn < 8 ? 8 - stepIn : 16 - stepIn;
    final ramp = math.min(1.0, math.min(since, until) * 8);
    bassPh += 2 * math.pi * _hz(chord[0]) / _rate;
    final bass = math.sin(bassPh) + 0.2 * math.sin(2 * bassPh);
    out[i] += 0.24 * gate * ramp * chordEnv * bass;

    // Pad: each tone two slightly detuned voices, three harmonics, through a
    // gentle low-pass, ducked by the kick.
    final t = i / _rate;
    var pad = 0.0;
    for (var k = 1; k < chord.length; k++) {
      final f = _hz(chord[k]);
      for (final d in const [0.9985, 1.0015]) {
        final ph = 2 * math.pi * f * d * t;
        pad += math.sin(ph) + 0.3 * math.sin(2 * ph) + 0.12 * math.sin(3 * ph);
      }
    }
    lp += 0.18 * (pad - lp);
    out[i] += 0.05 * chordEnv * (1 - 0.6 * kickEnv[i]) * lp;
  }

  // Soft clip: glues the mix and gives it weight without harsh peaks.
  for (var i = 0; i < n; i++) {
    out[i] = _tanh(1.15 * out[i]);
  }
  return out;
}

double _tanh(double x) {
  final e = math.exp(2 * x);
  return (e - 1) / (e + 1);
}

Uint8List flowBeatWav() => pcm16Wav(flowBeatSamples(), _rate);

/// The loop's file, made on first use (off the UI isolate).
Future<File> flowBeatFile() => cachedWav('flow_dnb_v1', flowBeatWav);
