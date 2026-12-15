import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/detectors.dart';
import 'package:flutter_tuner/monophonic_transcription.dart';
import 'package:flutter_tuner/pitch_frame.dart';
import 'package:flutter_tuner/refinement.dart';
import 'package:flutter_tuner/temperament.dart';
import 'package:flutter_tuner/tuner_core.dart';

const _windowSize = 4096;
const _hop = 1024;
const _rate = 44100;

/// Runs decoded evidence on the same window and hop sizes as the tuner.
List<SoloSpan> segment(List<(int?, double, double)> observations) {
  final frames = PitchFrameBuffer();
  final tracker = MonophonicTranscription(hopSamples: _hop);
  final spans = <SoloSpan>[];
  for (var index = 0; index < observations.length; index++) {
    final (midi, confidence, amplitude) = observations[index];
    final hz =
        midi == null ? -1.0 : 440 * math.pow(2, (midi - 69) / 12).toDouble();
    final window = List.filled(_windowSize, amplitude);
    final frame = frames.add(window,
        endSample: _windowSize + index * _hop,
        sampleRate: _rate,
        estimate: PitchEstimate(hz, confidence, midi != null),
        refinedHz: hz);
    final update = tracker.track(frame, window, midi);
    if (update.completed case final span?) spans.add(span);
  }
  spans.addAll(tracker.finish());
  expect(tracker.finish(), isEmpty);
  return spans;
}

List<SoloSpan> segmentPcm(List<double> pcm,
    {DetectorKind kind = DetectorKind.yin, bool humming = false}) {
  final table = PitchTable(temperament: TemperamentTable(Temperament.equal));
  final tracker = MonophonicTranscription(hopSamples: _hop);
  final frames = PitchFrameBuffer();
  final detector = PitchEngine.of(kind,
      sampleRate: _rate.toDouble(), windowSize: _windowSize);
  final scheduler =
      SampleWindowScheduler(windowSize: _windowSize, hopSize: _hop);
  final spans = <SoloSpan>[];
  scheduler.add(pcm, (end, window) {
    final estimate = detector.analyse(window);
    final hz = refineByOverlapCorrelation(
        window, estimate.frequency, _rate.toDouble());
    final frame = frames.add(window,
        endSample: end, sampleRate: _rate, estimate: estimate, refinedHz: hz);
    final note = frame.refinedHz == null ? null : table.nearestNote(hz);
    final midi = note == null ? null : midiForNoteName(note.note);
    final update = tracker.track(frame, window, midi,
        humming: humming, cents: note?.cents);
    if (update.completed case final span?) spans.add(span);
  });
  spans.addAll(tracker.finish());
  return spans;
}

