import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/focus/flow_beat.dart';

void main() {
  test('flow beat is a whole number of bars, loud on the beat, and loops cleanly', () {
    final s = flowBeatSamples();
    const rate = 22050;
    final step = rate * 60 / kFlowBpm / 4;
    expect(s.length, (32 * 16 * step).round());
    expect(s.every((v) => v.isFinite && v.abs() <= 1), isTrue);

    double rms(int from, int len) {
      var sum = 0.0;
      for (var i = from; i < from + len; i++) {
        sum += s[i] * s[i];
      }
      return math.sqrt(sum / len);
    }

    // The kick on the downbeat is louder than the gap just before the snare.
    final w = (step / 2).round();
    expect(rms((16 * step).round(), w), greaterThan(rms((16 * step + 3 * step).round(), w) * 1.5));
    // The seam: end and start meet without a jump.
    expect((s.last - s.first).abs(), lessThan(0.2));
  });
}
