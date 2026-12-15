import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tuner/detectors.dart';
import 'package:flutter_tuner/intonation_history.dart';
import 'package:flutter_tuner/monophonic_transcription.dart';
import 'package:flutter_tuner/pitch_frame.dart';
import 'package:flutter_tuner/practice_export.dart';
import 'package:flutter_tuner/practice_pitch_measurements.dart';
import 'package:flutter_tuner/temperament.dart';
import 'package:flutter_tuner/transcription.dart';
import 'package:flutter_tuner/tuner_core.dart';

void main() {
  test('short analysis does not join samples across a pause or gap', () {
    final reference =
        PitchTable(temperament: TemperamentTable(Temperament.equal));
    final analyzer = PracticePitchMeasurements(
        sampleRate: 44100, windowSamples: shortNotePitchWindowSamples);
    final samples = Float64List.fromList(List.generate(
        3072, (i) => .4 * math.sin(2 * math.pi * 146.832 * i / 44100)));
    final ends = <int>[];
    void add(int from, int at) {
      analyzer.add(Float64List.sublistView(samples, from, from + 1024),
          start: at,
          reference: reference,
          onMeasurement: (end, midi, cents) => ends.add(end));
    }

    add(0, 0);
    analyzer.clear();
    add(1024, 1024);
    expect(ends, isEmpty);
    add(2048, 2048);
    expect(ends, [3072]);
    add(0, 8192);
    expect(ends, [3072]);
  });

  test('fallback cents preserve a standard reading and require isolation', () {
    final history = IntonationHistory();
    for (final end in [3072, 4096, 5120, 6144, 16384, 17408, 18432]) {
      history.addShortPitch(end, 36, -12);
      history.addPitch(end, 36, 6);
      history.addShortPitch(end, 35, -20);
    }
    const short = PracticedNote(36, -1, 0, 6400, null, 0);
    const long = PracticedNote(36, -1, 10000, 19456, null, 0);
    const belowRange = PracticedNote(35, -1, 0, 6400, null, 0);
    final measured = history.measureNoteCenters([short, long]);
    expect(measured.map((note) => note.cents), [-12, 6]);
    expect(measured.map((note) => note.measurementWindowSamples), [2048, null]);
    final polyphonic = history.measureNoteCenters([short, belowRange]);
    expect(polyphonic.map((note) => note.cents), [null, null]);
    expect(history.measureNoteCenters([belowRange]).single.cents, isNull);
    history.clear();
    expect(history.measureNoteCenters([short]).single.cents, isNull);
  });

  test('note isolation uses the measurement window size', () {
    final standard = IntonationHistory();
    final shorter = IntonationHistory(pitchWindowSamples: 2048);
    for (final end in [3072, 4096, 5120, 6144]) {
      standard.addPitch(end, 36, -7);
      shorter.addPitch(end, 36, -7);
    }
    const notes = [PracticedNote(36, -1, 0, 6144, null, 0)];
    expect(standard.measureNoteCenters(notes).single.cents, isNull);
    expect(shorter.measureNoteCenters(notes).single.cents, -7);
    expect(
        shorter
            .review(notes.single, hopSamples: 1024, tolerance: 5)
            .contour
            .map((point) => point.end),
        [3072, 4096, 5120, 6144]);
  });

  test('archives confirmed uncertainty with take offsets and skips rests', () {
    final history = IntonationHistory();
    final tracker = MonophonicTranscription(hopSamples: 1024);
    final frames = PitchFrameBuffer();
    const offset = 30000;
    for (final (index, power) in [.1, .1, 0.0, 0.0, .1].indexed) {
      final window = List.filled(pitchWindowSize, power);
      final frame = frames.add(window,
          endSample: pitchWindowSize + index * 1024,
          sampleRate: 44100,
          estimate: PitchEstimate.unpitched,
          refinedHz: -1);
      final update = tracker.track(frame, window, null);
      if (update.completed case final span?) {
        history.addSoloSpan(span, sampleRate: 44100, offset: offset);
      }
      if (update.active case final span?) {
        history.addSoloSpan(span,
            sampleRate: 44100, offset: offset, provisional: true);
      }
    }
    expect(history.uncertainPitch, [(start: 31536, end: 33584)]);
    for (final span in tracker.finish()) {
      history.addSoloSpan(span, sampleRate: 44100, offset: offset);
    }
    expect(history.uncertainPitchBetween(33584, 35632), isEmpty);
    expect(history.uncertainPitchBetween(33500, 36000), [
      (start: 31536, end: 33584),
      (start: 35632, end: 36656),
    ]);
    expect(history.notes, isEmpty);
    final exported = jsonDecode(utf8.decode(encodePracticeExport(
      PracticeExportFormat.json,
      history: history,
      sampleRate: 44100,
      durationSamples: 37000,
      reference: PitchTable(temperament: TemperamentTable(Temperament.equal)),
      toleranceCents: 5,
      tempo: 120,
      showCents: true,
      formatCents: (_) => '',
    )));
    expect(exported['uncertainPitch'], [
      {'startSample': 31536, 'endSample': 33584},
      {'startSample': 35632, 'endSample': 36656},
    ]);
    expect(exported['events'], isEmpty);
    history.clear();
    expect(history.hasUncertainPitch, isFalse);
  });

  test('the note and onset heads preserve earlier notes and repeated strikes',
      () {
    const bins = BasicPitchGeometry.noteBins;
    const frames = 44;
    const midi = 57;
    const bin = midi - BasicPitchGeometry.lowestMidi;
    final note = Float64List(frames * bins);
    final onset = Float64List(frames * bins);
    for (var frame = 2; frame < 25; frame++) {
      note[frame * bins + bin] = 0.8;
    }
    onset[2 * bins + bin] = 0.9;
    onset[13 * bins + bin] = 0.9;

    final events = <NoteEvent>[];
    final sounding =
        LiveNoteTracker().track(note, onset, frames: frames, events: events);
    expect(sounding, isEmpty);
    expect(events.map((event) => event.midi), [midi, midi]);
    expect(events.first.onMs, BasicPitchGeometry.frameSeconds(2) * 1000);
    expect(events.last.onMs, BasicPitchGeometry.frameSeconds(13) * 1000);
    expect(events.last.offMs, BasicPitchGeometry.frameSeconds(25) * 1000);
    expect(events.last.attack, (note: 0.8, onset: 0.9));
  });

  test('the in-tune range includes both boundaries', () {
    for (final tolerance in [2, 5, 10]) {
      expect(classifyTuning(tolerance.toDouble(), inTuneCents: tolerance),
          TuningStatus.inTune);
      expect(classifyTuning(-tolerance.toDouble(), inTuneCents: tolerance),
          TuningStatus.inTune);
      expect(classifyTuning(tolerance + 0.1, inTuneCents: tolerance),
          TuningStatus.sharp);
      expect(classifyTuning(-tolerance - 0.1, inTuneCents: tolerance),
          TuningStatus.flat);
    }
  });

  test('uses the median of aligned, matching pitch frames alongside drums', () {
    final history = IntonationHistory();
    history.addPitch(5100, 69, 4);
    history.addPitch(6100, 69, 20);
    history.addPitch(7100, 68, 0);
    history.addPitch(8100, 69, 2);
    history.addPitch(15000, 69, -40);
    history.addWindow(
      const [NoteEvent(0, 300, 68, 100), NoteEvent(50, 250, 36, 100, 128)],
      start: 0,
      end: 16000,
      midiShift: -1,
    );
    expect(history.notes.single.name, 'A4');
    expect(history.notes.single.cents, 4);
    expect(history.timedEvents.last.midi, 36);
    expect(history.timedEvents.last.program, 128);
  });

  test('coverage counts real audio in completed windows once', () {
    final history = IntonationHistory();
    history.addWindow(
      const [
        NoteEvent(0, 100, 50, 90),
        NoteEvent(220, 540, 52, 94, 42, (note: 0.7, onset: 0.8)),
        NoteEvent(550, 650, 54, 100),
      ],
      start: -8820,
      end: 13230,
      model: true,
    );
    history.addWindow(const [], start: 8820, end: 22050, model: true);
    history.addWindow(const [], start: 26460, end: 35280, model: true);
    expect(history.modelCoverage, [
      (start: 0, end: 22050),
      (start: 26460, end: 35280),
    ]);
    expect(history.modelCoveredSamples, 30870);
    history.finalizeCenters();
    final note = history.timedEvents.single;
    expect((note.start, note.end), (882, 13230));
    expect((note.program, note.velocity, note.attack),
        (42, 94, (note: 0.7, onset: 0.8)));
    history.clear();
    expect(history.modelCoverage, isEmpty);
    expect(history.modelCoveredSamples, 0);
    expect(history.timedEvents, isEmpty);
  });

  test('leaves simultaneous notes unmeasured', () {
    final history = IntonationHistory();
    for (final end in [5100, 6100, 7100, 8100]) {
      history.addPitch(end, 69, 3);
    }
    history.addWindow(
      const [NoteEvent(0, 300, 69, 100), NoteEvent(15, 250, 72, 100)],
      start: 0,
      end: 16000,
    );
    history.finalizeCenters();
    expect(history.notes.map((note) => note.cents), [null, null]);
    expect(
        history
            .review(history.notes.first, hopSamples: 1024, tolerance: 5)
            .measurements,
        isNull);
  });

  test('merges overlapping windows and preserves repeated strikes', () {
    final history = IntonationHistory();
    history.addWindow(
      const [NoteEvent(100, 350, 69, 100)],
      start: 0,
      end: 16000,
    );
    history.addWindow(
      const [NoteEvent(20, 200, 69, 100), NoteEvent(300, 500, 69, 100)],
      start: 8820,
      end: 32000,
    );
    expect(history.notes.map((note) => note.start), [4410, 22050]);
  });

  test('keeps the full take for the score and limits the recent view', () {
    final history = IntonationHistory();
    for (var index = 0; index < 30; index++) {
      final start = index * 44100;
      history.addWindow(
        [NoteEvent(0, 250, 40 + index, 100)],
        start: start,
        end: start + 44100,
      );
    }
    expect(history.notes.map((note) => note.midi),
        List.generate(30, (i) => 40 + i));
    expect(history.recentNotes.map((note) => note.midi),
        List.generate(24, (i) => 46 + i));
  });

  test('uses the entire held note when finalizing beyond the live buffer', () {
    final history = IntonationHistory();
    for (var end = 1024; end <= 44100 * 16; end += 1024) {
      history.addPitch(end, 50, end < 44100 * 9 ? -3 : 12);
    }
    history.addWindow(
      const [NoteEvent(0, 16000, 50, 100)],
      start: 0,
      end: 44100 * 16,
    );
    expect(history.notes.single.cents, 12);
    history.finalizeCenters();
    final note = history.notes.single;
    expect(note.cents, -3);
    final metrics =
        history.review(note, hopSamples: 1024, tolerance: 5).measurements!;
    expect(metrics.centerCents, -3);
    expect(metrics.measuredSeconds, greaterThan(15));
    expect(metrics.driftCents, 15);
  });

  test('remeasures revised note spans against the original contour', () {
    final history = IntonationHistory();
    for (var end = 1024; end <= 24000; end += 1024) {
      history.addPitch(end, 50, end <= 10000 ? -14 : 21);
    }
    history.addWindow(
      const [NoteEvent(0, 1000, 50, 100)],
      start: 0,
      end: 24000,
    );
    history.finalizeCenters();
    final original = history.notes.single;
    final revised = history.measureNoteCenters(const [
      PracticedNote(50, -1, 0, 10000, 50, 1),
      PracticedNote(50, -1, 10000, 20000, -50, 1),
      PracticedNote(50, -1, 20000, 24000, 12, 1),
    ]);
    expect(revised.map((note) => note.cents), [-14, 21, null]);
    expect(history.notes.single, same(original));
  });
}
