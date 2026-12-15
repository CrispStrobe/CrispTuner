import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/detectors.dart';
import 'package:flutter_tuner/pitch_frame.dart';
import 'package:flutter_tuner/refinement.dart';
import 'package:flutter_tuner/tuner_core.dart';

void main() {
  for (final rate in [44100, 48000]) {
    test('pitch frames align with the $rate Hz clock across PCM chunks', () {
      const hz = 65.7;
      final pcm = Float64List.fromList(List.generate(
          8192, (i) => 0.3 * math.sin(2 * math.pi * hz * i / rate)));
      List<PitchFrame> analyze(List<int> chunks) {
        final scheduler =
            SampleWindowScheduler(windowSize: 4096, hopSize: 1024);
        final detector = PitchEngine.of(DetectorKind.yin,
            sampleRate: rate.toDouble(), windowSize: scheduler.windowSize);
        final frames = PitchFrameBuffer();
        var start = 0;
        for (final chunk in chunks) {
          final end = start + chunk;
          scheduler.add(Float64List.sublistView(pcm, start, end),
              (end, window) {
            final estimate = detector.analyse(window);
            frames.add(window,
                endSample: end,
                sampleRate: rate,
                estimate: estimate,
                refinedHz: refineByOverlapCorrelation(
                    window, estimate.frequency, rate.toDouble()));
          });
          start = end;
        }
        return frames.frames;
      }

      final whole = analyze([pcm.length]);
      final split = analyze([7, 2500, 2048, 513, 3124]);
      expect(split.map((f) => f.endSample), [4096, 5120, 6144, 7168, 8192]);
      for (var i = 0; i < whole.length; i++) {
        final frame = split[i];
        expect(frame.startSample, i * 1024);
        expect(frame.sampleRate, rate);
        expect(frame.timeSeconds, (i * 1024 + 2048) / rate);
        expect(frame.voiced, isTrue);
        expect(frame.confidence, greaterThan(0.9));
        expect(frame.rms, closeTo(0.3 / math.sqrt(2), 0.003));
        expect(frame.rawHz, whole[i].rawHz);
        expect(frame.refinedHz, whole[i].refinedHz);
        expect(frame.refinedHz, closeTo(hz, 0.02));
      }
    });
  }

  test('retains silence and low confidence, evicting the oldest frames', () {
    final frames = PitchFrameBuffer(capacity: 2);
    frames.add([1],
        endSample: 1,
        sampleRate: 44100,
        estimate: const PitchEstimate(440, 1, true),
        refinedHz: 440.1);
    final silence = frames.add([0],
        endSample: 2,
        sampleRate: 44100,
        estimate: PitchEstimate.unpitched,
        refinedHz: -1);
    final uncertain = frames.add([0.5],
        endSample: 3,
        sampleRate: 44100,
        estimate: const PitchEstimate(441, 0.82, true),
        refinedHz: 440.9);
    expect(silence.voiced, isFalse);
    expect(silence.rawHz, isNull);
    expect(silence.refinedHz, isNull);
    expect(silence.rms, 0);
    expect(uncertain.confidence, 0.82);
    expect(uncertain.rawHz, 441);
    expect(uncertain.refinedHz, 440.9);
    expect(frames.frames, [silence, uncertain]);
    frames.clear();
    expect(frames.frames, isEmpty);
  });
}