void main() {
  test('quiet humming with a pitch slide produces two notes', () {
    var phase = 0.0;
    final pcm = List.generate(_rate * 2, (sample) {
      final time = sample / _rate;
      final cents = 200 * ((time - .8) / .16).clamp(0, 1) +
          26 * math.sin(2 * math.pi * 4.5 * time);
      phase += 2 * math.pi * 220 * math.pow(2, cents / 1200) / _rate;
      return .0012 * (math.sin(phase) + .16 * math.sin(2 * phase));
    });
    Iterable<int?> notes(List<SoloSpan> result) => result
        .where((span) => span.kind == SoloSpanKind.note)
        .map((s) => s.midi);
    expect(notes(segmentPcm(pcm, humming: true)), [57, 59]);
    expect(notes(segmentPcm(pcm)), isEmpty);
  });

  test('backdates confirmed states and closes the last observed interval', () {
    final spans = segment([
      (null, 0, 0),
      (null, 0, 0),
      (50, .98, .5),
      (50, .98, .5),
      (52, .98, .5),
      (52, .98, .5),
    ]);
    expect(spans.map((s) => (s.kind, s.midi, s.start, s.end)), [
      (SoloSpanKind.rest, null, 1536, 3584),
      (SoloSpanKind.note, 50, 3584, 5632),
      (SoloSpanKind.note, 52, 5632, 7680),
    ]);
  });

  test('bridges one octave slip and marks an unresolved final pitch', () {
    final spans = segment([
      (50, .97, .5),
      (50, .97, .5),
      (62, .97, .5),
      (50, .97, .5),
      (52, .97, .5),
    ]);
    expect(spans.map((s) => (s.kind, s.midi, s.start, s.end)), [
      (SoloSpanKind.note, 50, 1536, 5632),
      (SoloSpanKind.uncertain, null, 5632, 6656),
    ]);
  });

  test('distinguishes sustained low confidence from a quiet rest', () {
    final spans = segment([
      (50, .97, .5),
      (50, .97, .5),
      (50, .4, .5),
      (null, 0, 0),
      (50, .4, .5),
      (null, 0, 0),
      (null, 0, 0),
    ]);
    expect(spans.map((s) => (s.kind, s.midi, s.start, s.end)), [
      (SoloSpanKind.note, 50, 1536, 3584),
      (SoloSpanKind.uncertain, null, 3584, 6656),
      (SoloSpanKind.rest, null, 6656, 8704),
    ]);
  });

  test('retains the level-dip heuristic for consecutive equal notes', () {
    final spans = segment([
      for (final amplitude in [.5, .5, .5, .15, .12, .5, .5])
        (50, .97, amplitude),
    ]);
    expect(spans.map((s) => (s.midi, s.start, s.end)), [
      (50, 1536, 6656),
      (50, 6656, 8704),
    ]);
  });

  test('recovers a bow attack after a brief unvoiced level dip', () {
    final spans = segment([
      for (var i = 0; i < 5; i++) (50, .97, .5),
      (null, 0, .03),
      (null, 0, .02),
      (50, .97, .5),
      (50, .97, .5),
    ]);
    expect(spans.map((s) => (s.midi, s.start, s.end)), [
      (50, 1536, 8704),
      (50, 8704, 10752),
    ]);
  });

  test('keeps a short confidence dip with steady energy in the same note', () {
    final spans = segment([
      for (var i = 0; i < 5; i++) (50, .97, .5),
      (null, 0, .48),
      (50, .4, .45),
      (50, .97, .5),
      (50, .97, .5),
    ]);
    expect(spans.map((s) => (s.midi, s.start, s.end)), [
      (50, 1536, 10752),
    ]);
  });

  test('assigns the transient to the next pitch when that pitch is confirmed',
      () {
    final spans = segment([
      for (var i = 0; i < 5; i++) (50, .97, .5),
      (null, 0, .03),
      (null, 0, .02),
      (50, .97, .5),
      (52, .97, .5),
      (52, .97, .5),
    ]);
    expect(spans.map((s) => (s.midi, s.start, s.end)), [
      (50, 1536, 8704),
      (52, 8704, 11776),
    ]);
  });

  test('uses the audible attack before a confident note has arrived', () {
    final spans = segment([
      (null, 0, 0),
      (null, 0, .1),
      (50, .5, .2),
      (50, .97, .4),
      (50, .97, .4),
    ]);
    expect(spans.map((s) => (s.kind, s.midi, s.start, s.end)), [
      (SoloSpanKind.rest, null, 1536, 2560),
      (SoloSpanKind.note, 50, 2560, 6656),
    ]);
  });

  test('finds new attacks on D3 without a gap or a level dip', () {
    const starts = [180, 520, 860, 1220];
    final pcm = List<double>.generate(_rate * 2, (i) {
      final ms = i * 1000 / _rate;
      if (ms < starts.first || ms >= 1600) return 0;
      final phase = 2 * math.pi * 146.83 * i / _rate;
      final since = ms - starts.lastWhere((start) => start <= ms);
      final attack = since < 35 ? .34 * (1 - since / 35) : 0.0;
      return .28 * math.sin(phase) +
          .05 * math.sin(2 * phase) +
          attack * (math.sin(11 * phase) + .55 * math.sin(19 * phase));
    });
    final notes = segmentPcm(pcm)
        .where((span) => span.kind == SoloSpanKind.note)
        .toList();
    expect(notes.map((note) => note.midi), [50, 50, 50, 50]);
    for (var i = 0; i < starts.length; i++) {
      expect(notes[i].start * 1000 / _rate, closeTo(starts[i], 20));
    }
  });

  test('does not rearticulate a held vibrato note during a swell', () {
    var phase = 0.0;
    final pcm = List<double>.generate(_rate * 2, (i) {
      final t = i / _rate;
      final cents = 28 * math.sin(2 * math.pi * 5 * t);
      phase += 2 * math.pi * 146.83 * math.pow(2, cents / 1200) / _rate;
      if (t < .18 || t >= 1.65) return 0;
      final level =
          .15 + .35 * math.pow(math.sin(math.pi * (t - .18) / 1.47), 2);
      return level * (math.sin(phase) + .22 * math.sin(2 * phase));
    });
    final notes =
        segmentPcm(pcm).where((span) => span.kind == SoloSpanKind.note);
    expect(notes.map((note) => note.midi), [50]);
  });

  for (final kind in [DetectorKind.yin, DetectorKind.pyinNote]) {
    test('${kind.name} segments low cello tones and silence from PCM', () {
      final table =
          PitchTable(temperament: TemperamentTable(Temperament.equal));
      final pcm = List.generate(_rate * 2, (sample) {
        final seconds = sample / _rate;
        final midi = seconds >= .2 && seconds < .7
            ? 36
            : seconds >= 1 && seconds < 1.65
                ? 43
                : null;
        return midi == null
            ? 0.0
            : 0.45 *
                math.sin(2 * math.pi * table.frequencyForMidi(midi) * seconds);
      });
      final spans = segmentPcm(pcm, kind: kind);
      final notes =
          spans.where((span) => span.kind == SoloSpanKind.note).toList();
      expect(notes.map((note) => note.midi), [36, 43]);
      expect(notes.first.start / _rate, closeTo(.2, .08));
      expect(notes.first.end / _rate, closeTo(.7, .08));
      expect(notes.last.start / _rate, closeTo(1, .08));
      expect(notes.last.end / _rate, closeTo(1.65, .08));
      expect(spans.any((span) => span.kind == SoloSpanKind.rest), isTrue);
    });
  }
}
