// SPDX-License-Identifier: MPL-2.0
import 'dart:math' as math;
import 'dart:typed_data';

enum MetronomeClick { accent, beat, subdivision }

abstract interface class MetronomeOutput {
  bool get supportsMetronomeAudio;
  void playMetronomeClick(MetronomeClick click);
  void stopMetronomeClicks();
}

Float32List metronomeClickSamples(MetronomeClick click, int sampleRate) {
  const duration = .022;
  final (frequency, volume) = switch (click) {
    MetronomeClick.accent => (1560.0, .85),
    MetronomeClick.beat => (1040.0, .62),
    MetronomeClick.subdivision => (780.0, .40),
  };
  final samples = Float32List((sampleRate * duration).round());
  for (var i = 0; i < samples.length; i++) {
    final time = i / sampleRate;
    final attack = math.min(1.0, time / .001);
    final release = 1 - time / duration;
    samples[i] = volume *
        attack *
        release *
        release *
        math.sin(2 * math.pi * frequency * time);
  }
  return samples;
}
