// SPDX-License-Identifier: MPL-2.0

import 'dart:math' as math;
import 'dart:typed_data';

import 'transcription.dart';

/// Offline Viterbi decoder with one sounding pitch or rest at each frame.
class PracticeSoloDecoder extends BasicPitchDecoder {
  const PracticeSoloDecoder({required this.switchCost})
      : assert(switchCost >= 0);

  final double switchCost;

  @override
  List<Set<int>> decodeFrames(List<double> note,
      {int frames = BasicPitchGeometry.frames,
      Set<int>? carry,
      List<double>? onset}) {
    const bins = BasicPitchGeometry.noteBins;
    const lowest = BasicPitchGeometry.lowestMidi;
    const rest = bins;
    const states = bins + 1;
    const epsilon = 1e-6;
    var previous = Float64List(states)
      ..fillRange(0, bins, double.negativeInfinity);
    var current = Float64List(states);
    final incoming = Uint8List(frames * states);
    if (carry != null) {
      for (final pitch in carry) {
        final bin = pitch - lowest;
        if (bin >= 0 && bin < bins) previous[bin] = 0;
      }
    }

    for (var frame = 0; frame < frames; frame++) {
      // Switch costs only depend on the destination. The two best previous
      // states suffice to find the strongest alternative to staying put.
      var first = rest;
      var second = 0;
      for (var bin = 0; bin < bins; bin++) {
        if (previous[bin] > previous[first]) {
          second = first;
          first = bin;
        } else if (bin != first && previous[bin] > previous[second]) {
          second = bin;
        }
      }
      var peak = 0.0;
      final offset = frame * bins;
      for (var bin = 0; bin < bins; bin++) {
        final strength = note[offset + bin].clamp(0.0, 1.0);
        peak = math.max(peak, strength);
        final alternative = first == bin ? second : first;
        final attack = onset?[offset + bin].clamp(0.0, 1.0) ?? 0.0;
        final switching =
            previous[alternative] - switchCost * (1 - .75 * attack);
        final source = switching > previous[bin] ? alternative : bin;
        incoming[frame * states + bin] = source;
        current[bin] = strength < sustainThreshold
            ? double.negativeInfinity
            : math.log(math.max(epsilon, strength)) +
                math.max(previous[bin], switching);
      }
      final alternative = first == rest ? second : first;
      final switching = previous[alternative] - switchCost;
      incoming[frame * states + rest] =
          switching > previous[rest] ? alternative : rest;
      current[rest] = math.log(math.max(epsilon, 1 - peak)) +
          math.max(previous[rest], switching);
      (previous, current) = (current, previous);
    }

    var selected = rest;
    for (var bin = 0; bin < bins; bin++) {
      if (previous[bin] > previous[selected]) selected = bin;
    }
    final sequence = List<Set<int>>.filled(frames, const {});
    for (var frame = frames - 1; frame >= 0; frame--) {
      if (selected != rest) sequence[frame] = {selected + lowest};
      selected = incoming[frame * states + selected];
    }
    return sequence;
  }
}
